// İpek Yolu Tüccarları: kurallar, botların denge benzetimi ve gerçek tahta
// görünümüyle (BoardView) telefon/tablet, Türkçe/Arapça/Japonca oyunlar.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masa_motoru/masa_motoru.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';
import 'package:studio_core/core/strings.dart';

GridState _market(SilkRoadRules r, [int seed = 1]) {
  final s = r.initial(SeededRandom(seed));
  r.applyChance(s, _Calm());
  return s;
}

/// Olaysız yol (zar 4).
class _Calm extends SeededRandom {
  _Calm() : super(1);
  @override
  int nextInt(int max) => max == 6 ? 4 : 0;
}

/// Bot maçı: [noise] koltuk başına; kazanan ve hamle sayısı.
(int, int) _botGame(SilkRoadRules rules, List<double> noise, int seed) {
  final r = SeededRandom(seed);
  final s = rules.initial(r);
  var guard = 0;
  while (!rules.isOver(s) && s.ply < rules.maxPly && guard++ < 6000) {
    if (rules.needsChance(s)) {
      rules.applyChance(s, r);
      continue;
    }
    final m = rules.policy(s, noise[s.turn], r)!;
    expect(rules.moves(s), contains(m), reason: 'bot kural dışı hamle önerdi');
    rules.apply(s, m);
  }
  expect(rules.isOver(s), isTrue, reason: 'maç son turda bitmeli');
  return (rules.winner(s), s.ply);
}

