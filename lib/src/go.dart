import 'package:studio_core/core/rng.dart';
import 'package:studio_core/core/strings.dart';

import 'board_game.dart';
import 'grid_state.dart';

/// Go: alan sayımı (Çin), komi 6,5. Siyah (0) başlar. İki pas oyunu
/// bitirir; ardından ölü taşlar otomatik belirlenip tahtadan kaldırılır (bot
/// önerisi: rakip alanında kuşatılmış, kendi alanı ve iki gözü olmayan
/// gruplar; bkz. [deadStones]) ve esirlere eklenir. Japon sayımı ([territoryScore]: boş alan +
/// esir) aynı sonuçla gösterilebilir.
///
/// Sayım aşaması: iki pastan sonra bot ölü grupları işaretler (hücre 10 +
/// renk). Oyuncular bir taşa dokunarak grubunu ölü/canlı çevirir; iki oyuncu
/// art arda Pas ile onaylayınca işaretli taşlar kaldırılır ve sayılır. Bot,
/// kendi tahminine aykırı (kendi aleyhine) bir işaretlemeye itiraz eder: oyun
/// sürer (gerçek Go'daki gibi anlaşmazlıkta oynanarak çözülür).
/// vars: [0] 0 oyun / 1 bitti / 2 sayım (ölü taş işaretleme), [1] üst üste
/// pas, [2] ko noktası + 1, [3..4] esirler, [5] kaldırılan ölü taş sayısı,
/// [6] sayımda art arda onay sayısı.
class GoRules extends BoardRules<GridState> {
  final int n;
  const GoRules([this.n = 9]);

  @override
  String get id => 'go';

  /// Komi ikiyle çarpılmış (6,5 → 13).
  static const komi2 = 13;

  @override
  int get maxPly => n * n * 3;

  @override
  double get decisive => n * n * 0.7;

  @override
  GridState initial(SeededRandom r) => GridState(n, n, List.filled(n * n, -1));

  List<int> nb(int i) {
    final c = i % n, r = i ~/ n;
    return [if (c > 0) i - 1, if (c < n - 1) i + 1, if (r > 0) i - n, if (r < n - 1) i + n];
  }

  /// Grup ve özgürlük sayısı.
  (List<int>, int) group(List<int> cells, int i) {
    final col = cells[i];
    final seen = <int>{i};
    final libs = <int>{};
    final stack = [i];
    while (stack.isNotEmpty) {
      final x = stack.removeLast();
      for (final y in nb(x)) {
        final v = cells[y];
        if (v < 0) {
          libs.add(y);
        } else if (v == col && seen.add(y)) {
          stack.add(y);
        }
      }
    }
    return (seen.toList(), libs.length);
  }

  bool legalAt(GridState s, int i) {
    if (s.cells[i] >= 0 || s.vars[2] - 1 == i) return false;
    final p = s.turn;
    for (final y in nb(i)) {
      final v = s.cells[y];
      if (v < 0) return true;
      final (_, libs) = group(s.cells, y);
      if (v == p && libs > 1) return true;
      if (v == 1 - p && libs == 1) return true;
    }
    return false;
  }

  /// Kendi gözünü doldurmak (her komşu kendi taşı, çaprazların çoğu da).
  bool ownEye(GridState s, int i, int p) {
    if (s.cells[i] >= 0) return false;
    for (final y in nb(i)) {
      if (s.cells[y] != p) return false;
    }
    final c = i % n, r = i ~/ n;
    var bad = 0, edge = 0;
    for (final (dc, dr) in const [(1, 1), (1, -1), (-1, 1), (-1, -1)]) {
      final x = c + dc, y = r + dr;
      if (x < 0 || y < 0 || x >= n || y >= n) {
        edge++;
        continue;
      }
      if (s.cells[y * n + x] == 1 - p) bad++;
    }
    return edge > 0 ? bad == 0 : bad <= 1;
  }

  @override
  List<int> moves(GridState s) {
    if (isOver(s)) return const [];
    if (marking(s)) return [for (var i = 0; i < n * n; i++) if (s.cells[i] >= 0) mv(-1, i), kPass, resumeMove];
    return [for (var i = 0; i < n * n; i++) if (legalAt(s, i)) mv(-1, i), kPass];
  }

