import 'package:studio_core/core/rng.dart';

import 'board_game.dart';
import 'grid_state.dart';

/// İpek Yolu Tüccarları: 2–4 kervan, batıda İstanbul'dan doğuda Çang'an'a
/// sekiz şehir. Her şehirde altı malın kendi fiyatı vardır; alınan mal o
/// şehirde pahalanır, satılan ucuzlar, tur sonunda fiyatlar yavaşça olağana
/// döner. Sırası gelen tüccar önce yolun olayını görür (şenlik, bolluk,
/// kum fırtınası), sonra istediği kadar alıp satar, deve alabilir ve komşu
/// şehre yola çıkar ya da beklemeyi seçer. Son turun sonunda (ya da biri
/// hedef altına ulaşınca) en varlıklı tüccar kazanır; yükteki mal en ucuz
/// şehirdeki fiyatından sayılır.
///
/// Hücreler: 8 şehir × 6 mal fiyat sapması (+[kOff]; 0..2*kOff).
/// vars: [0] sonuç (0 sürüyor, kazanan + 1), [1] aşama (0 olay, 1 pazar),
/// [2] tur (1'den), [3] oyuncu sayısı, [4] son olay + 1, [5] olay şehri,
/// [6] olay malı, [7] bu turdaki işlem sayısı, [8] son tur, [9] hedef altın,
/// [10 + p*10 ...] oyuncu: şehir, altın, deve, yük[6], kayıp malı + 1.
class SilkRoadRules extends BoardRules<GridState> {
  final int n;
  const SilkRoadRules([this.n = 2]);

  static const cities = 8, goods = 6;
  static const kOff = 8;

  /// Hücre kimlikleri (dokunma): şehirler 0..7, al 100+g, sat 110+g, deve 120.
  static const buyCell = 100, sellCell = 110, camelCell = 120;
  static const camelPrice = 14, maxCamels = 8, startGold = 30, startCamels = 3;

  /// Bir turda en çok işlem (sonsuz al-sat döngüsüne karşı).
  static const maxActions = 24;

  /// Taban fiyatlar [şehir][mal]: İpek, Baharat, Çay, Porselen, Halı, Cam.
  static const base = <List<int>>[
    [15, 11, 13, 16, 9, 3], // İstanbul
    [14, 5, 12, 15, 8, 5], // Halep
    [13, 4, 11, 14, 7, 7], // Bağdat
    [11, 7, 10, 12, 4, 8], // Tebriz
    [9, 9, 8, 10, 5, 10], // Semerkant
    [7, 11, 6, 8, 8, 12], // Kaşgar
    [6, 13, 3, 7, 10, 14], // Dunhuang
    [4, 14, 4, 5, 12, 15], // Çang'an
  ];

  /// Yollar (her biri bir günlük yürüyüş).
  static const roads = <(int, int)>[
    (0, 1), (0, 3), (1, 2), (2, 3), (2, 4), (3, 4), (4, 5), (4, 6), (5, 6), (6, 7), (5, 7),
  ];

  static final List<List<int>> _adj = () {
    final a = [for (var i = 0; i < cities; i++) <int>[]];
    for (final (x, y) in roads) {
      a[x].add(y);
      a[y].add(x);
    }
    return a;
  }();

  /// Şehirler arası en kısa yol uzunluğu.
  static final List<List<int>> dist = () {
    final d = [for (var i = 0; i < cities; i++) List.filled(cities, 99)];
    for (var s = 0; s < cities; s++) {
      d[s][s] = 0;
      final q = [s];
      for (var k = 0; k < q.length; k++) {
        for (final b in _adj[q[k]]) {
          if (d[s][b] == 99) {
            d[s][b] = d[s][q[k]] + 1;
            q.add(b);
          }
        }
      }
    }
    return d;
  }();

  static List<int> neighbours(int c) => _adj[c];

  /// Malın en ucuz taban fiyatı (yükün değeri).
  static int floorPrice(int g) {
    var m = 99;
    for (var c = 0; c < cities; c++) {
      if (base[c][g] < m) m = base[c][g];
    }
    return m;
  }

  @override
  String get id => 'ipek-$n';
  @override
  int get players => n;
  @override
  bool get stochastic => true;
  @override
  int get maxPly => 2400;

  int lastRound(int players) => players <= 2 ? 16 : (players == 3 ? 14 : 12);

  static int _pb(int p) => 10 + p * 10;
  int city(GridState s, int p) => s.vars[_pb(p)];
  int gold(GridState s, int p) => s.vars[_pb(p) + 1];
  int camels(GridState s, int p) => s.vars[_pb(p) + 2];
  int cargo(GridState s, int p, int g) => s.vars[_pb(p) + 3 + g];
  int load(GridState s, int p) {
    var t = 0;
    for (var g = 0; g < goods; g++) {
      t += cargo(s, p, g);
    }
    return t;
  }

