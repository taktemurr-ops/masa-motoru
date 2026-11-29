import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/services/audio.dart';
import 'package:studio_core/app/turn_clock.dart';
import 'package:studio_core/core/net_texts.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/rng.dart';
import 'package:studio_core/core/strings.dart';

import 'board_ai.dart';
import 'board_game.dart';
import 'board_levels.dart';
import 'studio_chrome.dart';

/// Çizimde kullanılan anlık bilgiler.
class BoardPaintInfo {
  final int? selected;
  final Set<int> targets;
  final int? hintFrom, hintTo;
  final int human;
  final List<Color> colors;
  final bool colorBlind;
  final bool canAct;

  /// Ekrana bakan koltuk (gizli bilgili oyunlar: yalnızca onun taşları/eli
  /// açık çizilir). Sırayla oynamada sırası gelen koltuk; -1 hiçbiri.
  final int viewer;

  /// Kuralların kimliği ([BoardRules.id]): aynı çizimi paylaşan oyunlar
  /// kendi tahta/taş rengini seçer (ör. Go, Beşleme, Kapmalı, Altılı Bağ).
  final String gameId;
  const BoardPaintInfo({
    this.gameId = '',
    this.selected,
    this.targets = const {},
    this.hintFrom,
    this.hintTo,
    required this.human,
    required this.colors,
    required this.colorBlind,
    required this.canAct,
    this.viewer = 0,
  });
}

/// Bir oyunun tahta çizimi ve dokunma eşlemesi.
abstract class BoardSkin {
  const BoardSkin();

  /// Tahtanın en/boy oranı.
  double aspect(BoardState s) => 1;
  void paint(Canvas c, Size size, BoardState s, BoardPaintInfo info);

  /// Dokunulan nokta → kare/hücre (yoksa -1).
  int hit(Offset p, Size size, BoardState s, [BoardPaintInfo? info]);

  /// Koltuğun taşını küçük bir kutuya çiz (üstteki "Sen" göstergesi).
  void paintSeat(Canvas c, Rect r, int seat, BoardPaintInfo info);
}

class _AiJob {
  final BoardRules rules;
  final String state;
  final int depth, budget, seed;
  final double noise;
  const _AiJob(this.rules, this.state, this.depth, this.budget, this.noise, this.seed);
}

int _runAi(_AiJob j) {
  final s = j.rules.parse(j.state);
  return BoardAI(j.rules, depth: j.depth, nodeBudget: j.budget, noise: j.noise, r: SeededRandom(j.seed)).choose(s);
}

/// Bütün masa oyunlarının ortak oyun ekranı.
class BoardView extends StatefulWidget {
  final PlayContext ctx;
  final BoardSkin skin;
  const BoardView({super.key, required this.ctx, required this.skin});