  @override
  List<int> searchMoves(GridState s) {
    if (marking(s)) return const [kPass];
    final p = s.turn;
    final near = <int>{};
    var stones = 0;
    for (var i = 0; i < n * n; i++) {
      if (s.cells[i] < 0) continue;
      stones++;
      final c = i % n, r = i ~/ n;
      for (var dr = -2; dr <= 2; dr++) {
        for (var dc = -2; dc <= 2; dc++) {
          if (dr.abs() + dc.abs() > 2) continue;
          final x = c + dc, y = r + dr;
          if (x >= 0 && y >= 0 && x < n && y < n) near.add(y * n + x);
        }
      }
    }
    if (stones < 2) {
      final h = n ~/ 2, q = n >= 13 ? 3 : 2;
      near.addAll([h * n + h, q * n + q, q * n + n - 1 - q, (n - 1 - q) * n + q, (n - 1 - q) * n + n - 1 - q]);
    }
    final ms = [
      for (final i in near)
        if (legalAt(s, i) && !ownEye(s, i, p)) mv(-1, i)
    ]..sort((a, b) => moveOrder(s, b).compareTo(moveOrder(s, a)));
    final top = ms.length > 12 ? ms.sublist(0, 12) : ms;
    return [...top, kPass];
  }

  @override
  int moveOrder(GridState s, int m) {
    if (m == kPass) return -100;
    final i = mvTo(m);
    final p = s.turn;
    var v = 0;
    for (final y in nb(i)) {
      final x = s.cells[y];
      if (x < 0) continue;
      final (_, libs) = group(s.cells, y);
      if (x == 1 - p && libs == 1) v += 60; // alır
      if (x == p && libs == 1) v += 40; // kurtarır
      if (x == 1 - p && libs == 2) v += 10;
    }
    final c = i % n, r = i ~/ n;
    final line = [c, r, n - 1 - c, n - 1 - r].reduce((a, b) => a < b ? a : b);
    if (line == 0) v -= 8;
    if (line == 2 || line == 3) v += 4;
    return v;
  }

  @override
  void apply(GridState s, int m) {
    final p = s.turn;
    s.ply++;
    if (marking(s)) {
      _applyMarking(s, m);
      return;
    }
    if (m == kPass) {
      s.vars[1]++;
      s.vars[2] = 0;
      s.last = -1;
      s.turn = 1 - p;
      if (s.vars[1] >= 2) {
        // Sayım: bot ölü grupları işaretler.
        for (final i in deadStones(s)) {
          s.cells[i] += 10;
        }
        s.vars[0] = 2;
        s.vars[6] = 0;
      }
      return;
    }
    final i = mvTo(m);
    s.cells[i] = p;
    s.vars[1] = 0;
    var captured = <int>[];
    for (final y in nb(i)) {
      if (s.cells[y] != 1 - p) continue;
      final (stones, libs) = group(s.cells, y);
      if (libs == 0) {
        for (final x in stones) {
          s.cells[x] = -1;
        }
        captured = [...captured, ...stones];
      }
    }
    s.vars[3 + p] += captured.length;
    final (own, libs) = group(s.cells, i);
    s.vars[2] = captured.length == 1 && own.length == 1 && libs == 1 ? captured.first + 1 : 0;
    s.last = i;
    s.turn = 1 - p;
  }

  @override
  bool isOver(GridState s) => s.vars[0] == 1;

  /// Sayım (ölü taş işaretleme) aşamasında mı.
  bool marking(GridState s) => s.vars[0] == 2;

  /// Sayımda oyuna dönüş hamlesi (itiraz).
  int get resumeMove => mv(-1, n * n);

  bool markedDead(GridState s, int i) => s.cells[i] >= 10;

  void _applyMarking(GridState s, int m) {
    final p = s.turn;
    if (m == kPass) {
      s.vars[6]++;
      if (s.vars[6] >= 2) {
        var dead = 0;
        for (var i = 0; i < n * n; i++) {
          if (s.cells[i] >= 10) {
            s.vars[3 + (1 - (s.cells[i] - 10))]++;
            s.cells[i] = -1;
            dead++;
          }
        }
        s.vars[5] = dead;
        s.vars[0] = 1;
        return;
      }
      s.turn = 1 - p;
      return;
    }
    final i = mvTo(m);
    if (i >= n * n) {
      // İtiraz: işaretler kalkar, oyun sürer; sıra rakipte.
      for (var k = 0; k < n * n; k++) {
        if (s.cells[k] >= 10) s.cells[k] -= 10;
      }
      s.vars[0] = 0;
      s.vars[1] = 0;
      s.vars[6] = 0;
      s.turn = 1 - p;
      return;
    }
    // Grubu (aynı renkten bitişik taşlar) ölü/canlı çevir.
    final col = s.cells[i] % 10;
    final toDead = s.cells[i] < 10;
    final seen = <int>{i};
    final stack = [i];
    while (stack.isNotEmpty) {
      final x = stack.removeLast();
      s.cells[x] = toDead ? col + 10 : col;
      for (final y in nb(x)) {
        if (s.cells[y] >= 0 && s.cells[y] % 10 == col && seen.add(y)) stack.add(y);
      }
    }
    s.vars[6] = 0;
    s.last = -1;
  }

