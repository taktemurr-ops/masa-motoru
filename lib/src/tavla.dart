import 'dart:math' as math;

import 'package:studio_core/core/rng.dart';
import 'package:studio_core/core/strings.dart';

import 'board_game.dart';
import 'grid_state.dart';

/// Tavla (ve çeşitleri). cells: 0..23 noktalar (pozitif: oyuncu 0'ın pulu,
/// negatif: oyuncu 1), 24 oyuncu 0 kırık, 25 oyuncu 1 kırık, 26/27 toplanan.
/// Oyuncu 0 23 → 0 yönünde, oyuncu 1 0 → 23 yönünde ilerler.
/// vars: [0] bitti, [1..4] kalan zarlar (0 kullanıldı), [5] zar atıldı mı,
/// [6] kazanç tipi (1 tek, 2 mars, 3 katmerli mars), [7] sıkıştırılan (Plakoto)
/// noktaların bit kümesi değil; Plakoto için ayrıca pins listesi tutulur.
/// hyper: 3 pulla tavla; nack: farklı dizilişle tavla; race: temassız
/// toplama yarışı. Bu üçü tavla kurallarıyla oynanır.
/// narde: uzun tavla; fevga gibi aynı yönde ve vurmasız, ama her turda
/// başlangıç noktasından yalnızca bir pul çıkabilir.
enum TavlaVariant { tavla, plakoto, fevga, hyper, nack, race, narde }

/// Katlama küpü hamleleri (tahta karesi değil; düğmeyle oynanır).
const kTavlaRoll = 1020, kTavlaDouble = 1021, kTavlaTake = 1019, kTavlaDrop = 1018;

class TavlaState extends GridState {
  /// Plakoto: noktada altta sıkışmış rakip pulun sahibi (+1: oyuncu 0, -1: oyuncu 1, 0 yok).
  final List<int> pins;
  TavlaState(List<int> cells, List<int> vars, this.pins) : super(28, 1, cells, vars);

  @override
  TavlaState copy() => copyBase(TavlaState(List.of(cells), List.of(vars), List.of(pins)));

  // Katlama küpü (pins 27..30): 27 küp oyunda mı, 28 küp üssü (değer 2^n),
  // 29 sahibi (0 ortada, 1 oyuncu 0, 2 oyuncu 1), 30 durum (0 karar
  // bekliyor, 1 katlama önerildi, 2 bu tur zar atmaya karar verildi).
  bool get cubeOn => pins.length > 30 && pins[27] == 1;
  int get cubeValue => cubeOn ? 1 << pins[28] : 1;
  int get cubeOwner => cubeOn ? pins[29] - 1 : -1;
  bool get cubeOffered => cubeOn && pins[30] == 1;

  // Maç (pins 31..35): 31 hedef puan (0: tek oyun), 32/33 oyuncuların puanı,
  // 34 Crawford (0 önce, 1 Crawford oyunu, 2 sonrası), 35 yeni oyunun açılış
  // atışı bekleniyor.
  int get matchTo => pins.length > 35 ? pins[31] : 0;
  int matchScore(int p) => pins.length > 35 ? pins[32 + p] : 0;
  bool get crawfordGame => pins.length > 35 && pins[34] == 1;

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'pn': pins};
}

/// Katlama küpü (cube; WBF/USBGF tavla kuralları, bkz. bkgm.com/rules.html):
/// sırası gelen oyuncu zar atmadan önce, küp ortadaysa ya da kendisindeyse
/// oyunun değerini ikiye katlamayı önerebilir. Rakip kabul ederse küp iki
/// katına çıkar ve kabul edenin olur (yalnız o yeniden katlayabilir); reddederse
/// oyunu küpün o anki değeriyle kaybeder. Oyun sonunda kazanılan puan: küp ×
/// (1 tek, 2 mars, 3 katmerli mars). En çok 64.
/// Tavla ev kuralları (oyun içi ayarlar): Crawford kuralı, çift zarda
/// dört hamle, mars iki puan. Maç uzunluğu [TavlaRules.matchTo] ile.
class TavlaHouse {
  final bool crawford, doublesFour, mars;
  const TavlaHouse({this.crawford = true, this.doublesFour = true, this.mars = true});
}

class TavlaRules extends BoardRules<TavlaState> {
  final TavlaVariant variant;

  /// Küp oyunda mı (yeni oyunun başlangıç durumu için). Arkadaşla oyunda
  /// kurulum ekranından da açılır ([setupStart]).
  final bool cube;

  /// Maç: bu puana ilk ulaşan kazanır (0: tek oyun). Arkadaşla ve
  /// çevrimiçi oyunda kurulumdan da seçilir.
  final int matchTo;
  final TavlaHouse house;
  const TavlaRules([this.variant = TavlaVariant.tavla, this.cube = false, this.matchTo = 0, this.house = const TavlaHouse()]);