  int offset(GridState s, int c, int g) => s.cells[c * goods + g] - kOff;

  /// Bu şehirde bir birim alma fiyatı.
  int buyPrice(GridState s, int c, int g) => _clampP(base[c][g] + offset(s, c, g));

  /// Bu şehirde bir birim satma fiyatı (tüccar payı 1).
  int sellPrice(GridState s, int c, int g) => _clampP(base[c][g] + offset(s, c, g) - 1);

  static int _clampP(int v) => v < 1 ? 1 : v;

  /// [k] birim almanın toplam bedeli (her birimde fiyat bir artar).
  int buyCost(GridState s, int c, int g, int k) {
    var t = 0;
    for (var i = 0; i < k; i++) {
      t += _clampP(base[c][g] + _bounded(offset(s, c, g) + i));
    }
    return t;
  }

  /// [k] birim satmanın toplam geliri (her birimde fiyat bir düşer).
  int sellGain(GridState s, int c, int g, int k) {
    var t = 0;
    for (var i = 0; i < k; i++) {
      t += _clampP(base[c][g] + _bounded(offset(s, c, g) - i) - 1);
    }
    return t;
  }

  static int _bounded(int o) => o.clamp(-kOff, kOff);

  int worth(GridState s, int p) {
    var w = gold(s, p);
    for (var g = 0; g < goods; g++) {
      w += cargo(s, p, g) * floorPrice(g);
    }
    // Develer satın alındıkları fiyatın yarısıyla sayılır.
    w += (camels(s, p) - startCamels) * (camelPrice ~/ 2);
    return w;
  }

  @override
  GridState initial(SeededRandom r) {
    final s = GridState(cities * goods, 1, List.filled(cities * goods, kOff), List.filled(10 + 4 * 10, 0));
    s.vars[2] = 1;
    s.vars[3] = n;
    s.vars[8] = lastRound(n);
    s.vars[9] = 220;
    // Başlangıç: Tebriz ve Kaşgar dönüşümlü (benzetimde en dengeli dağılım);
    // sonra oynayan iki altın fazla alır.
    const starts = [3, 5, 3, 5];
    for (var p = 0; p < n; p++) {
      final b = _pb(p);
      s.vars[b] = starts[p];
      s.vars[b + 1] = startGold + p * 2;
      s.vars[b + 2] = startCamels;
    }
    // Pazarlar biraz farklı başlar (her maç başka).
    for (var c = 0; c < cities; c++) {
      for (var g = 0; g < goods; g++) {
        s.cells[c * goods + g] = kOff + r.nextInt(3) - 1;
      }
    }
    return s;
  }

  @override
  bool needsChance(GridState s) => !isOver(s) && s.vars[1] == 0;

  /// Yolun olayı: 1 şenlik (bir şehirde bir mal çok aranır), 2 bolluk (bir
  /// şehirde bir mal bollaşır), 3 kum fırtınası (sıradaki kervan bir yük
  /// kaybeder), 4–6 sakin yol.
  @override
  void applyChance(GridState s, SeededRandom r) {
    final p = s.turn;
    final roll = r.nextInt(6);
    s.vars[4] = 0;
    if (roll == 0 || roll == 1) {
      final c = r.nextInt(cities), g = r.nextInt(goods);
      final i = c * goods + g;
      s.cells[i] = (s.cells[i] + (roll == 0 ? 4 : -4)).clamp(0, 2 * kOff);
      s.vars[4] = roll + 1;
      s.vars[5] = c;
      s.vars[6] = g;
    } else if (roll == 2) {
      s.vars[4] = 3;
      s.vars[5] = city(s, p);
      s.vars[_pb(p) + 9] = 0;
      if (load(s, p) > 0) {
        var k = r.nextInt(load(s, p));
        for (var g = 0; g < goods; g++) {
          if (k < cargo(s, p, g)) {
            s.vars[_pb(p) + 3 + g]--;
            s.vars[6] = g;
            s.vars[_pb(p) + 9] = g + 1;
            break;
          }
          k -= cargo(s, p, g);
        }
      }
    }
    s.vars[1] = 1;
    s.vars[7] = 0;
  }

