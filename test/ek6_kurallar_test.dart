// EK6 kural tamamlama: Satranç960 (FIDE Satranç Kuralları, Kılavuz III),
// satranç saati (FIDE 6.9, Ek A/B), tavla katlama küpü (bkgm.com/rules.html).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masa_motoru/masa_motoru.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

const w = 0, b = 8;

GridState empty() {
  final s = GridState(8, 8, List.filled(64, -1), List.filled(8, 0, growable: true));
  return s;
}

int sq(String a) => (8 - int.parse(a[1])) * 8 + a.codeUnitAt(0) - 97;

void main() {
  group('Satranç960 başlangıç dizilişi', () {
    const r960 = ChessRules(ChessVariant.chess960);

    test('960 farklı diziliş; filler zıt renkte, şah iki kale arasında, siyah aynası', () {
      final seen = <String>{};
      for (var i = 0; i < 20000; i++) {
        final s = r960.initial(SeededRandom(i));
        final back = [for (var c = 0; c < 8; c++) pieceType(s.cells[56 + c])];
        expect(back.where((t) => t == cB).length, 2);
        final bs = [for (var c = 0; c < 8; c++) if (back[c] == cB) c];
        expect(bs[0] % 2 != bs[1] % 2, isTrue, reason: 'filler farklı renk karede');
        final k = back.indexOf(cK);
        final rs = [for (var c = 0; c < 8; c++) if (back[c] == cR) c];
        expect(rs.first < k && k < rs.last, isTrue);
        expect(back.where((t) => t == cN).length, 2);
        expect(back.where((t) => t == cQ).length, 1);
        for (var c = 0; c < 8; c++) {
          expect(s.cells[c], 8 + back[c], reason: 'siyah aynı dizilişte');
        }
        expect(s.vars[6], rs.last * 8 + rs.first);
        seen.add(back.join());
      }
      expect(seen.length, 960);
    });

    test('klasik kurallar 960 konumunu oynar (rok sütunları durumda)', () {
      const std = ChessRules();
      final s = std.setupStart(std.initial(SeededRandom(1)), const [1], SeededRandom(5));
      expect(std.moves(s), isNotEmpty);
      final same = std.setupStart(std.initial(SeededRandom(1)), const [0], SeededRandom(5));
      expect(same.serialize(), std.initial(SeededRandom(1)).serialize());
    });
  });

  group('Satranç960 roku', () {
    const r = ChessRules();
    GridState pos(Map<String, int> pieces, {int rights = 3}) {
      final s = empty();
      pieces.forEach((k, v) => s.cells[sq(k)] = v);
      s.vars[2] = rights;
      s.vars[6] = 7 * 8 + 0; // kısa kale h, uzun kale a
      return s;
    }

    test('şah b1, kaleler a1/h1: uzun rokta şah c1 kale d1; kısa rokta şah g1 kale f1', () {
      final s = pos({'b1': w + cK, 'a1': w + cR, 'h1': w + cR, 'h8': b + cK});
      final ms = r.moves(s);
      final long = mv(sq('b1'), sq('c1'), 10), short = mv(sq('b1'), sq('g1'), 9);
      expect(ms, containsAll([long, short]));
      final a = s.copy();
      r.apply(a, long);
      expect(a.cells[sq('c1')], w + cK);
      expect(a.cells[sq('d1')], w + cR);
      expect(a.cells[sq('a1')], -1);
      expect(a.cells[sq('b1')], -1);
      final c = s.copy();
      r.apply(c, short);
      expect(c.cells[sq('g1')], w + cK);
      expect(c.cells[sq('f1')], w + cR);
      expect(c.cells[sq('h1')], -1);
    });

    test('şahın ya da kalenin yolu ve varış karesi boş olmalı', () {
      final s = pos({'b1': w + cK, 'a1': w + cR, 'h1': w + cR, 'd1': w + cN, 'h8': b + cK});
      expect(r.moves(s).where((m) => mvExtra(m) >= 9), isEmpty);
    });

    test('şah geçtiği ya da vardığı karede tehdit altındaysa rok yok', () {
      final s = pos({'b1': w + cK, 'a1': w + cR, 'h1': w + cR, 'e8': b + cR, 'h8': b + cK});
      final ms = r.moves(s);
      expect(ms.where((m) => mvExtra(m) == 9), isEmpty, reason: 'e1 tehdit altında');
      expect(ms.where((m) => mvExtra(m) == 10), isNotEmpty);
    });

    test('şah zaten g1\'de: kısa rokta yalnız kale f1\'e gider; şahı kaleye dokunmak roktur', () {
      final s = pos({'g1': w + cK, 'h1': w + cR, 'a1': w + cR, 'a8': b + cK});
      final m = mv(sq('g1'), sq('h1'), 9);
      expect(r.moves(s), contains(m));
      expect(r.tapMove(s, sq('g1'), sq('h1')), m);
      r.apply(s, m);
      expect(s.cells[sq('g1')], w + cK);
      expect(s.cells[sq('f1')], w + cR);
      final t = pos({'b1': w + cK, 'a1': w + cR, 'h1': w + cR, 'h8': b + cK});
      expect(r.tapMove(t, sq('b1'), sq('a1')), mv(sq('b1'), sq('c1'), 10));
      expect(r.tapMove(t, sq('b1'), sq('c1')), isNull);
    });
  });

  group('Satranç saati', () {
    test('kategoriler: FIDE Ek A (hızlı) ve Ek B (yıldırım)', () {
      expect(kClockPresets.map((c) => c.label), ['1+0', '3+2', '5+3', '10+5', '15+10']);
      expect(kClockPresets.map((c) => c.category), [0, 1, 1, 2, 2]);
    });

    test('süre biten kaybeder; rakibin mat edecek taşı yoksa berabere (FIDE 6.9)', () {
      const r = ChessRules();
      final s = empty()
        ..cells[sq('e1')] = w + cK
        ..cells[sq('e8')] = b + cK;
      expect(r.flagWinner(s, 0), -1);
      s.cells[sq('c8')] = b + cB;
      expect(r.flagWinner(s, 0), -1, reason: 'şah + fil mat edemez');
      s.cells[sq('a8')] = b + cR;
      expect(r.flagWinner(s, 0), 1);
      expect(r.flagWinner(s, 1), -1, reason: 'beyazda yalnız şah');
      expect(const ChessRules().clockable, isTrue);
      expect(const ChessRules(ChessVariant.atomic).clockable, isFalse);
    });

    testWidgets('arkadaşla: kurulum → Satranç960 + 1+0, süre düşer, bayrak düşen kaybeder', (tester) async {
      BoardView.syncAi = true;
      final g = MasaPresets.chess('oyun-satranc');
      final spec = const LevelPlanner(gameId: 'oyun-satranc', optionalMechanics: []).spec(1, mode: GameModeId.versus);
      final gl = g.build(spec);
      RoundResult? res;
      Map<String, Object?> saved = const {};
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BoardView(
            skin: const ChessSkin(),
            ctx: PlayContext(
              spec: gl.spec,
              generated: gl,
              resume: const {},
              pieceColors: const [Color(0xFFEEEEEE), Color(0xFF222222)],
              background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
              colorBlind: false,
              reducedMotion: true,
              leftHanded: false,
              lang: 'tr',
              t: (k, [p = const {}]) => k,
              finish: (r) => res = r,
              saveResume: (m) => saved = m,
              requestHint: () async => false,
              requestBooster: () async => false,
              requestContinue: () async => false,
              sfx: (_) {},
              seats: const [SeatRole.local, SeatRole.local],
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('Oyun ayarları'), findsOneWidget);
      await tester.tap(find.text('Satranç960'));
      await tester.tap(find.text('1+0 Bullet'));
      await tester.pump();
      await tester.tap(find.text('Başla'));
      await tester.pump();
      expect(find.text('Oyun ayarları'), findsNothing);
      expect(find.textContaining('1:00'), findsNWidgets(2));
      expect((saved['clk'] as List).first, 60);
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('0:55'), findsOneWidget, reason: 'beyazın süresi akar');
      await tester.pump(const Duration(seconds: 56));
      await tester.pump(const Duration(seconds: 1));
      expect(res, isNotNull, reason: 'bayrak düştü');
      expect(res!.headline, 'player_wins', reason: 'beyazın süresi bitti, siyah kazandı');
      BoardView.syncAi = false;
    });
  });

  group('Tavla katlama küpü', () {
    const r = TavlaRules(TavlaVariant.tavla, true);

    TavlaState start() {
      final s = r.initial(SeededRandom(3));
      expect(s.cubeOn, isTrue);
      expect(s.cubeValue, 1);
      // açılış atışı katlanamaz: zar atılmış başlar
      expect(r.moves(s).contains(kTavlaDouble), isFalse);
      return s;
    }

    void finishTurn(TavlaState s) {
      final p = s.turn;
      var g = 0;
      while (s.turn == p && !r.isOver(s) && g++ < 10) {
        r.apply(s, r.moves(s).first);
      }
    }

    test('zar öncesi katla/zar at; kabul edince küp ×2 ve kabul edenin', () {
      final s = start();
      finishTurn(s);
      final p = s.turn;
      expect(r.needsChance(s), isFalse);
      expect(r.moves(s), [kTavlaRoll, kTavlaDouble]);
      r.apply(s, kTavlaDouble);
      expect(s.turn, 1 - p);
      expect(s.cubeOffered, isTrue);
      expect(r.moves(s), [kTavlaTake, kTavlaDrop]);
      r.apply(s, kTavlaTake);
      expect(s.cubeValue, 2);
      expect(s.cubeOwner, 1 - p);
      expect(s.turn, p);
      expect(r.needsChance(s), isTrue, reason: 'katlayan zar atar');
      r.applyChance(s, SeededRandom(1));
      finishTurn(s);
      // Küp artık rakipte: o katlayabilir, katlayan katlayamaz.
      expect(s.turn, 1 - p);
      expect(r.canDouble(s), isTrue);
      r.apply(s, kTavlaRoll);
      expect(r.needsChance(s), isTrue);
      r.applyChance(s, SeededRandom(2));
      finishTurn(s);
      expect(s.turn, p);
      expect(r.canDouble(s), isFalse, reason: 'küp rakipte');
      expect(r.needsChance(s), isTrue);
    });

    test('reddeden küpün değeriyle kaybeder (mars sayılmaz)', () {
      final s = start();
      finishTurn(s);
      final p = s.turn;
      r.apply(s, kTavlaDouble);
      r.apply(s, kTavlaDrop);
      expect(r.isOver(s), isTrue);
      expect(r.winner(s), p);
      expect(r.points(s), 1);
    });

    test('kazanç: küp × kazanç tipi; küp kapalıyken eski akış aynı', () {
      final s = start();
      s.pins[28] = 2; // ×4
      s.vars[0] = 1;
      s.vars[6] = 2; // mars
      expect(r.points(s), 8);
      const plain = TavlaRules();
      final p = plain.initial(SeededRandom(3));
      expect(p.cubeOn, isFalse);
      expect(plain.moves(p).contains(kTavlaRoll), isFalse);
      expect(plain.setupOptions.length, 1);
      expect(const TavlaRules(TavlaVariant.plakoto).setupOptions, isEmpty);
      final on = plain.setupStart(p, const [1], SeededRandom(1));
      expect(on.cubeOn, isTrue);
      expect(plain.moveLabel(kTavlaDouble, 'tr'), 'Katla ×2');
    });

    test('kayıt: küp alanları JSON ile korunur; eski kayıt (27 alan) okunur', () {
      final s = start();
      s.pins[28] = 1;
      s.pins[29] = 2;
      final back = r.parse(s.serialize());
      expect(back.cubeValue, 2);
      expect(back.cubeOwner, 1);
      final old = r.parse(s.serialize().replaceFirst(RegExp(r'"pn":\[[^\]]*\]'), '"pn":[${List.filled(27, 0).join(',')}]'));
      expect(old.cubeOn, isFalse);
    });

    test('bot-bot: küplü 300 oyun biter; katlama, kabul ve pes görülür', () {
      var doubles = 0, takes = 0, drops = 0, maxCube = 1;
      for (var g = 0; g < 300; g++) {
        final rng = SeededRandom(500 + g);
        final s = r.initial(rng);
        final ai = BoardAI(r, depth: 1, nodeBudget: 0, noise: 0.3, r: rng);
        var guard = 0;
        while (!r.isOver(s) && guard++ < 3000) {
          if (r.needsChance(s)) {
            r.applyChance(s, rng);
            continue;
          }
          final m = ai.choose(s);
          expect(r.moves(s), contains(m));
          if (m == kTavlaDouble) doubles++;
          if (m == kTavlaTake) takes++;
          if (m == kTavlaDrop) drops++;
          r.apply(s, m);
        }
        expect(r.isOver(s), isTrue, reason: 'oyun $g');
        expect(r.points(s), greaterThanOrEqualTo(1));
        if (s.cubeValue > maxCube) maxCube = s.cubeValue;
      }
      expect(doubles, greaterThan(0));
      expect(takes + drops, doubles);
      // ignore: avoid_print
      print('tavla küp bot-bot: 300 oyun, $doubles katlama, $takes kabul, $drops pes, en büyük küp ×$maxCube');
    });
  });

  group('Tavla maçı ve Crawford kuralı (bkgm.com/rules.html: "Crawford rule")', () {
    const r = TavlaRules(TavlaVariant.tavla, true, 5);

    void endGame(TavlaState s, int winner, int type) {
      s.vars[0] = 1;
      s.vars[6] = type;
      s.vars[7] = winner;
      r.scoreGame(s);
    }

    void finishTurn(TavlaState s, SeededRandom rng) {
      final p = s.turn;
      var g = 0;
      while (s.turn == p && !r.isOver(s) && g++ < 12) {
        if (r.needsChance(s)) {
          r.applyChance(s, rng);
          continue;
        }
        final ms = r.moves(s);
        r.apply(s, ms.contains(kTavlaRoll) ? kTavlaRoll : ms.first);
      }
    }

    test('oyun bitince puan yazılır, yeni oyun açılış atışıyla başlar; Crawford oyununda katlanmaz', () {
      final rng = SeededRandom(4);
      final s = r.initial(rng);
      expect(s.matchTo, 5);
      s.pins[28] = 2; // küp ×4
      endGame(s, 0, 1);
      expect(s.matchScore(0), 4);
      expect(r.isOver(s), isFalse);
      expect(s.crawfordGame, isTrue, reason: '4/5: sonraki oyun Crawford');
      expect(s.cubeValue, 1, reason: 'küp yeni oyunda ortada');
      expect(r.needsChance(s), isTrue, reason: 'açılış atışı');
      r.applyChance(s, rng);
      expect(r.dice(s).length, 2);
      for (var i = 0; i < 6; i++) {
        finishTurn(s, rng);
        if (r.isOver(s)) break;
        expect(r.moves(s).contains(kTavlaDouble), isFalse, reason: 'Crawford oyunu');
        expect(r.canDouble(s), isFalse);
      }
      endGame(s, 1, 2); // mars: 2 puan
      expect(s.matchScore(1), 2);
      expect(s.crawfordGame, isFalse);
      expect(s.pins[34], 2, reason: 'Crawford sonrası');
      r.applyChance(s, rng);
      finishTurn(s, rng);
      expect(r.canDouble(s), isTrue, reason: 'Crawford sonrası katlama yine var');
      endGame(s, 0, 1);
      expect(r.isOver(s), isTrue);
      expect(r.winner(s), 0);
      expect(s.matchScore(0), 5);
    });

    test('kurulum: maç uzunluğu seçilir; kayıt korunur, eski kayıt okunur', () {
      const plain = TavlaRules();
      expect(plain.setupOptions.map((o) => o.id), ['cube', 'match']);
      final s = plain.setupStart(plain.initial(SeededRandom(1)), const [1, 2], SeededRandom(1));
      expect(s.matchTo, 5);
      expect(s.cubeOn, isTrue);
      final back = plain.parse(s.serialize());
      expect(back.matchTo, 5);
      expect(TavlaRules.matchLengths, [0, 3, 5, 7]);
    });

    test('bot-bot: küplü 5 puanlık 60 maç biter; Crawford oyunlarında katlama yok', () {
      var crawfordGames = 0, games = 0;
      for (var g = 0; g < 60; g++) {
        final rng = SeededRandom(900 + g);
        final s = r.initial(rng);
        final ai = BoardAI(r, depth: 1, nodeBudget: 0, noise: 0.3, r: rng);
        var guard = 0, lastSum = 0, wasCrawford = false;
        while (!r.isOver(s) && guard++ < 40000) {
          if (r.needsChance(s)) {
            r.applyChance(s, rng);
            continue;
          }
          if (s.crawfordGame) {
            wasCrawford = true;
            expect(r.moves(s).contains(kTavlaDouble), isFalse);
          }
          r.apply(s, ai.choose(s));
          final sum = s.matchScore(0) + s.matchScore(1);
          if (sum != lastSum) {
            games++;
            lastSum = sum;
          }
        }
        expect(r.isOver(s), isTrue, reason: 'maç $g');
        expect(s.matchScore(r.winner(s)), greaterThanOrEqualTo(5));
        if (wasCrawford) crawfordGames++;
      }
      expect(crawfordGames, greaterThan(0));
      // ignore: avoid_print
      print('tavla maç bot-bot: 60 maç, $games oyun, Crawford görülen maç $crawfordGames');
    });
  });
}