  /// Ev kuralları: maç uzunluğu (1 = tek oyun), Crawford, katlama küpü,
  /// çift zar, mars.
  @override
  BoardRules withHouseRules(Map<String, Object> r) {
    if (r.isEmpty) return this;
    bool b(String k, bool d) => r[k] is bool ? r[k] as bool : d;
    final len = r['matchLength'];
    return TavlaRules(
        variant,
        b('cube', cube),
        len is int && len >= 1 && len <= 25 ? (len == 1 ? 0 : len) : matchTo,
        TavlaHouse(
          crawford: b('crawford', house.crawford),
          doublesFour: b('doublesBonus', house.doublesFour),
          mars: b('mars', house.mars),
        ));
  }

  int _type(TavlaState s) => house.mars ? math.max(1, s.vars[6]) : 1;

  /// Seçilebilen maç uzunlukları.
  static const matchLengths = [0, 3, 5, 7];

  /// Küp kurallarının geçerli olduğu çeşitler (vurmalı tavla ailesi).
  bool get cubeAllowed => hits;

  @override
  String get id => 'tavla-${variant.name}';

  @override
  bool get stochastic => true;

  @override
  int get maxPly => 6000;

  static const bar0 = 24, bar1 = 25, off0 = 26, off1 = 27;

  /// Tavla kurallarıyla (vurma, kırık) oynanan çeşit mi.
  bool get hits => variant == TavlaVariant.tavla || variant == TavlaVariant.hyper || variant == TavlaVariant.nack || variant == TavlaVariant.race;

  /// Fevga ve Narde: iki taraf aynı yönde gider.
  bool get sameWay => variant == TavlaVariant.fevga || variant == TavlaVariant.narde;

  /// Narde: başlangıç noktası.
  int head(int p) => p == 0 ? 23 : 11;

  /// Narde: bu turda baştan çıkabilecek pul sayısı. İlk turda 6-6, 4-4 ya
  /// da 3-3 gelirse iki pul çıkabilir. pins[24]: bu turda baştan çıkan,
  /// pins[25]: turun çift zarı, pins[26]: tur başında baştaki pul sayısı.
  int headLimit(TavlaState s) => s.pins[26] == 15 && (s.pins[25] == 6 || s.pins[25] == 4 || s.pins[25] == 3) ? 2 : 1;

  /// Oyuncu başına pul sayısı.
  int get checkers => variant == TavlaVariant.hyper ? 3 : 15;

  @override
  TavlaState initial(SeededRandom r) {
    final s = TavlaState(_startCells(), List.filled(8, 0), List.filled(36, 0));
    if (cube && cubeAllowed) s.pins[27] = 1;
    s.pins[31] = matchTo;
    _opening(s, r);
    return s;
  }

  /// İlk atış: zarlar eşit gelmezse büyük atan başlar (zarlarını kullanır).
  void _opening(TavlaState s, SeededRandom r) {
    var a = 0, b = 0;
    while (a == b) {
      a = 1 + r.nextInt(6);
      b = 1 + r.nextInt(6);
    }
    s.turn = a > b ? 0 : 1;
    _setDice(s, a, b);
  }

  List<int> _startCells() {
    final c = List.filled(28, 0);
    switch (variant) {
      case TavlaVariant.tavla:
        c[23] = 2;
        c[12] = 5;
        c[7] = 3;
        c[5] = 5;
        c[0] = -2;
        c[11] = -5;
        c[16] = -3;
        c[18] = -5;
      case TavlaVariant.plakoto:
        c[23] = 15;
        c[0] = -15;
      case TavlaVariant.fevga:
      case TavlaVariant.narde:
        // Fevga/Narde: iki taraf da aynı yönde, karşı köşelerden başlar.
        c[23] = 15;
        c[11] = -15;
      case TavlaVariant.hyper:
        for (var i = 0; i < 3; i++) {
          c[23 - i] = 1;
          c[i] = -1;
        }
      case TavlaVariant.nack:
        c[23] = 2;
        c[22] = 2;
        c[12] = 4;
        c[7] = 3;
        c[5] = 4;
        c[0] = -2;
        c[1] = -2;
        c[11] = -4;
        c[16] = -3;
        c[18] = -4;
      case TavlaVariant.race:
        const pts = [11, 9, 7, 5, 3, 1], n = [3, 3, 3, 2, 2, 2];
        for (var i = 0; i < 6; i++) {
          c[pts[i]] = n[i];
          c[23 - pts[i]] = -n[i];
        }
    }
    return c;
  }