void main() {
  group('kurallar', () {
    test('harita bağlı, her şehir en çok 5 günlük yolda; komşular simetrik', () {
      for (var a = 0; a < SilkRoadRules.cities; a++) {
        for (var b = 0; b < SilkRoadRules.cities; b++) {
          expect(SilkRoadRules.dist[a][b], lessThanOrEqualTo(5));
          expect(SilkRoadRules.dist[a][b], SilkRoadRules.dist[b][a]);
        }
        for (final n in SilkRoadRules.neighbours(a)) {
          expect(SilkRoadRules.neighbours(n), contains(a));
        }
      }
      // Her malın ucuz bir kaynağı ve en az iki katı pahalı bir pazarı var.
      for (var g = 0; g < SilkRoadRules.goods; g++) {
        var hi = 0;
        for (var c = 0; c < SilkRoadRules.cities; c++) {
          if (SilkRoadRules.base[c][g] > hi) hi = SilkRoadRules.base[c][g];
        }
        expect(SilkRoadRules.floorPrice(g), lessThanOrEqualTo(5));
        expect(hi, greaterThanOrEqualTo(SilkRoadRules.floorPrice(g) * 2));
      }
    });

    test('alış fiyatı yükseltir, satış düşürür; bedel ve gelir birim birim', () {
      const r = SilkRoadRules(2);
      final s = _market(r);
      final c = r.city(s, 0);
      const g = 4; // Tebriz halısı
      final p0 = r.buyPrice(s, c, g);
      final gold0 = r.gold(s, 0);
      expect(r.buyCost(s, c, g, 2), p0 + p0 + 1);
      r.apply(s, mv(-1, SilkRoadRules.buyCell + g, 2));
      expect(r.cargo(s, 0, g), 2);
      expect(r.gold(s, 0), gold0 - (p0 + p0 + 1));
      expect(r.buyPrice(s, c, g), p0 + 2);
      final sp = r.sellPrice(s, c, g);
      r.apply(s, mv(-1, SilkRoadRules.sellCell + g, 1));
      expect(r.gold(s, 0), gold0 - (p0 + p0 + 1) + sp);
      expect(r.buyPrice(s, c, g), p0 + 1);
      // Aynı şehirde al-sat zarar ettirir (tüccar payı).
      expect(r.gold(s, 0), lessThan(gold0));
    });

    test('deve sınırı, yük sınırı ve altın yetmeyince alış yok', () {
      const r = SilkRoadRules(2);
      final s = _market(r);
      final c = r.city(s, 0);
      final free = r.camels(s, 0) - r.load(s, 0);
      final buys = r.moves(s).where((m) => mvTo(m) == SilkRoadRules.buyCell + 4);
      expect(buys.map(mvExtra).reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(free));
      s.vars[11] = 0; // altın yok
      expect(r.moves(s).any((m) => mvTo(m) >= SilkRoadRules.buyCell && mvTo(m) < SilkRoadRules.buyCell + 6), isFalse);
      expect(r.moves(s).contains(mv(-1, SilkRoadRules.camelCell, 1)), isFalse);
      s.vars[11] = 500;
      for (var k = r.camels(s, 0); k < SilkRoadRules.maxCamels; k++) {
        r.apply(s, mv(-1, SilkRoadRules.camelCell, 1));
      }
      expect(r.camels(s, 0), SilkRoadRules.maxCamels);
      expect(r.moves(s).contains(mv(-1, SilkRoadRules.camelCell, 1)), isFalse);
      expect(c, r.city(s, 0));
    });

    test('yalnız komşu şehre gidilir; yol sırayı bitirir, tur sonunda fiyatlar döner', () {
      const r = SilkRoadRules(2);
      final s = _market(r);
      final c = r.city(s, 0);
      final travel = r.moves(s).where((m) => m != kPass && mvTo(m) < SilkRoadRules.cities).map(mvTo).toSet();
      expect(travel, SilkRoadRules.neighbours(c).toSet());
      r.apply(s, mv(-1, SilkRoadRules.buyCell + 4, 2));
      final before = r.offset(s, c, 4);
      final to = SilkRoadRules.neighbours(c).first;
      r.apply(s, mv(-1, to));
      expect(r.city(s, 0), to);
      expect(s.turn, 1);
      expect(r.needsChance(s), isTrue);
      r.applyChance(s, _Calm());
      r.apply(s, kPass);
      expect(s.turn, 0);
      expect(s.vars[2], 2);
      expect(r.offset(s, c, 4), before - 1, reason: 'tur sonunda bir adım olağana');
    });

    test('kum fırtınası bir yük götürür; şenlik ve bolluk fiyatı oynatır', () {
      const r = SilkRoadRules(2);
      final s = _market(r);
      r.apply(s, mv(-1, SilkRoadRules.buyCell + 4, 2));
      r.apply(s, kPass);
      r.applyChance(s, _Calm());
      r.apply(s, kPass);
      final load = r.load(s, 0);
      r.applyChance(s, _Fixed([2, 0]));
      expect(r.load(s, 0), load - 1);
      expect(s.vars[4], 3);
      final t = _market(r, 3);
      final b0 = r.buyPrice(t, 2, 1);
      r.apply(t, kPass);
      r.applyChance(t, _Fixed([0, 2, 1]));
      expect(r.buyPrice(t, 2, 1), b0 + 4);
    });

    test('son tur bitince en varlıklı kazanır; kayıt aynen geri okunur', () {
      for (final n in [2, 3, 4]) {
        final r = SilkRoadRules(n);
        final (w, plies) = _botGame(r, List.filled(n, 0.2), 9 + n);
        expect(w, inInclusiveRange(0, n - 1));
        expect(plies, lessThan(r.maxPly));
      }
      const r = SilkRoadRules(3);
      final s = _market(r);
      r.apply(s, mv(-1, SilkRoadRules.buyCell + 4, 1));
      expect(r.parse(s.serialize()).serialize(), s.serialize());
    });
  });

  group('bot dengesi (bot-bot benzetimi)', () {
    test('güçlü bot gürültülü botları açık farkla yener (2, 3, 4 kervan)', () {
      for (final n in [2, 3, 4]) {
        final r = SilkRoadRules(n);
        var wins = 0;
        const games = 150;
        for (var i = 0; i < games; i++) {
          if (_botGame(r, [0.0, ...List.filled(n - 1, 0.85)], 1000 + i).$1 == 0) wins++;
        }
        expect(wins / games, greaterThan(n == 2 ? 0.8 : 0.6), reason: '$n kervan: $wins/$games');
      }
    });

    test('eşit botlarda koltuk sırası belirleyici değil', () {
      for (final n in [2, 3, 4]) {
        final r = SilkRoadRules(n);
        final wins = List.filled(n, 0);
        const games = 300;
        for (var i = 0; i < games; i++) {
          final w = _botGame(r, List.filled(n, 0.0), 5000 + i * 3).$1;
          wins[w]++;
        }
        for (var p = 0; p < n; p++) {
          final rate = wins[p] / games;
          expect(rate, inInclusiveRange(0.55 / n, 1.6 / n), reason: '$n kervan, koltuk $p: $wins');
        }
      }
    });

    test('rakip zorluk basamaklarına göre güçlenir', () {
      final g = MasaPresets.silkRoad('oyun-ipek-yolu-tuccarlari');
      var prev = 2.0;
      for (final d in [1, 4, 7, 10]) {
        expect(g.opponentFor(d).noise, lessThan(prev));
        prev = g.opponentFor(d).noise;
        expect(g.rulesFor(d).players, d <= 3 ? 2 : (d <= 6 ? 3 : 4));
      }
    });
  });

  test('bölümler üretilir ve doğrulanır', () {
    final g = MasaPresets.silkRoad('oyun-ipek-yolu-tuccarlari');
    const planner = LevelPlanner(gameId: 'oyun-ipek-yolu-tuccarlari', optionalMechanics: []);
    for (final lv in [1, 2, 3, 5, 10, 77, 500, 50000]) {
      final gl = g.build(planner.spec(lv));
      expect(gl.validation.ok, isTrue, reason: 'bölüm $lv');
      final back = gl.puzzle.rules.parse(gl.puzzle.start.serialize());
      expect(back.serialize(), gl.puzzle.start.serialize());
    }
  });

  test('33 dilde şehir, olay ve düğme yazıları', () {
    for (final l in [...kSilkCityNames, ...kSilkEvents, kSilkBuy, kSilkSell, kSilkCamel]) {
      expect(l.length, Strings.languages.length);
      expect(l.every((x) => x.trim().isNotEmpty), isTrue);
    }
  });

  group('tahta görünümü', () {
    tearDown(() => BoardView.syncAi = false);

    for (final (lang, size) in const [('tr', Size(393, 852)), ('ar', Size(393, 852)), ('ja', Size(412, 915)), ('tr', Size(1280, 800)), ('en', Size(800, 1280))]) {
      testWidgets('$lang ${size.width.toInt()}×${size.height.toInt()}: dokunarak al, sat, yola çık; botlarla sona kadar', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        BoardView.syncAi = true;
        final g = MasaPresets.silkRoad('oyun-ipek-yolu-tuccarlari');
        final gl = g.build(const LevelPlanner(gameId: 'oyun-ipek-yolu-tuccarlari', optionalMechanics: []).spec(4));
        RoundResult? res;
        await tester.pumpWidget(MaterialApp(
          home: Directionality(
            textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              body: BoardView(
                skin: const SilkRoadSkin(),
                ctx: PlayContext(
                  spec: gl.spec,
                  generated: gl,
                  resume: const {},
                  pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
                  background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
                  colorBlind: lang == 'en',
                  reducedMotion: true,
                  leftHanded: false,
                  lang: lang,
                  t: (k, [p = const {}]) => k,
                  finish: (r) => res = r,
                  saveResume: (_) {},
                  requestHint: () async => true,
                  requestBooster: () async => false,
                  requestContinue: () async => false,
                  sfx: (_) {},
                ),
              ),
            ),
          ),
        ));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        // Tahtaya dokunma: şehir ve pazar düğmeleri hücrelere eşlenir.
        const skin = SilkRoadSkin();
        final board = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'board');
        expect(board, findsOneWidget);
        final box = tester.getRect(board);
        final st = (gl.puzzle as BoardLevel).start as GridState;
        final rules = SilkRoadRules(st.vars[3]);
        expect(skin.hit(Offset(box.width * kSilkCityPos[3].$1, box.width * 0.8 * kSilkCityPos[3].$2), box.size, st), 3);
        // Halı alma düğmesi (Tebriz'de ucuz): dokun → yükte bir halı.
        Offset? buy;
        for (var y = box.height * 0.6; y < box.height && buy == null; y += 2) {
          for (var x = box.width * (4 / 6); x < box.width * (5 / 6); x += 2) {
            if (skin.hit(Offset(x, y), box.size, st) == SilkRoadRules.buyCell + 4) {
              buy = Offset(x, y);
              break;
            }
          }
        }
        expect(buy, isNotNull);
        await tester.tapAt(box.topLeft + buy!);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        // Yola çık: ilk komşu şehre dokun.
        final to = SilkRoadRules.neighbours(rules.city(st, 0)).first;
        await tester.tapAt(box.topLeft + Offset(box.width * kSilkCityPos[to].$1, box.width * 0.8 * kSilkCityPos[to].$2));
        // Kalan oyun: sıra bana gelince beklerim (pas), botlar ticaret yapar.
        var guard = 0;
        while (res == null && guard++ < 1200) {
          await tester.pump(const Duration(milliseconds: 500));
          final pass = find.byIcon(Icons.skip_next_rounded);
          if (pass.evaluate().isNotEmpty) await tester.tap(pass.first, warnIfMissed: false);
        }
        expect(res, isNotNull, reason: 'oyun sona ermeli');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }, timeout: const Timeout(Duration(minutes: 6)));
    }
  });
}

/// Sırayla verilen sayılar (olay zarı, şehir, mal…).
class _Fixed extends SeededRandom {
  final List<int> seq;
  int i = 0;
  _Fixed(this.seq) : super(1);
  @override
  int nextInt(int max) => i < seq.length ? seq[i++] % max : 0;
}