  /// Testler: yapay zekâ ayrı isolate yerine aynı iş parçacığında hesaplanır
  /// (sahte zamanla çalışan widget testlerinde isolate sonucu gelmez).
  @visibleForTesting
  static bool syncAi = false;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> {
  late BoardLevel level;
  late BoardState s;
  late SeededRandom r;
  final List<String> _undo = [];
  int? _selected;
  int? _hintFrom, _hintTo;
  bool _busy = false, _ended = false;
  int _seconds = 0, _hints = 0, _undos = 0, _moves = 0;
  Timer? _timer;
  String? _flash;

  PlayContext get ctx => widget.ctx;
  BoardRules get rules => level.rules;

  // ---- Koltuklar: bu cihaz, yapay zekâ ya da çevrimiçi rakip ----------------
  StreamSubscription<(int, String)>? _sub;
  final List<(int, String)> _inbox = [];
  Completer<void>? _wake;

  bool get _multi => ctx.seats.isNotEmpty;
  MatchLink? get _match => ctx.match;

  /// Koltuğu bu cihazdaki biri mi oynuyor.
  bool _isLocal(int seat) => _multi ? ctx.role(seat) == SeatRole.local : seat == level.human;

  /// Koltuğu yapay zekâ mı oynuyor (çevrimiçide kopan oyuncular da).
  bool _isAi(int seat) => _multi ? (ctx.role(seat) == SeatRole.ai || (_match?.dropped.contains(seat) ?? false)) : seat != level.human;

  /// Ekranda "sen" sayılan koltuk: tek kişide oyuncu, sırayla oynamada
  /// sırası gelen, çevrimiçide bu cihaz.
  int get _viewer {
    final m = _match;
    // İzleyici: tahta 0. koltuğun yönünden; gizli bilgi kimseye açılmaz (viewer -1).
    if (m != null) return m.mySeat < 0 ? 0 : m.mySeat;
    if (ctx.passAndPlay && _isLocal(s.turn)) return s.turn;
    return _multi ? 0 : level.human;
  }

  /// Zar gibi şans olayları: çevrimiçide herkes aynı sonucu görür.
  SeededRandom get _chance => _match != null ? SeededRandom(mixSeed([_match!.seed, s.ply, 7])) : r;
  bool get _over => rules.isOver(s) || s.ply >= rules.maxPly;

  @override
  void initState() {
    super.initState();
    level = (ctx.generated as GeneratedLevel<BoardLevel>).puzzle;
    final snap = ctx.resume['snap'];
    s = snap is String ? rules.parse(snap) : level.start.copy();
    _seconds = (ctx.resume['secs'] as num?)?.toInt() ?? 0;
    _hints = (ctx.resume['hints'] as num?)?.toInt() ?? 0;
    r = SeededRandom(mixSeed([level.seed, 31, _seconds]));
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_ended && mounted) setState(() => _seconds++);
    });
    final m = _match;
    if (m != null) {
      // Maça geri dönüş: o ana kadarki hamleler beklemeden yeniden oynanır.
      _inbox.addAll(m.history);
      _sub = m.moves.listen((e) {
        _inbox.add(e);
        final w = _wake;
        _wake = null;
        w?.complete();
        // Koltuğumuz bir süre bota kaldıysa onun hamlesi sıradaki yerel hamledir.
        if (mounted && !_ended && e.$1 == s.turn && _isLocal(s.turn) && !_busy && !rules.needsChance(s)) _advance();
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _advance());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _turn.dispose();
    super.dispose();
  }

  /// Çevrimiçi maçta sıra süresi: dolunca bu cihazın oyuncusu adına hızlı bir
  /// yapay zekâ hamlesi yapılır.
  late final TurnClock _turn = TurnClock(() {
    if (mounted) setState(() {});
  });

  void _armTurn() {
    if (_match != null && mounted && !_ended && !_over && !_busy && _isLocal(s.turn) && !rules.needsChance(s)) {
      if (!_turn.running) _turn.start(_turnTimeout);
    } else {
      _turn.stop();
    }
  }

  void _turnTimeout() {
    if (!mounted || _ended || _over || _busy || !_isLocal(s.turn) || rules.needsChance(s)) return;
    final legal = rules.moves(s);
    if (legal.isEmpty) return;
    var m = _runAi(_AiJob(rules, s.serialize(), 1, 400, 0, r.nextInt(1 << 30)));
    if (!legal.contains(m)) m = legal.first;
    _play(m, auto: true);
  }

  Future<int> _ai(_AiJob j) => BoardView.syncAi ? Future.value(_runAi(j)) : compute(_runAi, j);

  /// Çevrimiçi: sıradaki koltuğun hamlesini bekler.
  Future<int?> _remoteMove(int seat) async {
    while (mounted && !_ended) {
      final i = _inbox.indexWhere((e) => e.$1 == seat);
      if (i >= 0) return int.tryParse(_inbox.removeAt(i).$2);
      // Bağlantısı kopan oyuncunun yerine bot geçtiyse ve onu bu cihaz (ev
      // sahibi) oynayacaksa bekleme. Diğer cihazlar ev sahibinin hamlesini bekler
      // (eskiden beklemeden dönülüyor, ev sahibi olmayan cihaz donuyordu).
      if (_isAi(seat) && (_match?.isHost ?? true)) return null;
      _wake = Completer<void>();
      await Future.any([_wake!.future, Future<void>.delayed(const Duration(seconds: 2))]);
    }
    return null;
  }

  void _persist() {
    ctx.saveResume({'snap': s.serialize(), 'secs': _seconds, 'hints': _hints});
    // Sıra bekletmeli maç: sıradaki koltuk bildirilir ("sıra sende").
    if (_match != null && !_over) ctx.reportTurn(s.turn);
  }

  List<int> get _legal => !_over && _isLocal(s.turn) && !rules.needsChance(s) ? rules.moves(s) : const [];

  /// Sıra rakipteyse ya da şans olayı bekliyorsa oyunu ilerlet.
  Future<void> _advance() async {
    while (mounted && !_ended) {
      if (_over) {
        _turn.stop();
        _end();
        return;
      }
      if (rules.needsChance(s)) {
        setState(() => _busy = true);
        if (_inbox.isEmpty) await Future<void>.delayed(const Duration(milliseconds: 450));
        if (!mounted) return;
        final ch = _chance;
        setState(() => rules.applyChance(s, ch));
        ctx.sfx(Sfx.tap);
        continue;
      }
      // Sıradaki koltuğun hamlesi zaten geldiyse (geri dönüş ya da devralma) uygula.
      final q = _inbox.indexWhere((e) => e.$1 == s.turn);
      if (q >= 0) {
        final rm = int.tryParse(_inbox.removeAt(q).$2);
        if (rm != null && rules.moves(s).contains(rm)) setState(() => rules.apply(s, rm));
        continue;
      }
      if (_isLocal(s.turn)) {
        final legal = rules.moves(s);
        if (legal.length == 1 && legal.first == kPass) {
          setState(() => _flash = _t(_tPass));
          await Future<void>.delayed(const Duration(milliseconds: 700));
          if (!mounted) return;
          setState(() {
            rules.apply(s, kPass);
            _flash = null;
          });
          unawaited(_match?.send('$kPass'));
          continue;
        }
        setState(() => _busy = false);
        _persist();
        _armTurn();
        return;
      }
      setState(() => _busy = true);
      final mt = _match;
      final seat = s.turn;
      if (mt != null && (!_isAi(seat) || !mt.isHost)) {
        // Rakibin (ya da ev sahibinin oynattığı botun) hamlesi ağdan gelir.
        final rm = await _remoteMove(seat);
        if (!mounted || _ended) return;
        if (rm == null) continue;
        final legal = rules.moves(s);
        if (!legal.contains(rm)) continue; // bozuk hamle yok sayılır
        setState(() => rules.apply(s, rm));
        ctx.sfx(rm == kPass ? Sfx.tap : Sfx.place);
        continue;
      }
      final started = DateTime.now();
      final m = await _ai(_AiJob(rules, s.serialize(), level.opp.depth, level.opp.budget, level.opp.noise, r.nextInt(1 << 30)));
      final spent = DateTime.now().difference(started).inMilliseconds;
      if (spent < 420) await Future<void>.delayed(Duration(milliseconds: 420 - spent));
      if (!mounted || _ended) return;
      setState(() => rules.apply(s, m));
      if (mt != null) unawaited(mt.send('$m', asSeat: seat));
      ctx.sfx(m == kPass ? Sfx.tap : Sfx.place);
    }
  }

  void _tap(int cell) {
    if (_busy || _ended || cell < 0) return;
    final legal = _legal;
    if (legal.isEmpty) return;
    int? pick;
    if (_selected != null) {
      for (final m in legal) {
        if (mvFrom(m) == _selected && mvTo(m) == cell) {
          pick = m;
          break;
        }
      }
    }
    if (pick == null) {
      for (final m in legal) {
        if (mvFrom(m) == -1 && mvTo(m) == cell) {
          pick = m;
          break;
        }
      }
    }
    if (pick != null) {
      _play(pick);
      return;
    }
    if (legal.any((m) => mvFrom(m) == cell)) {
      ctx.sfx(Sfx.tap);
      setState(() => _selected = _selected == cell ? null : cell);
      return;
    }
    ctx.sfx(Sfx.error);
    setState(() => _selected = null);
  }

  void _play(int m, {bool auto = false}) {
    _turn.stop(byPlayer: !auto);
    _undo.add(s.serialize());
    unawaited(_match?.send('$m'));
    setState(() {
      rules.apply(s, m);
      _selected = null;
      _hintFrom = _hintTo = null;
      _moves++;
    });
    ctx.sfx(Sfx.place);
    _advance();
  }

  void _doUndo() {
    if (_undo.isEmpty || _busy || _ended || _match != null) return;
    setState(() {
      s = rules.parse(_undo.removeLast());
      _undos++;
      _selected = null;
      _hintFrom = _hintTo = null;
    });
    _persist();
  }

  Future<void> _hint() async {
    if (_busy || _ended || _legal.isEmpty || !await ctx.requestHint()) return;
    setState(() => _busy = true);
    final m = await compute(_runAi, _AiJob(rules, s.serialize(), math.max(3, level.opp.depth + 1), 30000, 0, 5));
    if (!mounted) return;
    _hints++;
    setState(() {
      _busy = false;
      _hintFrom = mvFrom(m) >= 0 ? mvFrom(m) : null;
      _hintTo = mvTo(m);
      _selected = _hintFrom;
    });
    _persist();
  }

  void _end() {
    if (_ended) return;
    _ended = true;
    _timer?.cancel();
    if (_multi) {
      final w = rules.winner(s);
      final me = _viewer;
      final iWon = _match != null ? w >= 0 && rules.sameSide(w, me) : w >= 0;
      ctx.sfx(iWon ? Sfx.win : Sfx.lose);
      unawaited(_match?.finish(w, iWon: iWon));
      ctx.finish(RoundResult(
        won: iWon,
        score: iWon ? 300 : 30,
        seconds: _seconds,
        moves: _moves,
        headline: w < 0 ? ctx.t('draw_title') : (_match != null ? null : ctx.t('player_wins', {'n': w + 1})),
        gameStats: {'games_won': iWon ? 1 : 0, 'moves_made': _moves},
      ));
      return;
    }
    final won = level.goalMet(s);
    ctx.sfx(won ? Sfx.win : Sfx.lose);
    final o = outcomeFor(rules, s, level.human);
    ctx.finish(RoundResult(
      won: won,
      score: won ? math.max(50, 400 + level.difficulty * 60 - _moves * 2 - _hints * 40) : (o == Outcome.draw ? 60 : 10),
      stars: BoardGameRules.stars(won: won, hints: _hints, undos: _undos),
      seconds: _seconds,
      moves: _moves,
      hintsUsed: _hints,
      undosUsed: _undos,
      gameStats: {'games_won': o == Outcome.win ? 1 : 0, 'moves_made': _moves},
    ));
  }

  String _t(List<String> l) => Strings.pick(l, ctx.lang);

  BoardPaintInfo get _info {
    final legal = _legal;
    final targets = <int>{
      for (final m in legal)
        if (_selected != null && mvFrom(m) == _selected) mvTo(m)
    };
    return BoardPaintInfo(
      selected: _selected,
      targets: targets,
      hintFrom: _hintFrom,
      hintTo: _hintTo,
      human: ctx.passAndPlay ? 0 : _viewer,
      colors: ctx.pieceColors,
      colorBlind: ctx.colorBlind,
      canAct: legal.isNotEmpty && !_busy,
      viewer: ctx.spectating ? -1 : (ctx.passAndPlay ? (_isLocal(s.turn) ? s.turn : -1) : _viewer),
      gameId: rules.id,
    );
  }

  @override
  Widget build(BuildContext context) => StudioChrome(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    final status = rules.status(s, ctx.lang);
    final myTurn = _isLocal(s.turn) && !_over;
    // Oyun bitince sıra hapı sonucu gösterir ("Rakip düşünüyor"da kalmaz).
    final endText = !_over
        ? null
        : ctx.passAndPlay
            ? _t(_tGameOver)
            : switch (outcomeFor(rules, s, _viewer)) {
                Outcome.win => _t(_tWonIt),
                Outcome.loss => _t(_tLostIt),
                Outcome.draw => _t(_tDrawIt),
              };
    final turnText = endText ?? _flash ??
        (ctx.passAndPlay && myTurn
            ? ctx.seatName(s.turn)
            : myTurn
                ? _t(_tYourTurn)
                : (_match != null && !_isAi(s.turn) ? ctx.seatName(s.turn) : _t(_tThinking)));
    final info = _info;
    return LayoutBuilder(builder: (context, cons) {
      final aspect = widget.skin.aspect(s);
      // Başlık, sıra hapı, durum satırı ve alt düğmeler için yer: yatay tablette
      // düğmeler tahtanın son sırasının üstüne binmesin.
      final maxW = cons.maxWidth - 16, maxH = cons.maxHeight - (status.isNotEmpty ? 160 : 140);
      var bw = maxW, bh = bw / aspect;
      if (bh > maxH) {
        bh = maxH;
        bw = bh * aspect;
      }
      final size = Size(bw, bh);
      final look = StudioLook.of(context);
      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            Expanded(
              child: Text(_t(level.goal == BoardGoal.win ? _tGoalWin : _tGoalNotLose),
                  style: const TextStyle(color: kStudioText, fontWeight: FontWeight.w800, fontSize: 14),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            _turn.running
                ? StudioTag(icon: Icons.hourglass_bottom_rounded, text: netTurnLeft(ctx.lang, _turn.left))
                : StudioTag(icon: Icons.timer_outlined, text: '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}'),
          ]),
        ),
        // Sıra göstergesi: oyuncunun taşı ve sıra yazısı tek hapta; sıra
        // oyuncudaysa vurgu rengiyle yanar.
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: myTurn ? null : Colors.black.withValues(alpha: 0.32),
            gradient: myTurn
                ? LinearGradient(colors: [look.accent.withValues(alpha: 0.85), look.play.withValues(alpha: 0.85)])
                : null,
            border: Border.all(
                color: myTurn ? Colors.white.withValues(alpha: 0.85) : look.accent.withValues(alpha: 0.45),
                width: myTurn ? 1.6 : 1.2),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (!ctx.passAndPlay)
              Text('${_t(_tYou)}: ',
                  style: TextStyle(color: myTurn ? look.onAccent : kStudioTextDim, fontWeight: FontWeight.w700)),
            SizedBox(width: 20, height: 20, child: CustomPaint(painter: _SeatP(widget.skin, ctx.passAndPlay ? s.turn : _viewer, info))),
            const SizedBox(width: 10),
            Flexible(
              child: Text(turnText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w800, color: myTurn ? look.onAccent : kStudioText)),
            ),
          ]),
        ),
        if (status.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(status,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: kStudioTextDim, fontSize: 12.5, fontWeight: FontWeight.w600))),
        Expanded(
          child: Center(
            child: GestureDetector(
              onTapUp: (d) => _tap(widget.skin.hit(d.localPosition, size, s, info)),
              child: Semantics(
                label: 'board',
                child: SizedBox(width: bw, height: bh, child: CustomPaint(painter: _BoardP(widget.skin, s, info, s.ply, _selected, _hintTo))),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            StudioRoundAction(
                onPressed: _ended || _busy || !myTurn ? null : _hint, icon: Icons.lightbulb, tooltip: ctx.t('hint')),
            if (_match == null)
              StudioRoundAction(
                  onPressed: _undo.isNotEmpty && !_busy && !_ended ? _doUndo : null, icon: Icons.undo, tooltip: ctx.t('undo')),
            if (_legal.length > 1 && _legal.contains(kPass))
              StudioChoice(
                  icon: Icons.skip_next_rounded,
                  onPressed: _busy || _ended ? null : () => _play(kPass),
                  label: _t(_tPass)),
          ]),
        ),
      ]);
    });
  }
}