  void _setDice(TavlaState s, int a, int b) {
    s.vars[5] = 1;
    if (variant == TavlaVariant.narde) {
      s.pins[24] = 0;
      s.pins[25] = a == b ? a : 0;
      s.pins[26] = mine(s, head(s.turn), s.turn);
    }
    if (a == b) {
      // Ev kuralı kapalıysa çift zar da iki hamle sayılır.
      for (var i = 1; i <= 4; i++) {
        s.vars[i] = i <= 2 || house.doublesFour ? a : 0;
      }
    } else {
      s.vars[1] = a;
      s.vars[2] = b;
      s.vars[3] = 0;
      s.vars[4] = 0;
    }
  }

  @override
  bool needsChance(TavlaState s) => !isOver(s) && s.vars[5] == 0 && (!_cubeDecision(s) || (s.pins.length > 35 && s.pins[35] == 1));

  /// Sırası gelen oyuncu katlayabilir mi (zar atmadan önce).
  /// Crawford oyununda katlanmaz (maç puanına bir kalan oyuncunun ilk oyunu).
  bool canDouble(TavlaState s) =>
      s.cubeOn &&
      !isOver(s) &&
      !s.crawfordGame &&
      !(s.pins.length > 35 && s.pins[35] == 1) &&
      s.vars[5] == 0 &&
      s.pins[30] == 0 &&
      (s.cubeOwner < 0 || s.cubeOwner == s.turn) &&
      s.pins[28] < 6;

  /// Zar öncesi karar bekleniyor: katla / zar at ya da kabul / pes.
  bool _cubeDecision(TavlaState s) => canDouble(s) || s.cubeOffered;

  /// Oyunun kazandırdığı puan: küp × kazanç tipi (pes edilirse küp).
  int points(TavlaState s) => isOver(s) ? s.cubeValue * _type(s) : 0;

  /// Zar atılınca küp kararı sıfırlanır (sıra karşıya geçerken).
  void _nextTurn(TavlaState s, int p) {
    s.turn = 1 - p;
    s.vars[5] = 0;
    if (s.pins.length > 30 && s.pins[30] == 2) s.pins[30] = 0;
  }

  @override
  void applyChance(TavlaState s, SeededRandom r) {
    if (s.pins.length > 35 && s.pins[35] == 1) {
      // Maçta yeni oyunun açılış atışı.
      s.pins[35] = 0;
      _opening(s, r);
      return;
    }
    _setDice(s, 1 + r.nextInt(6), 1 + r.nextInt(6));
  }

  int sign(int p) => p == 0 ? 1 : -1;
  int mine(TavlaState s, int i, int p) => i < 24 ? (s.cells[i] * sign(p)).clamp(0, 15) : 0;
  int theirs(TavlaState s, int i, int p) => i < 24 ? (-s.cells[i] * sign(p)).clamp(0, 15) : 0;

  /// Oyuncunun yolundaki sıra (0 = başlangıç, 23 = son nokta).
  int progress(int i, int p) {
    if (sameWay && p == 1) return (11 - i + 24) % 24;
    return p == 0 ? 23 - i : i;
  }

  /// Yoldaki sıradan nokta.
  int pointAt(int prog, int p) {
    if (sameWay && p == 1) return (11 - prog + 24) % 24;
    return p == 0 ? 23 - prog : prog;
  }

  bool allHome(TavlaState s, int p) {
    if (s.cells[p == 0 ? bar0 : bar1] > 0) return false;
    for (var i = 0; i < 24; i++) {
      if (mine(s, i, p) > 0 && progress(i, p) < 18) return false;
    }
    if (variant == TavlaVariant.plakoto) {
      for (var i = 0; i < 24; i++) {
        if (s.pins[i] == sign(p) && progress(i, p) < 18) return false;
      }
    }
    return true;
  }

  bool _canLand(TavlaState s, int to, int p) {
    final t = theirs(s, to, p);
    switch (variant) {
      case TavlaVariant.tavla:
      case TavlaVariant.hyper:
      case TavlaVariant.nack:
      case TavlaVariant.race:
        return t <= 1;
      case TavlaVariant.plakoto:
        return t == 0 || (t == 1 && s.pins[to] == 0);
      case TavlaVariant.fevga:
      case TavlaVariant.narde:
        return t == 0;
    }
  }