  @override
  List<int> moves(GridState s) {
    if (isOver(s) || s.vars[1] != 1) return const [];
    final p = s.turn;
    final c = city(s, p);
    final out = <int>[];
    final trade = s.vars[7] < maxActions;
    if (trade) {
      final free = camels(s, p) - load(s, p);
      for (var g = 0; g < goods; g++) {
        // Önce tek birim (dokunma), sonra toplu.
        for (var k = 1; k <= free; k++) {
          if (buyCost(s, c, g, k) > gold(s, p)) break;
          out.add(mv(-1, buyCell + g, k));
        }
      }
      for (var g = 0; g < goods; g++) {
        for (var k = 1; k <= cargo(s, p, g); k++) {
          out.add(mv(-1, sellCell + g, k));
        }
      }
      if (camels(s, p) < maxCamels && gold(s, p) >= camelPrice) out.add(mv(-1, camelCell, 1));
    }
    for (final b in _adj[c]) {
      out.add(mv(-1, b));
    }
    out.add(kPass);
    return out;
  }

  @override
  void apply(GridState s, int m) {
    final p = s.turn;
    final b = _pb(p);
    final c = city(s, p);
    if (m == kPass) {
      _endTurn(s);
    } else {
      final to = mvTo(m), k = mvExtra(m) < 1 ? 1 : mvExtra(m);
      if (to < cities) {
        s.vars[b] = to;
        s.last = to;
        _endTurn(s);
      } else if (to >= buyCell && to < buyCell + goods) {
        final g = to - buyCell;
        s.vars[b + 1] -= buyCost(s, c, g, k);
        s.vars[b + 3 + g] += k;
        s.cells[c * goods + g] = (s.cells[c * goods + g] + k).clamp(0, 2 * kOff);
        s.vars[7]++;
        s.last = to;
      } else if (to >= sellCell && to < sellCell + goods) {
        final g = to - sellCell;
        s.vars[b + 1] += sellGain(s, c, g, k);
        s.vars[b + 3 + g] -= k;
        s.cells[c * goods + g] = (s.cells[c * goods + g] - k).clamp(0, 2 * kOff);
        s.vars[7]++;
        s.last = to;
        if (gold(s, p) >= s.vars[9]) s.vars[0] = p + 1;
      } else if (to == camelCell) {
        s.vars[b + 1] -= camelPrice;
        s.vars[b + 2]++;
        s.vars[7]++;
        s.last = to;
      }
    }
    s.ply++;
  }

  void _endTurn(GridState s) {
    s.vars[1] = 0;
    s.vars[7] = 0;
    final next = (s.turn + 1) % n;
    if (next == 0) {
      // Tur sonu: fiyatlar olağana doğru birer adım döner.
      for (var i = 0; i < s.cells.length; i++) {
        if (s.cells[i] > kOff) s.cells[i]--;
        if (s.cells[i] < kOff) s.cells[i]++;
      }
      s.vars[2]++;
      if (s.vars[2] > s.vars[8]) _finish(s);
    }
    s.turn = next;
  }

  void _finish(GridState s) {
    var best = 0;
    for (var p = 1; p < n; p++) {
      if (worth(s, p) > worth(s, best)) best = p;
    }
    s.vars[0] = best + 1;
    s.vars[1] = 1;
  }

  @override
  bool isOver(GridState s) => s.vars[0] != 0;

  @override
  int winner(GridState s) {
    if (s.vars[0] != 0) return s.vars[0] - 1;
    if (s.ply < maxPly) return -1;
    var best = 0;
    for (var p = 1; p < n; p++) {
      if (worth(s, p) > worth(s, best)) best = p;
    }
    return best;
  }

  @override
  double evaluate(GridState s, int player) {
    var other = 0;
    for (var p = 0; p < n; p++) {
      if (p != player && worth(s, p) > other) other = worth(s, p);
    }
    return (worth(s, player) - other) / 6.0;
  }

  /// Kalan turlarda ulaşılabilecek en iyi satış (yol başına bir altın payı).
  double _bestSale(GridState s, int from, int g, int reach) {
    var best = -1.0;
    for (var c = 0; c < cities; c++) {
      final d = dist[from][c];
      if (d == 0 || d > reach) continue;
      final v = sellPrice(s, c, g) - d * 1.0;
      if (v > best) best = v;
    }
    return best;
  }

  int _turnsLeft(GridState s) => s.vars[8] - s.vars[2];