  /// İşaretler kaldırılmış (ölüler boş) taş dizisi.
  List<int> _alive(GridState s) => [for (final v in s.cells) v >= 10 ? -1 : v];

  @override
  int? policy(GridState s, double noise, SeededRandom r) {
    if (!marking(s)) return null;
    final me = s.turn;
    final plain = GridState(n, n, [for (final v in s.cells) v >= 10 ? v - 10 : v]);
    final est = deadStones(plain).toSet();
    for (var i = 0; i < n * n; i++) {
      final v = s.cells[i];
      if (v < 0) continue;
      final col = v % 10;
      final marked = v >= 10;
      // Kendi canlı taşım ölü sayılmış ya da rakibin ölü taşı canlı sayılmış.
      if (col == me && marked && !est.contains(i)) return resumeMove;
      if (col != me && !marked && est.contains(i)) return resumeMove;
    }
    return kPass;
  }

  /// Ölü taşlar (bot önerisi, durağan çözümleme): kendi rengine ait bir alana
  /// (en az 2 noktalık ya da iki göz) değmeyen ve boşluklar + kendi taşları
  /// üzerinden yayıldığında yalnız rakip taşlarına çarpan (kuşatılmış) gruplar
  /// aday olur; bölgesini en az dolduran aday kaldırılır, alanlar yeniden
  /// hesaplanır ve tekrarlanır. Böylece rakip alanındaki dağınık taşlar ölü,
  /// onları çevreleyen duvarlar canlı sayılır.
  List<int> deadStones(GridState s) {
    final cells = List.of(s.cells);
    final dead = <int>[];
    for (var round = 0; round < 40; round++) {
      // Boş bölgeler ve sınır renkleri.
      final region = List.filled(n * n, -1);
      final regSize = <int>[], regBorder = <Set<int>>[];
      for (var i = 0; i < n * n; i++) {
        if (cells[i] >= 0 || region[i] >= 0) continue;
        final id = regSize.length;
        var size = 0;
        final border = <int>{};
        final stack = [i];
        region[i] = id;
        while (stack.isNotEmpty) {
          final x = stack.removeLast();
          size++;
          for (final y in nb(x)) {
            if (cells[y] >= 0) {
              border.add(cells[y]);
            } else if (region[y] < 0) {
              region[y] = id;
              stack.add(y);
            }
          }
        }
        regSize.add(size);
        regBorder.add(border);
      }
      var bestRatio = 2.0;
      List<int>? bestStones;
      final seen = <int>{};
      for (var i = 0; i < n * n; i++) {
        if (cells[i] < 0 || seen.contains(i)) continue;
        final col = cells[i];
        final (stones, _) = group(cells, i);
        seen.addAll(stones);
        var eyes = 0, home = false;
        final regs = <int>{};
        for (final x in stones) {
          for (final y in nb(x)) {
            if (cells[y] < 0) regs.add(region[y]);
          }
        }
        for (final r in regs) {
          if (regBorder[r].length == 1) {
            if (regSize[r] >= 2) home = true;
            if (regSize[r] == 1) eyes++;
          }
        }
        if (home || eyes >= 2) continue;
        // Kuşatma: boşluklar ve kendi taşları üzerinden yayıl.
        final reach = <int>{...stones};
        final stack = [...stones];
        var mine = 0, total = 0;
        while (stack.isNotEmpty) {
          final x = stack.removeLast();
          total++;
          if (cells[x] == col) mine++;
          for (final y in nb(x)) {
            if (cells[y] == 1 - col) continue;
            if (reach.add(y)) stack.add(y);
          }
        }
        // Bölgede rakip taşı yoksa (tahtanın tek sahibi) kuşatılmış değildir.
        var opp = false;
        for (final x in reach) {
          for (final y in nb(x)) {
            if (cells[y] == 1 - col) opp = true;
          }
        }
        if (!opp) continue;
        final ratio = mine / total;
        if (ratio < bestRatio) {
          bestRatio = ratio;
          bestStones = [for (final x in reach) if (cells[x] == col) x];
        }
      }
      if (bestStones == null || bestRatio > 0.34) break;
      for (final x in bestStones) {
        cells[x] = -1;
      }
      dead.addAll(bestStones);
    }
    return dead;
  }