  /// Tek zar için yasal adımlar: (from, to).
  List<(int, int)> _steps(TavlaState s, int p, int die) {
    final out = <(int, int)>[];
    final bar = p == 0 ? bar0 : bar1;
    if (hits && s.cells[bar] > 0) {
      final to = pointAt(die - 1, p);
      if (_canLand(s, to, p)) out.add((bar, to));
      return out;
    }
    final home = allHome(s, p);
    for (var i = 0; i < 24; i++) {
      if (mine(s, i, p) == 0) continue;
      if (variant == TavlaVariant.narde && i == head(p) && s.pins[24] >= headLimit(s)) continue;
      final prog = progress(i, p) + die;
      if (prog <= 23) {
        final to = pointAt(prog, p);
        if (_canLand(s, to, p)) out.add((i, to));
      } else if (home) {
        // Toplama: tam zar ya da en arkadaki pul büyük zarla.
        var further = false;
        for (var j = 0; j < 24; j++) {
          if (mine(s, j, p) > 0 && progress(j, p) < progress(i, p)) further = true;
        }
        if (prog == 24 || !further) out.add((i, p == 0 ? off0 : off1));
      }
    }
    return out;
  }

  List<int> dice(TavlaState s) => _dice(s);
  List<int> _dice(TavlaState s) => [for (var i = 1; i <= 4; i++) if (s.vars[i] > 0) s.vars[i]];

  /// En uzun kullanılabilen zar dizisi.
  int _maxUse(TavlaState s, int depth) {
    if (depth == 0) return 0;
    var best = 0;
    final seen = <int>{};
    for (final d in _dice(s)) {
      if (!seen.add(d)) continue;
      for (final (f, t) in _steps(s, s.turn, d)) {
        final c = s.copy();
        _do(c, f, t, d);
        final v = 1 + _maxUse(c, depth - 1);
        if (v > best) best = v;
        if (best == depth) return best;
      }
    }
    return best;
  }

  @override
  List<int> moves(TavlaState s) {
    if (isOver(s)) return const [];
    if (s.cubeOffered) return const [kTavlaTake, kTavlaDrop];
    if (canDouble(s)) return const [kTavlaRoll, kTavlaDouble];
    if (needsChance(s)) return const [];
    final dice = _dice(s);
    if (dice.isEmpty) return const [kPass];
    final need = _maxUse(s, dice.length);
    if (need == 0) return const [kPass];
    final out = <int>[];
    final seen = <int>{};
    var maxDie = 0;
    for (final d in dice) {
      if (!seen.add(d)) continue;
      for (final (f, t) in _steps(s, s.turn, d)) {
        final c = s.copy();
        _do(c, f, t, d);
        if (1 + _maxUse(c, dice.length - 1) >= need) {
          out.add(mv(f, t, d));
          if (d > maxDie) maxDie = d;
        }
      }
    }
    // Yalnız bir zar oynanabiliyorsa büyük olan oynanır.
    if (need == 1 && dice.length == 2 && dice[0] != dice[1]) {
      final big = out.where((m) => mvExtra(m) == maxDie).toList();
      if (big.isNotEmpty) return big;
    }
    return out.isEmpty ? const [kPass] : out;
  }

  void _do(TavlaState s, int f, int t, int die) {
    final p = s.turn;
    final sg = sign(p);
    if (f >= 24) {
      s.cells[f]--;
    } else {
      s.cells[f] -= sg;
      if (variant == TavlaVariant.narde && f == head(p)) s.pins[24]++;
      if (variant == TavlaVariant.plakoto && s.cells[f] == 0 && s.pins[f] != 0) {
        // Sıkışan pul serbest kalır.
        s.cells[f] = s.pins[f];
        s.pins[f] = 0;
      }
    }
    if (t >= 26) {
      s.cells[t]++;
    } else {
      if (theirs(s, t, p) == 1) {
        if (hits) {
          s.cells[t] = 0;
          s.cells[p == 0 ? bar1 : bar0]++;
        } else if (variant == TavlaVariant.plakoto) {
          s.pins[t] = -sg;
          s.cells[t] = 0;
          // Anne kuralı: rakibin başlangıç noktasındaki son pulu (hiç
          // çıkmamış) sıkıştırılırsa oyun biter, sıkıştıran iki kat kazanır;
          // sıkıştıranın kendi annesi de yerindeyse kural işlemez.
          if (progress(t, 1 - p) == 0 && mine(s, pointAt(0, p), p) == 0) {
            s.vars[0] = 1;
            s.vars[6] = 2;
            s.vars[7] = p;
          }
        }
      }
      s.cells[t] += sg;
    }
    for (var i = 1; i <= 4; i++) {
      if (s.vars[i] == die) {
        s.vars[i] = 0;
        break;
      }
    }
  }

  @override
  void apply(TavlaState s, int m) {
    if (m == kTavlaRoll || m == kTavlaDouble || m == kTavlaTake || m == kTavlaDrop) {
      _cube(s, m);
    } else {
      _applyGame(s, m);
    }
    if (s.matchTo > 0 && s.vars[0] == 1 && s.pins[31] > 0) scoreGame(s);
  }

