import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/services/audio.dart';
import 'package:studio_core/app/turn_clock.dart';
import 'package:studio_core/core/net_texts.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';
import 'package:studio_core/core/strings.dart';
import 'package:studio_core/experience/a11y.dart' show VoiceAction, VoiceCommand;
import 'package:studio_core/experience/replay.dart';
import 'package:studio_core/experience/voice.dart';
import 'package:studio_core/experience/xp_texts.dart';

import 'ar_view.dart';
import 'board_ai.dart';
import 'board_game.dart';
import 'board_levels.dart';
import 'grid_state.dart';
import 'studio_chrome.dart';
import 'voice_input.dart';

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

  /// Arayüz dili (tahtaya yazı çizen oyunlar için, ör. şehir adları).
  final String lang;
  const BoardPaintInfo({
    this.gameId = '',
    this.lang = 'en',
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

  /// AR masa düğmesi (Satranç/Tavla, destekleyen cihazda).
  bool _ar = false;

  // ---- Arkadaşla oyun kurulumu (Satranç960, katlama küpü) ve satranç saati --
  bool _setup = false;
  List<int> _picks = const [];
  int _clockPick = 0; // 0 süresiz, sonra kClockPresets sırası
  ClockSpec? _clock;
  final List<int> _clockMs = [0, 0];
  int _clockPly = 0;
  int? _flagged; // süresi biten koltuk
  Timer? _clockT;

  /// Oturum içinde son kurulum seçimleri (yeni oyunda önceden seçili gelir).
  static final Map<String, (List<int>, int)> _lastSetup = {};

  bool get _hasSetup => rules.setupOptions.isNotEmpty || rules.clockable;

  bool get _wantsSetup => ctx.spec.mode == GameModeId.versus && ctx.match == null && ctx.resume['snap'] == null && _hasSetup;

  // ---- Çevrimiçi kurulum ve sunucu saatli satranç saati ----------------------
  // Masa sahibinin seçimi maçın ilk kaydı olarak yazılır ("s:seçimler;saat");
  // katılan aynı ayarla oynar. Saat, hamlelerin sunucu zamanından hesaplanır
  // (iki cihaz aynı kalan süreyi görür); süresi biten "f:koltuk" yazılır.
  bool _waitHost = false;
  Timer? _setupT;

  /// Maç günlüğündeki kayıt sayısı (kurulum, hamle, bayrak).
  int _msgN = 0;
  int _setupIdx = -1;
  final List<int> _moveIdx = [], _moveMover = [];
  final Map<int, List<int>> _idxBySeat = {};
  final Map<int, int> _sentAt = {};

  /// Sunucu saati (studio-core ServerClockLink). Eski çekirdekle de derlensin
  /// diye dinamik: yoksa null, saat yerel sayılır.
  _ServerClock? get _sc {
    final dynamic m = ctx.match;
    if (m == null) return null;
    try {
      final now = m.serverNowMs as int;
      return _ServerClock((i) => m.moveServerMs(i) as int?, now);
    } catch (_) {
      return null;
    }
  }

  /// Gecikme payı: sunucu zamanına göre süre bu kadar aşılmadıkça bayrak düşmez.
  static const _lagMs = 1000;

  /// Ağdan (ya da geri dönüşte geçmişten) gelen kayıt.
  void _ingest(int seat, String mv) {
    final idx = _msgN++;
    if (mv.startsWith('s:')) {
      _applySetupMsg(mv, idx);
      return;
    }
    if (mv.startsWith('f:')) {
      final x = int.tryParse(mv.substring(2));
      // Bayrak, o koltuğun bekleyen hamlesi yoksa ve sıra ondaysa geçerlidir.
      if (x != null && x == s.turn && !_inbox.any((e) => e.$1 == x) && _flagged == null && !rules.isOver(s)) {
        _flagged = x;
        _flash = _t(_tTimeUp);
      }
      return;
    }
    _inbox.add((seat, mv));
    _idxBySeat.putIfAbsent(seat, () => []).add(idx);
  }

  /// Kutudan alınan hamle: günlükteki yeri ve hamleyi yapan kaydedilir.
  (int, String) _takeInbox(int i) {
    final e = _inbox.removeAt(i);
    final l = _idxBySeat[e.$1];
    if (l != null && l.isNotEmpty) {
      _moveIdx.add(l.removeAt(0));
      _moveMover.add(e.$1);
    }
    return e;
  }

  /// Bu cihazın gönderdiği kayıt.
  void _sendLogged(String mv, {int? asSeat, bool move = true}) {
    final m = _match;
    if (m == null) return;
    final idx = _msgN++;
    _sentAt[idx] = _sc?.serverNowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (move) {
      _moveIdx.add(idx);
      _moveMover.add(asSeat ?? m.mySeat);
    }
    unawaited(m.send(mv, asSeat: asSeat));
  }

  void _applySetupMsg(String mv, int idx) {
    final body = mv.substring(2).split(';');
    final picks = body.isEmpty || body[0].isEmpty ? <int>[] : [for (final x in body[0].split(',')) int.tryParse(x) ?? 0];
    final cp = body.length > 1 ? int.tryParse(body[1]) ?? 0 : 0;
    _setupIdx = idx;
    s = rules.setupStart(s, picks, SeededRandom(mixSeed([_match?.seed ?? level.seed, 960])));
    _clock = cp <= 0 || !rules.clockable ? null : kClockPresets[(cp - 1).clamp(0, kClockPresets.length - 1)];
    if (_clock != null) {
      _clockMs[0] = _clockMs[1] = _clock!.baseSeconds * 1000;
      _clockPly = s.ply;
      _startClock();
    }
    _setup = false;
    if (_waitHost) {
      _waitHost = false;
      if (mounted) {
        setState(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) => _advance());
      }
    }
  }

  /// Sunucu zamanlı saat: kalan süreler hamlelerin sunucu zamanından.
  void _serverClock() {
    final c = _clock!, sc = _sc!;
    int ts(int i) => sc.moveServerMs(i) ?? _sentAt[i] ?? sc.serverNowMs;
    final rem = [c.baseSeconds * 1000, c.baseSeconds * 1000];
    var prev = ts(_setupIdx);
    int? late;
    for (var k = 0; k < _moveIdx.length; k++) {
      final p = _moveMover[k].clamp(0, 1);
      final t = ts(_moveIdx[k]);
      rem[p] -= t - prev;
      if (rem[p] < -_lagMs && late == null) late = p;
      rem[p] += c.incrementSeconds * 1000;
      prev = t;
    }
    if (late == null && !rules.isOver(s)) rem[s.turn] -= sc.serverNowMs - prev;
    _clockMs[0] = rem[0];
    _clockMs[1] = rem[1];
    if (late != null) {
      // Bir hamle süresi bittikten sonra yapılmış: iki cihaz da aynı sonuca varır.
      _clockMs[late] = 0;
      _flag(late, send: false);
      return;
    }
    final side = s.turn;
    if (_flagged == null && !rules.isOver(s) && !_inbox.any((e) => e.$1 == side)) {
      if (rem[side] <= 0 && _isLocal(side)) {
        _flag(side, send: true);
      } else if (rem[side] < -3000) {
        _flag(side, send: true); // rakip yanıt vermiyor: bayrak istenir
      }
    }
  }

  void _flag(int side, {required bool send}) {
    if (_flagged != null || _ended) return;
    if (send) _sendLogged('f:$side', move: false);
    _clockMs[side] = math.max(0, _clockMs[side]);
    setState(() {
      _flagged = side;
      _flash = _t(_tTimeUp);
    });
    _turn.stop();
    _end();
  }

  /// Testler: kalan süreler (ms).
  @visibleForTesting
  List<int> get debugClock => List.of(_clockMs);

  /// Testler (görüntü ve çevrimiçi denetim): sıradaki yerel koltuğun ilk
  /// tahta hamlesini oynar.
  @visibleForTesting
  void debugPlayFirst() {
    final l = _legal;
    if (l.isEmpty || _busy || _ended) return;
    _play(l.firstWhere((m) => rules.moveLabel(m, ctx.lang) == null, orElse: () => l.first));
  }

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
  bool get _over => _flagged != null || rules.isOver(s) || s.ply >= rules.maxPly;

  /// Kazanan (saat düştüyse saat kuralıyla).
  int get _winnerNow => _flagged != null ? rules.flagWinner(s, _flagged!) : rules.winner(s);

  Outcome _outcome(int seat) {
    if (_flagged == null) return outcomeFor(rules, s, seat);
    final w = _winnerNow;
    if (w < 0) return Outcome.draw;
    return w == seat || rules.sameSide(w, seat) ? Outcome.win : Outcome.loss;
  }

  @override
  void initState() {
    super.initState();
    level = (ctx.generated as GeneratedLevel<BoardLevel>).puzzle;
    final snap = ctx.resume['snap'];
    s = snap is String ? rules.parse(snap) : level.start.copy();
    _seconds = (ctx.resume['secs'] as num?)?.toInt() ?? 0;
    _hints = (ctx.resume['hints'] as num?)?.toInt() ?? 0;
    r = SeededRandom(mixSeed([level.seed, 31, _seconds]));
    if (ArBoard.handles(rules, s)) {
      ArBoard.supported().then((ok) {
        if (ok && mounted) setState(() => _ar = true);
      });
    }
    final clk = ctx.resume['clk'];
    if (clk is List && clk.length == 4) {
      _clock = ClockSpec((clk[0] as num).toInt(), (clk[1] as num).toInt());
      _clockMs[0] = (clk[2] as num).toInt();
      _clockMs[1] = (clk[3] as num).toInt();
      _clockPly = s.ply;
      _startClock();
    } else if (_wantsSetup) {
      _setup = true;
      final last = _lastSetup[rules.id];
      _picks = last != null && last.$1.length == rules.setupOptions.length ? List.of(last.$1) : List.filled(rules.setupOptions.length, 0);
      _clockPick = last?.$2 ?? 0;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_ended && mounted) setState(() => _seconds++);
    });
    final m = _match;
    if (m != null) {
      // Maça geri dönüş: o ana kadarki hamleler beklemeden yeniden oynanır.
      for (final (seat, mv) in m.history) {
        _ingest(seat, mv);
      }
      if (_hasSetup && _setupIdx < 0 && m.history.isEmpty) {
        // Masa sahibi ayarları seçer; katılanlar bekler.
        if (m.isHost) {
          _setup = true;
          // Masa sahibi seçmezse rakip beklemesin: sıra süresi sonunda o anki
          // seçimle başlanır.
          _setupT = Timer(Duration(seconds: TurnClock.seconds), () {
            if (mounted && _setup && !_ended) _startGame();
          });
          final last = _lastSetup[rules.id];
          _picks = last != null && last.$1.length == rules.setupOptions.length ? List.of(last.$1) : List.filled(rules.setupOptions.length, 0);
          _clockPick = last?.$2 ?? 0;
        } else {
          _waitHost = true;
        }
      }
      _sub = m.moves.listen((e) {
        final wasFlag = _flagged;
        _ingest(e.$1, e.$2);
        if (wasFlag == null && _flagged != null) {
          _turn.stop();
          if (mounted) setState(() {});
          _end();
          return;
        }
        final w = _wake;
        _wake = null;
        w?.complete();
        // Koltuğumuz bir süre bota kaldıysa onun hamlesi sıradaki yerel hamledir.
        if (mounted && !_ended && e.$1 == s.turn && _isLocal(s.turn) && !_busy && !rules.needsChance(s)) _advance();
      });
    }
    installVoiceInput();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_setup) _advance();
    });
  }

  // ---- Deneyim: rakip gücü, hız, tekrar/koç, ekran okuyucu, sesli komut ---------
  Duration _d(int ms) => ctx.extras.delay(Duration(milliseconds: ms));

  /// Bölümün rakibi, oyuncunun rakip gücü ayarıyla (0,85 olağan).
  _AiJob _aiJob() {
    final f = ctx.extras.botStrength / 0.85;
    final o = level.opp;
    final depth = (o.depth + (f > 1.1 ? 1 : 0) - (f < 0.75 ? 1 : 0)).clamp(1, 12);
    final noise = f >= 1 ? o.noise / f : o.noise + (1 - f) * 0.8;
    return _AiJob(rules, s.serialize(), depth, o.budget == 0 ? 0 : (o.budget * f).round().clamp(200, 400000), noise, r.nextInt(1 << 30));
  }

  final List<int> _undoRec = [];
  double _spreadSum = 0;
  int _spreadN = 0;

  String _cellLabel(int cell) {
    final name = rules.cellName(s, cell);
    var content = rules.cellContent(s, cell, ctx.lang);
    final st = s;
    if (content == null && st is GridState && cell < st.cells.length) {
      final v = st.cells[cell];
      if (v < 0) {
        content = xpTx('v_empty', ctx.lang);
      } else if (v <= 1 && rules.players == 2) {
        content = ctx.seatName(v);
      }
    }
    return content == null ? name : '$name: $content';
  }

  String _moveName(int m) {
    final special = rules.moveLabel(m, ctx.lang);
    if (special != null) return special;
    if (m == kPass) return _t(_tPass);
    final f = mvFrom(m), to = mvTo(m);
    return f >= 0 ? '${_cellLabel(f)} → ${rules.cellName(s, to)}' : rules.cellName(s, to);
  }

  void _record(int seat, int m, {bool evaluate = false}) {
    double? played, best;
    String? bestLabel;
    if (evaluate) {
      final v = BoardAI(rules, depth: 2, nodeBudget: 20000, r: SeededRandom(mixSeed([level.seed, s.ply, 17]))).rootValues(s);
      if (v.containsKey(m)) {
        final top = v.entries.reduce((a, b) => b.value > a.value ? b : a);
        final lo = v.values.reduce((a, b) => a < b ? a : b);
        played = v[m];
        best = top.value;
        if (top.key != m && top.value > played! + 1e-9) bestLabel = _moveName(top.key);
        if (top.value - lo > 1e-9) {
          _spreadSum += math.min(top.value - lo, 1000);
          _spreadN++;
          ctx.extras.recorder.scale = (_spreadSum / _spreadN).clamp(1.0, 1000.0).toDouble();
        }
      }
    }
    ctx.extras.recorder.record(MoveRecord(
        seat: seat, move: '$m', label: _moveName(m), played: played, best: best, bestLabel: bestLabel));
  }

  /// Sesli komut: "e2", ardından "e4" kareleri seçer; "pas" pas geçer.
  bool _voice(VoiceCommand cmd) {
    if (_busy || _ended) return false;
    final sq = cmd.square;
    final st = s;
    if (sq != null && st is GridState && st.rows > 1) {
      // Kare adı [BoardRules.cellName] ile aynı: sıra alttan sayılır.
      final col = sq.codeUnitAt(0) - 97, row = st.rows - int.parse(sq.substring(1));
      if (col < 0 || col >= st.cols || row < 0 || row >= st.rows) return false;
      _tap(row * st.cols + col);
      return true;
    }
    if (cmd.action == VoiceAction.pass && _legal.contains(kPass)) {
      _play(kPass);
      return true;
    }
    return false;
  }

  /// Sürükleyerek oynama: basılan hücreden bırakılan hücreye.
  int? _dragFrom;

  /// Kurulum bitti: başlangıç durumu ve saat kurulur, oyun başlar.
  void _startGame() {
    _setupT?.cancel();
    _lastSetup[rules.id] = (List.of(_picks), _clockPick);
    if (_match != null) {
      // Çevrimiçi: seçim maçın ilk kaydı olur; katılanlar aynısını uygular.
      final mv = 's:${_picks.join(',')};${rules.clockable ? _clockPick : 0}';
      final idx = _msgN;
      _sendLogged(mv, move: false);
      setState(() => _applySetupMsg(mv, idx));
      _persist();
      _advance();
      return;
    }
    setState(() {
      s = rules.setupStart(s, List.of(_picks), SeededRandom(mixSeed([level.seed, 960, ctx.spec.seed])));
      _clock = _clockPick <= 0 ? null : kClockPresets[_clockPick - 1];
      if (_clock != null) {
        _clockMs[0] = _clockMs[1] = _clock!.baseSeconds * 1000;
        _clockPly = s.ply;
      }
      _setup = false;
    });
    if (_clock != null) _startClock();
    _persist();
    _advance();
  }

  static const _tickMs = 200;

  void _startClock() {
    _clockT?.cancel();
    _clockT = Timer.periodic(const Duration(milliseconds: _tickMs), (_) => _tickClock());
  }

  void _tickClock() {
    final c = _clock;
    if (!mounted || c == null || _ended || _flagged != null || _setup) return;
    if (_match != null && _sc != null && _setupIdx >= 0) {
      _serverClock();
      if (mounted && !_ended) setState(() {});
      return;
    }
    // Yapılan hamleler için ek süre (Fischer); beyaz 0. yarım hamlede oynar.
    while (_clockPly < s.ply) {
      _clockMs[_clockPly % 2] += c.incrementSeconds * 1000;
      _clockPly++;
    }
    if (rules.isOver(s) || s.ply >= rules.maxPly) return;
    final side = s.turn;
    _clockMs[side] -= _tickMs;
    if (_clockMs[side] <= 0) {
      _clockMs[side] = 0;
      setState(() {
        _flagged = side;
        _flash = _t(_tTimeUp);
      });
      _turn.stop();
      _end();
      return;
    }
    setState(() {});
  }

  String _fmtClock(int ms) {
    if (ms < 20000) return '${ms ~/ 1000}.${(ms % 1000) ~/ 100}';
    final sec = (ms + 999) ~/ 1000;
    return '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clockT?.cancel();
    _setupT?.cancel();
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
    if (_match != null && _clock == null && !_setup && !_waitHost && mounted && !_ended && !_over && !_busy && _isLocal(s.turn) && !rules.needsChance(s)) {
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
      if (i >= 0) return int.tryParse(_takeInbox(i).$2);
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
    ctx.saveResume({
      'snap': s.serialize(),
      'secs': _seconds,
      'hints': _hints,
      if (_clock != null) 'clk': [_clock!.baseSeconds, _clock!.incrementSeconds, _clockMs[0], _clockMs[1]],
    });
    // Sıra bekletmeli maç: sıradaki koltuk bildirilir ("sıra sende").
    if (_match != null && !_over) ctx.reportTurn(s.turn);
  }

  List<int> get _legal => !_over && _isLocal(s.turn) && !rules.needsChance(s) ? rules.moves(s) : const [];

  /// Sıra rakipteyse ya da şans olayı bekliyorsa oyunu ilerlet.
  Future<void> _advance() async {
    if (_setup || _waitHost) return;
    while (mounted && !_ended) {
      if (_over) {
        _turn.stop();
        _end();
        return;
      }
      if (rules.needsChance(s)) {
        setState(() => _busy = true);
        if (_inbox.isEmpty) await Future<void>.delayed(_d(450));
        if (!mounted) return;
        final ch = _chance;
        setState(() => rules.applyChance(s, ch));
        ctx.sfx(Sfx.tap);
        continue;
      }
      // Sıradaki koltuğun hamlesi zaten geldiyse (geri dönüş ya da devralma) uygula.
      final q = _inbox.indexWhere((e) => e.$1 == s.turn);
      if (q >= 0) {
        final rm = int.tryParse(_takeInbox(q).$2);
        if (rm != null && rules.moves(s).contains(rm)) {
          _record(s.turn, rm);
          setState(() => rules.apply(s, rm));
        }
        continue;
      }
      if (_isLocal(s.turn)) {
        final legal = rules.moves(s);
        if (legal.length == 1 && legal.first == kPass) {
          setState(() => _flash = _t(_tPass));
          await Future<void>.delayed(_d(700));
          if (!mounted) return;
          setState(() {
            rules.apply(s, kPass);
            _flash = null;
          });
          _sendLogged('$kPass');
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
        _record(seat, rm);
        setState(() => rules.apply(s, rm));
        ctx.sfx(rm == kPass ? Sfx.tap : Sfx.place);
        continue;
      }
      final started = DateTime.now();
      final m = await _ai(_aiJob());
      final spent = DateTime.now().difference(started).inMilliseconds;
      final wait = _d(420).inMilliseconds - spent;
      if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
      if (!mounted || _ended) return;
      _record(seat, m);
      setState(() => rules.apply(s, m));
      if (mt != null) _sendLogged('$m', asSeat: seat);
      ctx.sfx(m == kPass ? Sfx.tap : Sfx.place);
    }
  }

  Offset? _dragAt;

  void _dropDrag(Size size, BoardPaintInfo info) {
    final from = _dragFrom, at = _dragAt;
    _dragFrom = null;
    _dragAt = null;
    if (from == null || at == null || from < 0) return;
    final to = widget.skin.hit(at, size, s, info);
    if (to < 0 || to == from) return;
    if (_selected != from) _tap(from);
    _tap(to);
  }

  Widget _a11yMoves() {
    final ms = _legal.where((m) => m != kPass).take(150).toList();
    return Opacity(
      opacity: 0,
      alwaysIncludeSemantics: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final m in ms)
          Semantics(
            button: true,
            label: _moveName(m),
            onTap: () {
              if (!_busy && !_ended && _legal.contains(m)) _play(m);
            },
            child: const SizedBox(width: 1, height: 1),
          ),
      ]),
    );
  }

  void _tap(int cell) {
    if (_busy || _ended || cell < 0) return;
    final legal = _legal;
    if (legal.isEmpty) return;
    int? pick;
    if (_selected != null) {
      final alt = rules.tapMove(s, _selected!, cell);
      if (alt != null && legal.contains(alt)) pick = alt;
    }
    if (_selected != null && pick == null) {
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
    _undoRec.add(ctx.extras.recorder.moves.length);
    _record(s.turn, m, evaluate: !auto);
    _sendLogged('$m');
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
    if (_undo.isEmpty || _busy || _ended || _match != null || _clock != null) return;
    final rec = ctx.extras.recorder.moves;
    if (_undoRec.isNotEmpty) {
      final n = _undoRec.removeLast();
      if (n < rec.length) rec.length = n;
    }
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
    final special = rules.moveLabel(m, ctx.lang);
    if (special != null) {
      // Düğmeyle oynanan hamle (ör. katla): öneri yazıyla gösterilir.
      setState(() {
        _busy = false;
        _flash = '→ $special';
      });
      Future<void>.delayed(const Duration(milliseconds: 1800), () {
        if (mounted && _flash == '→ $special') setState(() => _flash = null);
      });
      _persist();
      return;
    }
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
    _clockT?.cancel();
    if (_multi) {
      final w = _winnerNow;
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
    final o = _outcome(level.human);
    final won = _flagged == null ? level.goalMet(s) : (level.goal == BoardGoal.win ? o == Outcome.win : o != Outcome.loss);
    ctx.sfx(won ? Sfx.win : Sfx.lose);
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
      lang: ctx.lang,
    );
  }

  @override
  Widget build(BuildContext context) => StudioChrome(child: Builder(builder: _build));

  Widget _setupPanel(BuildContext context) {
    final opts = rules.setupOptions;
    Widget group(List<String> title, List<String> labels, int sel, void Function(int) pick) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_t(title), style: const TextStyle(color: kStudioTextDim, fontWeight: FontWeight.w700, fontSize: 13)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < labels.length; i++)
                StudioChoice(label: labels[i], selected: sel == i, onPressed: () => setState(() => pick(i))),
            ]),
          ]),
        );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: StudioPanel(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              StudioSheetTitle(_t(_tSetup), icon: Icons.tune_rounded),
              for (var k = 0; k < opts.length; k++)
                group(opts[k].title, [for (final c in opts[k].choices) _t(c)], _picks[k], (i) => _picks[k] = i),
              if (rules.clockable)
                group(_tClock, [
                  _t(_tNoClock),
                  for (final c in kClockPresets) '${c.label} ${_t(const [_tBullet, _tBlitz, _tRapid][c.category])}',
                ], _clockPick, (i) => _clockPick = i),
              const SizedBox(height: 16),
              StudioButton.hot(label: _t(_tStartGame), onPressed: _startGame),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _clockRow() {
    Widget one(int seat) {
      final live = !_over && s.turn == seat;
      final low = _clockMs[seat] < 20000;
      return StudioChoice(
        icon: Icons.timer_outlined,
        selected: live,
        hinted: live && low,
        label: '${_multi ? ctx.seatName(seat) : (seat == level.human ? _t(_tYou) : _t(_tRival))}  ${_fmtClock(_clockMs[seat])}',
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 4, children: [one(1), one(0)]),
    );
  }

  Widget _build(BuildContext context) {
    if (_setup) return _setupPanel(context);
    if (_waitHost) {
      return Center(
        child: StudioPanel(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(_t(_tWaitHost), textAlign: TextAlign.center, style: const TextStyle(color: kStudioText, fontWeight: FontWeight.w700)),
          ]),
        ),
      );
    }
    final status = rules.status(s, ctx.lang);
    final myTurn = _isLocal(s.turn) && !_over;
    // Oyun bitince sıra hapı sonucu gösterir ("Rakip düşünüyor"da kalmaz).
    final endText = !_over
        ? null
        : ctx.passAndPlay
            ? _t(_tGameOver)
            : switch (_outcome(_viewer)) {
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
      final maxW = cons.maxWidth - 16, maxH = cons.maxHeight - (status.isNotEmpty ? 160 : 140) - (_clock != null ? 44 : 0);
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
        if (_clock != null) _clockRow(),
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
              // Sürükleyerek oynama: taşı hedef kareye sürükle.
              onPanStart: ctx.extras.dragToPlay && myTurn
                  ? (d) => _dragFrom = widget.skin.hit(d.localPosition, size, s, info)
                  : null,
              onPanUpdate: ctx.extras.dragToPlay && myTurn ? (d) => _dragAt = d.localPosition : null,
              onPanCancel: () => _dragFrom = null,
              child: Listener(
                onPointerUp: (_) => _dropDrag(size, info),
                child: Semantics(
                  key: const ValueKey('board'),
                  label: '${turnText}${status.isEmpty ? '' : '. $status'}',
                  explicitChildNodes: true,
                  child: SizedBox(
                    width: bw,
                    height: bh,
                    child: Stack(children: [
                      Positioned.fill(
                          child: ExcludeSemantics(
                              child: CustomPaint(painter: _BoardP(widget.skin, s, info, s.ply, _selected, _hintTo)))),
                      // Ekran okuyucu: her yasal hamle adıyla bir düğme (TalkBack
                      // / VoiceOver ile tahtaya bakmadan oynanır).
                      if (myTurn && !_busy && !_ended) Positioned(left: 0, top: 0, child: _a11yMoves()),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8, top: 4),
          // Tek elle oynama: düğmeler başparmak tarafında.
          child: Row(
              mainAxisAlignment: ctx.extras.oneHand
                  ? (ctx.leftHanded ? MainAxisAlignment.start : MainAxisAlignment.end)
                  : MainAxisAlignment.spaceEvenly,
              children: [
            VoiceButton(extras: ctx.extras, enabled: myTurn && !_busy && !_ended, onCommand: _voice),
            StudioRoundAction(
                onPressed: _ended || _busy || !myTurn ? null : _hint, icon: Icons.lightbulb, tooltip: ctx.t('hint')),
            if (_match == null)
              StudioRoundAction(
                  onPressed: _undo.isNotEmpty && !_busy && !_ended ? _doUndo : null, icon: Icons.undo, tooltip: ctx.t('undo')),
            if (_ar)
              StudioRoundAction(
                  key: const ValueKey('ar-board'),
                  onPressed: () {
                    final sc = ArBoard.scene(rules, s, '');
                    if (sc != null) unawaited(ArBoard.open(sc, ctx.lang));
                  },
                  icon: Icons.view_in_ar_rounded,
                  tooltip: _t(kArView)),
            for (final m in _legal)
              if (rules.moveLabel(m, ctx.lang) case final lab?)
                StudioChoice(
                    icon: Icons.casino_rounded,
                    onPressed: _busy || _ended ? null : () => _play(m),
                    label: lab),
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

class _ServerClock {
  final int? Function(int i) moveServerMs;
  final int serverNowMs;
  const _ServerClock(this.moveServerMs, this.serverNowMs);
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
const _tSetup = ['Oyun ayarları', 'Game settings', 'Spieleinstellungen', 'Ajustes de la partida', 'Réglages de la partie', 'إعدادات اللعبة', 'تنظیمات بازی', 'הגדרות משחק', 'کھیل کی ترتیبات', 'Настройки партии', 'Налаштування партії', 'Ustawienia gry', 'Nastavení hry', 'Setările jocului', 'Játékbeállítások', 'Ρυθμίσεις παιχνιδιού', 'Impostazioni partita', 'Configurações da partida', 'Spelinstellingen', 'Spelinställningar', 'Spilindstillinger', 'Spillinnstillinger', 'Pelin asetukset', 'ゲーム設定', '게임 설정', '对局设置', 'खेल सेटिंग', 'খেলার সেটিংস', 'Pengaturan permainan', 'Tetapan permainan', 'ตั้งค่าเกม', 'Cài đặt ván', 'Setting ng laro'];
const _tClock = ['Satranç saati', 'Chess clock', 'Schachuhr', 'Reloj de ajedrez', "Pendule d'échecs", 'ساعة الشطرنج', 'ساعت شطرنج', 'שעון שחמט', 'شطرنج گھڑی', 'Шахматные часы', 'Шаховий годинник', 'Zegar szachowy', 'Šachové hodiny', 'Ceas de șah', 'Sakkóra', 'Σκακιστικό ρολόι', 'Orologio', 'Relógio de xadrez', 'Schaakklok', 'Schackklocka', 'Skakur', 'Sjakklokke', 'Shakkikello', '対局時計', '체스 시계', '棋钟', 'शतरंज घड़ी', 'দাবা ঘড়ি', 'Jam catur', 'Jam catur', 'นาฬิกาหมากรุก', 'Đồng hồ cờ', 'Orasan ng chess'];
const _tNoClock = ['Süresiz', 'No clock', 'Ohne Uhr', 'Sin reloj', 'Sans pendule', 'بلا ساعة', 'بدون ساعت', 'ללא שעון', 'بغیر گھڑی', 'Без часов', 'Без годинника', 'Bez zegara', 'Bez hodin', 'Fără ceas', 'Óra nélkül', 'Χωρίς ρολόι', 'Senza orologio', 'Sem relógio', 'Zonder klok', 'Utan klocka', 'Uden ur', 'Uten klokke', 'Ei kelloa', '時間なし', '시간 제한 없음', '不计时', 'बिना घड़ी', 'ঘড়ি ছাড়া', 'Tanpa jam', 'Tanpa jam', 'ไม่จับเวลา', 'Không giờ', 'Walang orasan'];
const _tBullet = ['Bullet', 'Bullet', 'Bullet', 'Bala', 'Bullet', 'رصاصة', 'بولت', 'בולט', 'بلٹ', 'Пуля', 'Куля', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'Bullet', 'ブレット', '불릿', '超快棋', 'बुलेट', 'বুলেট', 'Bullet', 'Bullet', 'บุลเล็ต', 'Cờ chớp', 'Bullet'];
const _tBlitz = ['Yıldırım', 'Blitz', 'Blitz', 'Blitz', 'Blitz', 'خاطف', 'برق‌آسا', 'בזק', 'بلٹز', 'Блиц', 'Бліц', 'Błyskawiczne', 'Bleskové', 'Blitz', 'Villám', 'Μπλιτς', 'Lampo', 'Blitz', 'Snelschaak', 'Blixt', 'Lyn', 'Lyn', 'Salamashakki', '早指し', '블리츠', '快棋', 'ब्लिट्ज़', 'ব্লিৎজ', 'Kilat', 'Kilat', 'บลิตซ์', 'Cờ nhanh', 'Blitz'];
const _tRapid = ['Hızlı', 'Rapid', 'Schnellschach', 'Rápidas', 'Rapide', 'سريع', 'سریع', 'מהיר', 'تیز', 'Рапид', 'Рапід', 'Szybkie', 'Rapid', 'Rapid', 'Rapid', 'Γρήγορο', 'Rapid', 'Rápido', 'Rapid', 'Snabbschack', 'Hurtig', 'Hurtig', 'Pikashakki', '早碁型', '래피드', '快速棋', 'रैपिड', 'র‍্যাপিড', 'Cepat', 'Pantas', 'แรพิด', 'Cờ nhanh 15', 'Rapid'];
const _tStartGame = ['Başla', 'Start', 'Los', 'Empezar', 'Commencer', 'ابدأ', 'شروع', 'התחל', 'شروع کریں', 'Начать', 'Почати', 'Zacznij', 'Začít', 'Începe', 'Kezdés', 'Ξεκίνα', 'Inizia', 'Começar', 'Begin', 'Starta', 'Start', 'Start', 'Aloita', '開始', '시작', '开始', 'शुरू करें', 'শুরু করো', 'Mulai', 'Mula', 'เริ่ม', 'Bắt đầu', 'Simulan'];
const _tTimeUp = ['Süre bitti', 'Time is up', 'Zeit abgelaufen', 'Se acabó el tiempo', 'Temps écoulé', 'انتهى الوقت', 'وقت تمام شد', 'הזמן נגמר', 'وقت ختم', 'Время вышло', 'Час вийшов', 'Koniec czasu', 'Čas vypršel', 'Timpul a expirat', 'Lejárt az idő', 'Τέλος χρόνου', 'Tempo scaduto', 'Tempo esgotado', 'Tijd is om', 'Tiden är ute', 'Tiden er gået', 'Tiden er ute', 'Aika loppui', '時間切れ', '시간 종료', '超时', 'समय समाप्त', 'সময় শেষ', 'Waktu habis', 'Masa tamat', 'หมดเวลา', 'Hết giờ', 'Ubos na ang oras'];
const _tRival = ['Rakip', 'Opponent', 'Gegner', 'Rival', 'Adversaire', 'الخصم', 'حریف', 'יריב', 'حریف', 'Соперник', 'Суперник', 'Rywal', 'Soupeř', 'Adversar', 'Ellenfél', 'Αντίπαλος', 'Avversario', 'Rival', 'Tegenstander', 'Motståndare', 'Modstander', 'Motstander', 'Vastustaja', '相手', '상대', '对手', 'विरोधी', 'প্রতিপক্ষ', 'Lawan', 'Lawan', 'คู่แข่ง', 'Đối thủ', 'Kalaban'];
const _tWaitHost = ['Masa sahibi oyun ayarlarını seçiyor…', 'The host is choosing the game settings…', 'Der Gastgeber wählt die Einstellungen…', 'El anfitrión elige los ajustes…', "L'hôte choisit les réglages…", 'المضيف يختار إعدادات اللعبة…', 'میزبان تنظیمات بازی را انتخاب می‌کند…', 'המארח בוחר את הגדרות המשחק…', 'میزبان کھیل کی ترتیبات چن رہا ہے…', 'Хозяин стола выбирает настройки…', 'Господар столу обирає налаштування…', 'Gospodarz wybiera ustawienia gry…', 'Hostitel volí nastavení hry…', 'Gazda alege setările jocului…', 'A házigazda választja a beállításokat…', 'Ο οικοδεσπότης επιλέγει τις ρυθμίσεις…', "L'host sceglie le impostazioni…", 'O anfitrião escolhe as configurações…', 'De gastheer kiest de instellingen…', 'Värden väljer inställningar…', 'Værten vælger indstillinger…', 'Verten velger innstillinger…', 'Isäntä valitsee asetukset…', 'ホストが設定を選んでいます…', '방장이 게임 설정을 고르는 중…', '房主正在选择对局设置…', 'मेज़बान खेल सेटिंग चुन रहा है…', 'হোস্ট খেলার সেটিংস বাছছেন…', 'Tuan rumah memilih pengaturan…', 'Hos sedang memilih tetapan…', 'เจ้าของโต๊ะกำลังเลือกการตั้งค่า…', 'Chủ bàn đang chọn cài đặt…', 'Pumipili ang host ng setting…'];