  /// Her noktanın sahibi (taş ya da yalnız bir rengin çevrelediği boşluk; -1 yok).
  List<int> _owners(GridState s) {
    final o = List.filled(n * n, -1);
    final seen = List.filled(n * n, false);
    for (var i = 0; i < n * n; i++) {
      if (s.cells[i] >= 0) {
        o[i] = s.cells[i];
        continue;
      }
      if (seen[i]) continue;
      final region = <int>[];
      final borders = <int>{};
      final stack = [i];
      seen[i] = true;
      while (stack.isNotEmpty) {
        final x = stack.removeLast();
        region.add(x);
        for (final y in nb(x)) {
          final w = s.cells[y];
          if (w >= 0) {
            borders.add(w);
          } else if (!seen[y]) {
            seen[y] = true;
            stack.add(y);
          }
        }
      }
      if (borders.length == 1) {
        for (final x in region) {
          o[x] = borders.first;
        }
      }
    }
    return o;
  }

  /// Japon sayımı: boş alan + esirler (komi beyaza).
  (int, int) territoryScore(GridState s) {
    final o = _owners(s);
    var b = 0, w = 0;
    for (var i = 0; i < n * n; i++) {
      if (s.cells[i] >= 0) continue;
      if (o[i] == 0) b++;
      if (o[i] == 1) w++;
    }
    return (b + s.vars[4 - 1], w + s.vars[4]);
  }

  /// Alan sayımı: taşlar + yalnız bir rengin çevrelediği boş alanlar.
  (int, int) area(GridState s) {
    final cells = _alive(s); // sayımda ölü işaretliler boş sayılır
    final a = [0, 0];
    final seen = List.filled(n * n, false);
    for (var i = 0; i < n * n; i++) {
      final v = cells[i];
      if (v >= 0) {
        a[v]++;
        continue;
      }
      if (seen[i]) continue;
      final region = <int>[];
      final borders = <int>{};
      final stack = [i];
      seen[i] = true;
      while (stack.isNotEmpty) {
        final x = stack.removeLast();
        region.add(x);
        for (final y in nb(x)) {
          final w = cells[y];
          if (w >= 0) {
            borders.add(w);
          } else if (!seen[y]) {
            seen[y] = true;
            stack.add(y);
          }
        }
      }
      if (borders.length == 1) a[borders.first] += region.length;
    }
    return (a[0], a[1]);
  }

  @override
  int winner(GridState s) {
    final (b, w) = area(s);
    return b * 2 > w * 2 + komi2 ? 0 : 1;
  }

  @override
  double evaluate(GridState s, int player) {
    if (marking(s)) {
      final (b, w) = area(s);
      final d = (b - w) - komi2 / 2;
      return (player == 0 ? d : -d) * 2;
    }
    // Etki: her boş nokta 2 adım içindeki taşlara göre paylaşılır.
    var score = 0.0;
    for (var i = 0; i < n * n; i++) {
      final v = s.cells[i];
      if (v >= 0) {
        score += v == player ? 1 : -1;
        final (_, libs) = group(s.cells, i);
        if (libs == 1) score += v == player ? -0.8 : 0.8;
        continue;
      }
      var inf = 0.0;
      final c = i % n, r = i ~/ n;
      for (var dr = -2; dr <= 2; dr++) {
        for (var dc = -2; dc <= 2; dc++) {
          final d = dr.abs() + dc.abs();
          if (d == 0 || d > 2) continue;
          final x = c + dc, y = r + dr;
          if (x < 0 || y < 0 || x >= n || y >= n) continue;
          final w = s.cells[y * n + x];
          if (w < 0) continue;
          inf += (w == player ? 1 : -1) * (d == 1 ? 1.0 : 0.5);
        }
      }
      score += inf.clamp(-1, 1);
    }
    final komi = komi2 / 2;
    return (score + (player == 1 ? komi : -komi)) * 2;
  }

  @override
  String status(GridState s, String lang) {
    final (b, w) = area(s);
    final score = '● $b  ·  ○ $w + 6.5';
    return marking(s) ? '${Strings.pick(_markHelp, lang)}\n$score' : score;
  }