  /// Maçta bir oyun bitti: kazanana küp × kazanç tipi yazılır; hedefe
  /// ulaşılmadıysa yeni oyun kurulur (Crawford: bir oyuncu hedefe bir puan
  /// kala oynanan ilk oyunda katlama yok; sonraki oyunlarda yine var).
  void scoreGame(TavlaState s) {
    final w = s.vars[7];
    final int pts = s.cubeValue * _type(s);
    s.pins[32 + w] += pts;
    if (s.pins[32 + w] >= s.matchTo) return; // maç bitti (vars[0] = 1 kalır)
    if (s.pins[34] == 1) {
      s.pins[34] = 2;
    } else if (house.crawford && s.pins[34] == 0 && (s.pins[32] == s.matchTo - 1 || s.pins[33] == s.matchTo - 1)) {
      s.pins[34] = 1;
    }
    final fresh = _startCells();
    for (var i = 0; i < 28; i++) {
      s.cells[i] = fresh[i];
    }
    for (var i = 0; i < 8; i++) {
      s.vars[i] = 0;
    }
    for (var i = 0; i < 27; i++) {
      s.pins[i] = 0;
    }
    s.pins[28] = 0;
    s.pins[29] = 0;
    s.pins[30] = 0;
    s.pins[35] = 1; // açılış atışı (şans olayı)
    s.last = -1;
  }

  bool matchOver(TavlaState s) => s.matchTo > 0 && (s.matchScore(0) >= s.matchTo || s.matchScore(1) >= s.matchTo);

  void _applyGame(TavlaState s, int m) {
    final p = s.turn;
    s.ply++;
    if (m == kPass) {
      for (var i = 1; i <= 4; i++) {
        s.vars[i] = 0;
      }
    } else {
      _do(s, mvFrom(m), mvTo(m), mvExtra(m));
      s.last = mvTo(m);
      if (isOver(s)) return; // Plakoto anne kuralı
      if (variant == TavlaVariant.plakoto) s.pins[24] = 0;
    }
    if (variant == TavlaVariant.plakoto && m == kPass) {
      // İki taraf da kilitlenirse (sıkışan pullar yüzünden kimse oynayamıyor)
      // oyun sonsuza dek sürmesin: 12 boş tur sonra pip sayısı az olan kazanır.
      s.pins[24]++;
      if (s.pins[24] >= 12) {
        s.vars[0] = 1;
        s.vars[6] = 1;
        s.vars[7] = pips(s, 0) <= pips(s, 1) ? 0 : 1;
        return;
      }
    }
    if (s.cells[p == 0 ? off0 : off1] >= checkers) {
      s.vars[0] = 1;
      final o = 1 - p;
      var type = 1;
      if (s.cells[o == 0 ? off0 : off1] == 0) {
        type = 2;
        var back = s.cells[o == 0 ? bar0 : bar1] > 0;
        for (var i = 0; i < 24; i++) {
          if (mine(s, i, o) > 0 && progress(i, o) < 6) back = true;
        }
        if (back && hits) type = 3;
      }
      s.vars[6] = type;
      s.vars[7] = p;
      return;
    }
    if (_dice(s).isEmpty) {
      _nextTurn(s, p);
    } else if (m != kPass && _maxUse(s, 1) == 0) {
      // Kalan zar oynanamıyor: sıra geçer.
      for (var i = 1; i <= 4; i++) {
        s.vars[i] = 0;
      }
      _nextTurn(s, p);
    } else if (m == kPass) {
      _nextTurn(s, p);
    }
  }

  void _cube(TavlaState s, int m) {
    final p = s.turn;
    switch (m) {
      case kTavlaRoll:
        s.pins[30] = 2;
      case kTavlaDouble:
        s.pins[30] = 1;
        s.turn = 1 - p; // karşı taraf yanıtlar
      case kTavlaTake:
        s.pins[28]++;
        s.pins[29] = p + 1; // küp kabul edenin
        s.pins[30] = 2; // katlayan zar atar
        s.turn = 1 - p;
      case kTavlaDrop:
        // Reddeden küpün o anki değeriyle kaybeder (mars sayılmaz).
        s.pins[30] = 0;
        s.vars[0] = 1;
        s.vars[6] = 1;
        s.vars[7] = 1 - p;
    }
  }

  /// Kazanma olasılığının kaba tahmini ([evaluate] → 0..1).
  double winChance(TavlaState s, int p) => 1 / (1 + math.exp(-evaluate(s, p) / 14));

  /// Küp kararı: önde ve kazanma şansı yüksekse katla; şansı dörtte birin
  /// altındaysa pes et (WBF/USBGF: kabul için yaklaşık %25 eşiği).
  int cubeDecision(TavlaState s, double noise, SeededRandom r) {
    final p = s.turn;
    final w = winChance(s, p) + (r.nextDouble() - 0.5) * noise * 0.2;
    if (s.cubeOffered) return w >= 0.25 ? kTavlaTake : kTavlaDrop;
    return w >= 0.7 && w < 0.95 ? kTavlaDouble : kTavlaRoll;
  }