class _BoardP extends CustomPainter {
  final BoardSkin skin;
  final BoardState s;
  final BoardPaintInfo info;
  final int ply;
  final int? sel, hint;
  _BoardP(this.skin, this.s, this.info, this.ply, this.sel, this.hint);
  @override
  void paint(Canvas canvas, Size size) => skin.paint(canvas, size, s, info);
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _SeatP extends CustomPainter {
  final BoardSkin skin;
  final int seat;
  final BoardPaintInfo info;
  _SeatP(this.skin, this.seat, this.info);
  @override
  void paint(Canvas canvas, Size size) => skin.paintSeat(canvas, Offset.zero & size, seat, info);
  @override
  bool shouldRepaint(covariant _SeatP o) => o.seat != seat;
}

// tr en de es fr ar fa he ur ru uk pl cs ro hu el it pt nl sv da nb fi ja ko zh hi bn id ms th vi fil
const _tWonIt = ['Kazandın!', 'You won!', 'Gewonnen!', '¡Ganaste!', 'Gagné !', 'لقد فزت!', 'بردی!', 'ניצחת!', 'آپ جیت گئے!', 'Вы победили!', 'Ви перемогли!', 'Wygrałeś!', 'Vyhrál jsi!', 'Ai câștigat!', 'Nyertél!', 'Κέρδισες!', 'Hai vinto!', 'Você venceu!', 'Gewonnen!', 'Du vann!', 'Du vandt!', 'Du vant!', 'Voitit!', '勝ち！', '승리!', '你赢了！', 'आप जीत गए!', 'আপনি জিতেছেন!', 'Kamu menang!', 'Anda menang!', 'คุณชนะ!', 'Bạn thắng!', 'Panalo ka!'];
const _tLostIt = ['Kaybettin', 'You lost', 'Verloren', 'Perdiste', 'Perdu', 'لقد خسرت', 'باختی', 'הפסדת', 'آپ ہار گئے', 'Вы проиграли', 'Ви програли', 'Przegrałeś', 'Prohrál jsi', 'Ai pierdut', 'Vesztettél', 'Έχασες', 'Hai perso', 'Você perdeu', 'Verloren', 'Du förlorade', 'Du tabte', 'Du tapte', 'Hävisit', '負け', '패배', '你输了', 'आप हार गए', 'আপনি হেরেছেন', 'Kamu kalah', 'Anda kalah', 'คุณแพ้', 'Bạn thua', 'Talo ka'];
const _tDrawIt = ['Berabere', 'Draw', 'Unentschieden', 'Empate', 'Match nul', 'تعادل', 'مساوی', 'תיקו', 'برابر', 'Ничья', 'Нічия', 'Remis', 'Remíza', 'Remiză', 'Döntetlen', 'Ισοπαλία', 'Pareggio', 'Empate', 'Gelijkspel', 'Oavgjort', 'Uafgjort', 'Uavgjort', 'Tasapeli', '引き分け', '무승부', '平局', 'बराबरी', 'ড্র', 'Seri', 'Seri', 'เสมอ', 'Hòa', 'Tabla'];
const _tGameOver = ['Oyun bitti', 'Game over', 'Spiel vorbei', 'Fin de la partida', 'Partie terminée', 'انتهت اللعبة', 'بازی تمام شد', 'המשחק נגמר', 'کھیل ختم', 'Игра окончена', 'Гру завершено', 'Koniec gry', 'Konec hry', 'Joc terminat', 'Játék vége', 'Τέλος παιχνιδιού', 'Partita finita', 'Fim de jogo', 'Spel voorbij', 'Spelet slut', 'Spillet er slut', 'Spillet er over', 'Peli päättyi', 'ゲーム終了', '게임 종료', '游戏结束', 'खेल खत्म', 'খেলা শেষ', 'Permainan selesai', 'Permainan tamat', 'จบเกม', 'Kết thúc', 'Tapos ang laro'];
const _tYourTurn = ['Sıra sende', 'Your turn', 'Du bist dran', 'Tu turno', 'À vous', 'دورك', 'نوبت توست', 'תורך', 'آپ کی باری', 'Ваш ход', 'Ваш хід', 'Twój ruch', 'Jsi na tahu', 'Rândul tău', 'Te jössz', 'Σειρά σου', 'Tocca a te', 'Sua vez', 'Jouw beurt', 'Din tur', 'Din tur', 'Din tur', 'Sinun vuorosi', 'あなたの番', '당신 차례', '轮到你了', 'आपकी बारी', 'আপনার পালা', 'Giliranmu', 'Giliran anda', 'ตาของคุณ', 'Đến lượt bạn', 'Ikaw na'];
const _tThinking = ['Rakip düşünüyor…', 'Opponent is thinking…', 'Gegner überlegt…', 'El rival piensa…', "L'adversaire réfléchit…", 'الخصم يفكر…', 'حریف فکر می‌کند…', 'היריב חושב…', 'مخالف سوچ رہا ہے…', 'Соперник думает…', 'Суперник думає…', 'Rywal myśli…', 'Soupeř přemýšlí…', 'Adversarul se gândește…', 'Az ellenfél gondolkodik…', 'Ο αντίπαλος σκέφτεται…', "L'avversario pensa…", 'O rival está pensando…', 'Tegenstander denkt na…', 'Motståndaren tänker…', 'Modstanderen tænker…', 'Motstanderen tenker…', 'Vastustaja miettii…', '相手が考え中…', '상대가 생각 중…', '对手思考中…', 'विरोधी सोच रहा है…', 'প্রতিপক্ষ ভাবছে…', 'Lawan sedang berpikir…', 'Lawan sedang berfikir…', 'คู่แข่งกำลังคิด…', 'Đối thủ đang nghĩ…', 'Nag-iisip ang kalaban…'];
const _tPass = ['Pas', 'Pass', 'Passen', 'Pasar', 'Passer', 'تمرير', 'پاس', 'פס', 'پاس', 'Пас', 'Пас', 'Pas', 'Pas', 'Pas', 'Passz', 'Πάσο', 'Passo', 'Passar', 'Passen', 'Pass', 'Pas', 'Pass', 'Ohi', 'パス', '패스', '过', 'पास', 'পাস', 'Lewati', 'Langkau', 'ผ่าน', 'Bỏ lượt', 'Pasa'];
const _tGoalWin = ['Oyunu kazan', 'Win the game', 'Gewinne die Partie', 'Gana la partida', 'Gagnez la partie', 'اربح المباراة', 'بازی را ببر', 'נצחו במשחק', 'کھیل جیتیں', 'Выиграйте партию', 'Виграйте партію', 'Wygraj partię', 'Vyhraj partii', 'Câștigă partida', 'Nyerd meg a játszmát', 'Κέρδισε την παρτίδα', 'Vinci la partita', 'Vença a partida', 'Win de partij', 'Vinn partiet', 'Vind spillet', 'Vinn partiet', 'Voita peli', '対局に勝とう', '게임에서 이기세요', '赢得对局', 'खेल जीतें', 'খেলায় জিতুন', 'Menangkan permainan', 'Menangi permainan', 'ชนะเกมนี้', 'Thắng ván đấu', 'Manalo sa laro'];
const _tGoalNotLose = ['Kaybetme (berabere de olur)', "Don't lose (a draw counts)", 'Verliere nicht (Remis zählt)', 'No pierdas (el empate vale)', 'Ne perdez pas (la nulle compte)', 'لا تخسر (التعادل يُحتسب)', 'نباز (مساوی هم قبول است)', 'אל תפסידו (תיקו נחשב)', 'ہاریں نہیں (برابری بھی چلے گی)', 'Не проиграйте (ничья засчитывается)', 'Не програйте (нічия зараховується)', 'Nie przegraj (remis się liczy)', 'Neprohraj (remíza se počítá)', 'Nu pierde (egalul contează)', 'Ne veszíts (a döntetlen is jó)', 'Μη χάσεις (μετρά και η ισοπαλία)', 'Non perdere (vale il pareggio)', 'Não perca (empate vale)', 'Verlies niet (gelijkspel telt)', 'Förlora inte (oavgjort räknas)', 'Tab ikke (uafgjort tæller)', 'Ikke tap (uavgjort teller)', 'Älä häviä (tasapeli kelpaa)', '負けないこと（引き分けも可）', '지지 마세요 (무승부도 인정)', '不输即可（平局也算）', 'हारें नहीं (बराबरी भी चलेगी)', 'হারবেন না (ড্র-ও চলবে)', 'Jangan kalah (seri juga dihitung)', 'Jangan kalah (seri pun dikira)', 'อย่าแพ้ (เสมอก็นับ)', 'Đừng thua (hòa cũng tính)', 'Huwag matalo (bilang ang tabla)'];
const _tYou = ['Sen', 'You', 'Du', 'Tú', 'Vous', 'أنت', 'شما', 'אתם', 'آپ', 'Вы', 'Ви', 'Ty', 'Ty', 'Tu', 'Te', 'Εσύ', 'Tu', 'Você', 'Jij', 'Du', 'Du', 'Du', 'Sinä', 'あなた', '나', '你', 'आप', 'আপনি', 'Kamu', 'Anda', 'คุณ', 'Bạn', 'Ikaw'];