  /// Elle yazılmış tüccar: elindekini değerince satar, en kârlı malı alır,
  /// yükü en iyi satılacağı şehre götürür. [noise] büyüdükçe kısa görüşlü ve
  /// ara sıra yanlış yola sapar.
  @override
  int? policy(GridState s, double noise, SeededRandom r) {
    final ms = moves(s);
    if (ms.length == 1) return ms.first;
    final p = s.turn;
    final c = city(s, p);
    final left = _turnsLeft(s);
    final reach = (noise >= 0.6 ? 2 : (noise >= 0.3 ? 3 : 5)).clamp(1, left + 1);
    final trading = s.vars[7] < maxActions;
    if (trading) {
      // 1) Satış: burada başka yerden iyi ya da oyun bitiyorsa sat.
      for (var g = 0; g < goods; g++) {
        final k = cargo(s, p, g);
        if (k == 0) continue;
        final here = sellPrice(s, c, g).toDouble();
        final there = left <= 0 ? -1.0 : _bestSale(s, c, g, reach.clamp(1, left));
        if (here >= there - 0.5 || left <= 0) {
          // Fiyat birim birim düşer: başka yerden iyi olduğu sürece sat.
          var q = 0;
          while (q < k && (left <= 0 || _clampP(base[c][g] + _bounded(offset(s, c, g) - q) - 1) >= there - 0.5)) {
            q++;
          }
          if (q > 0 && !r.chance(noise * 0.25)) return mv(-1, sellCell + g, q);
        }
      }
      // 2) Deve: oyunun ilk yarısında, yedek altın kalıyorsa.
      final reserve = 20 + (noise * 10).round();
      if (camels(s, p) < maxCamels && left >= s.vars[8] ~/ 2 && gold(s, p) - camelPrice >= reserve && !r.chance(noise * 0.5)) {
        if (ms.contains(mv(-1, camelCell, 1))) return mv(-1, camelCell, 1);
      }
      // 3) Alış: en yüksek kâr payı olan maldan, pay sürdükçe.
      final free = camels(s, p) - load(s, p);
      if (free > 0 && left > 0) {
        var bestG = -1;
        var bestM = 1.5 + noise * 2;
        for (var g = 0; g < goods; g++) {
          final m = _bestSale(s, c, g, reach) - buyPrice(s, c, g);
          if (m > bestM) {
            bestM = m;
            bestG = g;
          }
        }
        if (bestG >= 0) {
          final target = _bestSale(s, c, bestG, reach);
          var q = 0;
          while (q < free &&
              buyCost(s, c, bestG, q + 1) <= gold(s, p) &&
              target - (q + 1 - 1) * 0.5 - _clampP(base[c][bestG] + _bounded(offset(s, c, bestG) + q)) > 1.0) {
            q++;
          }
          if (q > 0 && !r.chance(noise * 0.2)) return mv(-1, buyCell + bestG, q);
        }
      }
    }
    // 4) Yol: yükün en değerli olduğu şehre (boşsa en kârlı alış yerine).
    if (left <= 0) return kPass;
    final adj = _adj[c];
    if (r.chance(noise * 0.3)) return mv(-1, adj[r.nextInt(adj.length)]);
    var bestC = c;
    var bestV = _cityValue(s, p, c, 0, reach);
    for (var t = 0; t < cities; t++) {
      final d = dist[c][t];
      if (d == 0 || d > reach || d > left) continue;
      final v = _cityValue(s, p, t, d, reach);
      if (v > bestV) {
        bestV = v;
        bestC = t;
      }
    }
    if (bestC == c) {
      // Hiçbir yer daha iyi değil: komşulardan en iyisine yürü (beklemek pazar
      // fiyatını düzeltir; boş kervanla beklemek yerine yola çık).
      if (load(s, p) > 0 && left > 0) return kPass;
      var bn = adj.first;
      var bv = -1e9;
      for (final a in adj) {
        final v = _cityValue(s, p, a, 1, reach);
        if (v > bv) {
          bv = v;
          bn = a;
        }
      }
      return mv(-1, bn);
    }
    // En kısa yolun ilk adımı.
    for (final a in adj) {
      if (dist[a][bestC] == dist[c][bestC] - 1) return mv(-1, a);
    }
    return kPass;
  }

  /// Bir şehre [d] günde varmanın değeri: yükün oradaki satışı + oradan
  /// alınabilecek malın kâr payı; yol günü başına kesinti.
  double _cityValue(GridState s, int p, int t, int d, int reach) {
    var v = 0.0;
    for (var g = 0; g < goods; g++) {
      final k = cargo(s, p, g);
      if (k > 0) v += sellGain(s, t, g, k) - k * floorPrice(g) * 0.6;
    }
    final free = camels(s, p);
    var opp = 0.0;
    for (var g = 0; g < goods; g++) {
      final m = _bestSale(s, t, g, reach) - buyPrice(s, t, g);
      if (m > opp) opp = m;
    }
    v += opp * free * 0.45;
    return v - d * 2.5;
  }

  @override
  String status(GridState s, String lang) {
    final round = s.vars[2] > s.vars[8] ? s.vars[8] : s.vars[2];
    return '⌛ $round/${s.vars[8]}   ·   ${[for (var p = 0; p < n; p++) '${gold(s, p)}'].join('  ·  ')}';
  }

  @override
  GridState fromJson(Map<String, dynamic> j) => GridState.read(j);
}