  @override
  String? moveLabel(int m, String lang) => switch (m) {
        kTavlaRoll => Strings.pick(_tRoll, lang),
        kTavlaDouble => Strings.pick(_tDouble, lang),
        kTavlaTake => Strings.pick(_tTake, lang),
        kTavlaDrop => Strings.pick(_tDrop, lang),
        _ => null,
      };

  @override
  bool isOver(TavlaState s) => s.vars[0] == 1;

  @override
  int winner(TavlaState s) => isOver(s) ? s.vars[7] : -1;

  int pips(TavlaState s, int p) {
    var n = s.cells[p == 0 ? bar0 : bar1] * 25;
    for (var i = 0; i < 24; i++) {
      n += mine(s, i, p) * (24 - progress(i, p));
    }
    if (variant == TavlaVariant.plakoto) {
      for (var i = 0; i < 24; i++) {
        if (s.pins[i] == sign(p)) n += 24 - progress(i, p) + 10;
      }
    }
    return n;
  }

  @override
  double evaluate(TavlaState s, int player) {
    final o = 1 - player;
    var v = (pips(s, o) - pips(s, player)) * 0.6;
    for (var i = 0; i < 24; i++) {
      final a = mine(s, i, player), b = mine(s, i, o);
      if (a == 1) v -= sameWay ? 0 : 2.5 * (progress(i, player) > 12 ? 1.4 : 1);
      if (a >= 2) v += 1.5;
      if (b == 1) v += sameWay ? 0 : 2;
      if (b >= 2) v -= 1.2;
    }
    v += (s.cells[player == 0 ? off0 : off1] - s.cells[o == 0 ? off0 : off1]) * 3;
    return v;
  }

  /// Hızlı politika: her ilk adım için kalan zarları açgözlü oynayıp
  /// son konumu değerlendir.
  @override
  int? policy(TavlaState s, double noise, SeededRandom r) {
    final ms = moves(s);
    if (ms.length == 1) return ms.first;
    if (ms.contains(kTavlaRoll) || ms.contains(kTavlaTake)) return cubeDecision(s, noise, r);
    final p = s.turn;
    var best = ms.first;
    var bv = -1e9;
    for (final m in ms) {
      final c = s.copy();
      apply(c, m);
      var guard = 0;
      while (c.turn == p && !isOver(c) && !needsChance(c) && guard++ < 4) {
        final next = moves(c);
        if (next.isEmpty || next.first == kPass) break;
        var nb = next.first;
        var nv = -1e9;
        for (final x in next) {
          final d = c.copy();
          apply(d, x);
          final v = isOver(d) ? 1e6 : evaluate(d, p);
          if (v > nv) {
            nv = v;
            nb = x;
          }
        }
        apply(c, nb);
      }
      final v = (isOver(c) && winner(c) == p ? 1e6 : evaluate(c, p)) + r.nextDouble() * noise * 25;
      if (v > bv) {
        bv = v;
        best = m;
      }
    }
    return best;
  }

  @override
  String status(TavlaState s, String lang) {
    var base = '● ${pips(s, 0)}  ·  ○ ${pips(s, 1)}';
    if (s.matchTo > 0) {
      base = '${Strings.pick(_tMatch, lang)} ${s.matchTo}: ● ${s.matchScore(0)} – ${s.matchScore(1)} ○'
          '${s.crawfordGame ? '  ·  Crawford' : ''}  ·  $base';
    }
    if (!s.cubeOn) return base;
    final own = s.cubeOwner < 0 ? '' : (s.cubeOwner == 0 ? ' ●' : ' ○');
    final offer = s.cubeOffered ? '  ·  ${Strings.pick(_tOffered, lang)}' : '';
    return '$base  ·  ${Strings.pick(_tCube, lang)} ×${s.cubeValue}$own$offer';
  }

  @override
  List<BoardOption> get setupOptions => cubeAllowed
      ? const [
          BoardOption('cube', _tCube, [_tOff, _tOn]),
          BoardOption('match', _tMatch, [_tOneGame, _t3, _t5, _t7]),
        ]
      : const [];

  @override
  TavlaState setupStart(TavlaState start, List<int> picks, SeededRandom r) {
    final s = start.copy();
    if (picks.isNotEmpty && cubeAllowed) {
      s.pins[27] = picks[0] == 1 ? 1 : 0;
      s.pins[28] = 0;
      s.pins[29] = 0;
      s.pins[30] = 0;
    }
    if (picks.length > 1 && cubeAllowed) {
      s.pins[31] = matchLengths[picks[1].clamp(0, matchLengths.length - 1)];
    }
    return s;
  }