  static const _markHelp = [
    'Sayım: ölü taşlar soluk. Dokunarak grubu ölü/canlı çevir, Pas ile onayla.',
    'Scoring: dead stones are faded. Tap a group to toggle dead/alive, Pass to confirm.',
    'Zählung: tote Steine sind blass. Gruppe antippen = tot/lebendig, Passen = bestätigen.',
    'Recuento: piedras muertas atenuadas. Toca un grupo para cambiar muerto/vivo; Pasar confirma.',
    'Décompte : pierres mortes estompées. Touchez un groupe pour basculer mort/vivant, Passer pour valider.',
    'العدّ: الأحجار الميتة باهتة. المس مجموعة لتبديل ميتة/حية، و«تمرير» للتأكيد.',
    'شمارش: سنگ‌های مرده کم‌رنگ‌اند. برای تغییر مرده/زنده روی گروه بزن، با پاس تأیید کن.',
    'ספירה: אבנים מתות דהויות. געו בקבוצה להחלפת מתה/חיה, פס לאישור.',
    'گنتی: مردہ پتھر ہلکے ہیں۔ گروپ کو چھو کر مردہ/زندہ بدلیں، پاس سے تصدیق کریں۔',
    'Подсчёт: мёртвые камни бледные. Коснитесь группы — мёртвая/живая, «Пас» — подтвердить.',
    'Підрахунок: мертві камені бліді. Торкніться групи — мертва/жива, «Пас» — підтвердити.',
    'Liczenie: martwe kamienie są blade. Dotknij grupy, by zmienić martwa/żywa; Pas zatwierdza.',
    'Počítání: mrtvé kameny jsou bledé. Klepnutím na skupinu přepnete mrtvá/živá, Pas potvrdí.',
    'Numărare: pietrele moarte sunt estompate. Atinge un grup pentru mort/viu, Pas pentru confirmare.',
    'Számolás: a halott kövek halványak. Csoportra koppintva halott/élő, Passz = megerősítés.',
    'Μέτρηση: οι νεκρές πέτρες είναι αχνές. Άγγιξε ομάδα για νεκρή/ζωντανή, Πάσο για επιβεβαίωση.',
    'Conteggio: pietre morte sbiadite. Tocca un gruppo per morto/vivo, Passa per confermare.',
    'Contagem: pedras mortas esmaecidas. Toque num grupo para morto/vivo; Passar confirma.',
    'Telling: dode stenen zijn vaag. Tik op een groep voor dood/levend, Passen om te bevestigen.',
    'Räkning: döda stenar är bleka. Tryck på en grupp för död/levande, Passa för att bekräfta.',
    'Optælling: døde sten er blege. Tryk på en gruppe for død/levende, Pas for at bekræfte.',
    'Telling: døde steiner er bleke. Trykk på en gruppe for død/levende, Pass for å bekrefte.',
    'Laskenta: kuolleet kivet ovat haaleita. Napauta ryhmää: kuollut/elävä, Passaa vahvistaaksesi.',
    '整地：死に石は薄く表示。グループをタップで死/生を切替、パスで確定。',
    '계가: 죽은 돌은 흐리게 표시. 그룹을 눌러 죽음/삶 전환, 패스로 확인.',
    '数子：死子显示为淡色。点击棋组切换死/活，停一手确认。',
    'गिनती: मरे पत्थर फीके हैं। समूह छूकर मरा/ज़िंदा बदलें, पास से पुष्टि करें।',
    'গণনা: মৃত পাথর ফিকে। গ্রুপ ছুঁয়ে মৃত/জীবিত বদলান, পাস দিয়ে নিশ্চিত করুন।',
    'Penghitungan: batu mati pudar. Ketuk grup untuk mati/hidup, Pas untuk konfirmasi.',
    'Pengiraan: batu mati pudar. Ketik kumpulan untuk mati/hidup, Lepas untuk sahkan.',
    'นับแต้ม: หมากตายเป็นสีจาง แตะกลุ่มเพื่อสลับตาย/รอด กดผ่านเพื่อยืนยัน',
    'Đếm điểm: quân chết mờ đi. Chạm nhóm để đổi chết/sống, Bỏ lượt để xác nhận.',
    'Bilangan: kupas ang patay na bato. Pindutin ang grupo para patay/buhay, Pass para kumpirmahin.',
  ];

  @override
  GridState fromJson(Map<String, dynamic> j) => GridState.read(j);
}