  @override
  TavlaState fromJson(Map<String, dynamic> j) {
    final pn = intList(j['pn']);
    while (pn.length < 36) {
      pn.add(0);
    }
    final s = TavlaState(intList(j['g']), intList(j['v']), pn);
    s.readBase(j);
    return s;
  }
}

// tr en de es fr ar fa he ur ru uk pl cs ro hu el it pt nl sv da nb fi ja ko zh hi bn id ms th vi fil
const _tCube = ['Katlama küpü', 'Doubling cube', 'Verdopplungswürfel', 'Cubo doblador', 'Videau', 'مكعب المضاعفة', 'تاس دوبل', 'קוביית הכפלה', 'ڈبلنگ کیوب', 'Кубик удвоения', 'Кубик подвоєння', 'Kostka dublująca', 'Zdvojovací kostka', 'Cubul de dublare', 'Duplázó kocka', 'Κύβος διπλασιασμού', 'Cubo del raddoppio', 'Cubo de dobra', 'Verdubbelingskubus', 'Dubblingstärning', 'Fordoblingsterning', 'Doblingsterning', 'Tuplausnoppa', 'ダブリングキューブ', '더블링 큐브', '加倍骰', 'डबलिंग क्यूब', 'ডাবলিং কিউব', 'Kubus penggandaan', 'Kiub penggandaan', 'ลูกเต๋าทวีคูณ', 'Xúc xắc nhân đôi', 'Doubling cube'];
const _tOff = ['Kapalı', 'Off', 'Aus', 'No', 'Non', 'إيقاف', 'خاموش', 'כבוי', 'بند', 'Выкл.', 'Вимк.', 'Wył.', 'Vyp.', 'Oprit', 'Ki', 'Off', 'No', 'Não', 'Uit', 'Av', 'Fra', 'Av', 'Pois', 'なし', '끔', '关', 'बंद', 'বন্ধ', 'Mati', 'Mati', 'ปิด', 'Tắt', 'Patay'];
const _tOn = ['Açık', 'On', 'An', 'Sí', 'Oui', 'تشغيل', 'روشن', 'פעיל', 'آن', 'Вкл.', 'Увімк.', 'Wł.', 'Zap.', 'Pornit', 'Be', 'On', 'Sì', 'Sim', 'Aan', 'På', 'Til', 'På', 'Päällä', 'あり', '켬', '开', 'चालू', 'চালু', 'Nyala', 'Hidup', 'เปิด', 'Bật', 'Bukas'];
const _tRoll = ['Zar at', 'Roll', 'Würfeln', 'Tirar', 'Lancer', 'ارمِ النرد', 'تاس بریز', 'הטל', 'پانسہ پھینکیں', 'Бросить', 'Кинути', 'Rzuć', 'Hodit', 'Aruncă', 'Dobás', 'Ρίξε', 'Lancia', 'Rolar', 'Gooien', 'Slå', 'Slå', 'Kast', 'Heitä', '振る', '굴리기', '掷骰', 'पासा फेंकें', 'পাশা চালো', 'Lempar', 'Baling', 'ทอย', 'Gieo', 'Ihagis'];
const _tDouble = ['Katla ×2', 'Double ×2', 'Doppeln ×2', 'Doblar ×2', 'Doubler ×2', 'ضاعف ×2', 'دوبل ×2', 'הכפל ×2', 'دُگنا ×2', 'Удвоить ×2', 'Подвоїти ×2', 'Dubluj ×2', 'Zdvojit ×2', 'Dublează ×2', 'Duplázás ×2', 'Διπλασίασε ×2', 'Raddoppia ×2', 'Dobrar ×2', 'Verdubbel ×2', 'Dubbla ×2', 'Fordobl ×2', 'Doble ×2', 'Tuplaa ×2', 'ダブル ×2', '더블 ×2', '加倍 ×2', 'दोगुना ×2', 'দ্বিগুণ ×2', 'Gandakan ×2', 'Gandakan ×2', 'ทวีคูณ ×2', 'Gấp đôi ×2', 'Doblehin ×2'];
const _tTake = ['Kabul et', 'Take', 'Annehmen', 'Aceptar', 'Accepter', 'اقبل', 'قبول', 'קבל', 'قبول', 'Принять', 'Прийняти', 'Przyjmij', 'Přijmout', 'Acceptă', 'Elfogad', 'Δέξου', 'Accetta', 'Aceitar', 'Aannemen', 'Ta', 'Tag imod', 'Ta imot', 'Ota vastaan', '受ける', '받기', '接受', 'स्वीकारें', 'গ্রহণ', 'Terima', 'Terima', 'รับ', 'Nhận', 'Tanggapin'];
const _tDrop = ['Pes et', 'Pass', 'Aufgeben', 'Rendirse', 'Refuser', 'انسحب', 'تسلیم', 'וותר', 'ہار مانیں', 'Сдаться', 'Здатися', 'Poddaj się', 'Vzdát', 'Renunță', 'Felad', 'Παραιτήσου', 'Rinuncia', 'Desistir', 'Opgeven', 'Ge upp', 'Opgiv', 'Gi opp', 'Luovuta', '降りる', '포기', '认输', 'हार मानें', 'হার মানো', 'Menyerah', 'Menyerah', 'ยอมแพ้', 'Bỏ cuộc', 'Sumuko'];
const _tOffered = ['katlama önerildi', 'double offered', 'Doppel angeboten', 'doble ofrecido', 'videau proposé', 'عُرضت المضاعفة', 'دوبل پیشنهاد شد', 'הוצעה הכפלה', 'ڈبل کی پیشکش', 'предложено удвоение', 'запропоновано подвоєння', 'zaproponowano dublet', 'nabídnuto zdvojení', 'dublare oferită', 'duplázás felajánlva', 'προτάθηκε διπλασιασμός', 'raddoppio offerto', 'dobra oferecida', 'verdubbeling aangeboden', 'dubbling erbjuden', 'fordobling tilbudt', 'dobling tilbudt', 'tuplausta tarjottu', 'ダブルの提案', '더블 제안', '已提议加倍', 'दोगुने का प्रस्ताव', 'দ্বিগুণের প্রস্তাব', 'penggandaan ditawarkan', 'penggandaan ditawarkan', 'เสนอทวีคูณ', 'đã đề nghị gấp đôi', 'inalok ang doble'];
const _tMatch = ['Maç', 'Match', 'Match', 'Partida', 'Match', 'مباراة', 'مسابقه', 'משחק', 'میچ', 'Матч', 'Матч', 'Mecz', 'Zápas', 'Meci', 'Meccs', 'Αγώνας', 'Partita', 'Partida', 'Wedstrijd', 'Match', 'Kamp', 'Kamp', 'Ottelu', 'マッチ', '매치', '比赛', 'मैच', 'ম্যাচ', 'Pertandingan', 'Perlawanan', 'แมตช์', 'Trận', 'Laban'];
const _tOneGame = ['Tek oyun', 'Single game', 'Ein Spiel', 'Una partida', 'Une partie', 'لعبة واحدة', 'یک بازی', 'משחק אחד', 'ایک کھیل', 'Одна партия', 'Одна партія', 'Jedna gra', 'Jedna hra', 'Un joc', 'Egy játszma', 'Ένα παιχνίδι', 'Una partita', 'Um jogo', 'Eén spel', 'Ett parti', 'Ét spil', 'Ett spill', 'Yksi peli', '1ゲーム', '단판', '单局', 'एक खेल', 'এক খেলা', 'Satu permainan', 'Satu permainan', 'เกมเดียว', 'Một ván', 'Isang laro'];
const _t3 = ['3 puan', '3 points', '3 Punkte', '3 puntos', '3 points', '3 نقاط', '۳ امتیاز', '3 נקודות', '3 پوائنٹ', '3 очка', '3 очки', '3 punkty', '3 body', '3 puncte', '3 pont', '3 πόντοι', '3 punti', '3 pontos', '3 punten', '3 poäng', '3 point', '3 poeng', '3 pistettä', '3点', '3점', '3分', '3 अंक', '৩ পয়েন্ট', '3 poin', '3 mata', '3 แต้ม', '3 điểm', '3 puntos'];
const _t5 = ['5 puan', '5 points', '5 Punkte', '5 puntos', '5 points', '5 نقاط', '۵ امتیاز', '5 נקודות', '5 پوائنٹ', '5 очков', '5 очок', '5 punktów', '5 bodů', '5 puncte', '5 pont', '5 πόντοι', '5 punti', '5 pontos', '5 punten', '5 poäng', '5 point', '5 poeng', '5 pistettä', '5点', '5점', '5分', '5 अंक', '৫ পয়েন্ট', '5 poin', '5 mata', '5 แต้ม', '5 điểm', '5 puntos'];
const _t7 = ['7 puan', '7 points', '7 Punkte', '7 puntos', '7 points', '7 نقاط', '۷ امتیاز', '7 נקודות', '7 پوائنٹ', '7 очков', '7 очок', '7 punktów', '7 bodů', '7 puncte', '7 pont', '7 πόντοι', '7 punti', '7 pontos', '7 punten', '7 poäng', '7 point', '7 poeng', '7 pistettä', '7点', '7점', '7分', '7 अंक', '৭ পয়েন্ট', '7 poin', '7 mata', '7 แต้ม', '7 điểm', '7 puntos'];
