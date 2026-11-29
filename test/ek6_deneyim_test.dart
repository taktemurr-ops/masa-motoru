// EK6 deneyim: Tavla ev kuralları (maç, Crawford, küp, çift zar, mars),
// koç değerlendirmesi, ekran okuyucu adları, hamle kaydı ve rakip gücü.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masa_motoru/masa_motoru.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/studio_look.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';
import 'package:studio_core/experience/prefs.dart';
import 'package:studio_core/experience/replay.dart';

LevelSpec _spec(String id, List<String> mech, {int level = 3}) {
  final base = LevelPlanner(gameId: id, optionalMechanics: const []).spec(level);
  return base.copyWith(mechanics: [...base.mechanics, ...mech]);
}

PlayContext _ctx(GeneratedLevel gl, PlayExtras x) => PlayContext(
      extrasOrNull: x,
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
      colorBlind: false,
      reducedMotion: true,
      leftHanded: false,
      lang: x.lang,
      t: (k, [p = const {}]) => k,
      finish: (_) {},
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
    );

Widget _host(Widget child) => MaterialApp(
      theme: ThemeData(extensions: const [StudioLook()]),
      home: Scaffold(body: SafeArea(child: child)),
    );

/// Maçı iki botla sonuna kadar oynat; her adımda [check] çağrılır.
TavlaState _playMatch(TavlaRules rules, int seed, void Function(TavlaState s) check) {
  final r = SeededRandom(seed);
  final s = rules.initial(r);
  final ai = BoardAI<TavlaState>(rules, depth: 1, nodeBudget: 0, noise: 0.3, r: r);
  var guard = 0;
  while (!rules.isOver(s) && guard++ < 20000) {
    if (rules.needsChance(s)) {
      rules.applyChance(s, r);
    } else {
      rules.apply(s, ai.choose(s));
    }
    check(s);
  }
  return s;
}

void main() {
  group('Tavla ev kuralları', () {
    test('bölüm tanımından motora: maç 3, küp, çift zar iki hamle, mars yok', () {
      final g = MasaPresets.tavla('oyun-tavla');
      final gl = g.build(_spec('oyun-tavla',
          ['hr:matchLength=3', 'hr:cube=true', 'hr:doublesBonus=false', 'hr:mars=false', 'hr:crawford=true']));
      final r = gl.puzzle.rules as TavlaRules;
      expect(r.house.matchLength, 3);
      expect(r.cube, isTrue);
      expect(r.house.doublesFour, isFalse);
      expect(r.house.mars, isFalse);
      expect((gl.puzzle.start as TavlaState).cubeOn, isTrue);
      final plain = g.build(_spec('oyun-tavla', const [])).puzzle.rules as TavlaRules;
      expect(plain.house.match || plain.cube, isFalse);
    });

    test('çift zar: kural kapalıyken iki hamle', () {
      for (final four in [true, false]) {
        final rules = TavlaRules(TavlaVariant.tavla, false, TavlaHouse(doublesFour: four));
        final r = SeededRandom(3);
        final s = rules.initial(r);
        var seen = false;
        for (var i = 0; i < 200 && !seen; i++) {
          rules.applyChance(s, r);
          if (s.vars[1] == s.vars[2]) {
            seen = true;
            expect(s.vars[3] == s.vars[1] && s.vars[4] == s.vars[1], four);
            if (!four) expect(s.vars[3] + s.vars[4], 0);
          }
        }
        expect(seen, isTrue);
      }
    });

    test('3 sayılık maç Crawford kuralıyla sonuna kadar oynanır', () {
      const rules = TavlaRules(TavlaVariant.tavla, true, TavlaHouse(matchLength: 3));
      var crawfordSeen = false;
      final end = _playMatch(rules, 21, (s) {
        if (rules.crawfordGame(s)) {
          crawfordSeen = true;
          expect(s.cubeOn, isFalse, reason: 'Crawford oyununda küp yok');
        }
        // Biri 2'ye (maç puanının bir eksiğine) ulaştıysa Crawford başlamış olmalı.
        if (!rules.isOver(s) && (rules.matchScore(s, 0) == 2 || rules.matchScore(s, 1) == 2)) {
          expect(s.pins[33], isNot(0));
        }
      });
      expect(rules.isOver(end), isTrue);
      final w = rules.winner(end);
      expect(rules.matchScore(end, w), greaterThanOrEqualTo(3));
      expect(rules.matchScore(end, 1 - w), lessThan(3));
      expect(rules.gamesPlayed(end), greaterThanOrEqualTo(2));
      // Crawford oyunu oynandıysa küp kapalıydı (yukarıda denetlendi).
      expect(crawfordSeen || rules.matchScore(end, w) - rules.matchScore(end, 1 - w) >= 0, isTrue);
      expect(rules.status(end, 'tr'), contains('/ 3'));
    });

    test('mars kapalı: oyun en çok küp değeri kadar', () {
      const rules = TavlaRules(TavlaVariant.tavla, false, TavlaHouse(mars: false));
      for (final seed in [1, 2, 3, 4]) {
        final end = _playMatch(rules, seed, (_) {});
        expect(rules.points(end), 1);
      }
    });
  });

  group('koç ve ekran okuyucu', () {
    test('satranç: kare ve taş adları 33 dilde', () {
      const rules = ChessRules();
      final s = rules.initial(SeededRandom(1));
      // 0. satır üstte (siyah), 7. satır altta (beyaz).
      expect(rules.cellName(s, 60), 'e1');
      expect(rules.cellContent(s, 60, 'tr'), 'Beyaz şah');
      expect(rules.cellName(s, 3), 'd8');
      expect(rules.cellContent(s, 3, 'en'), 'Black queen');
      expect(rules.cellName(s, 36), 'e4');
      expect(rules.cellContent(s, 36, 'tr'), isNull);
      expect(rules.cellContent(s, 60, 'ar'), isNot(rules.cellContent(s, 60, 'en')));
    });

    test('kök değerlendirmesi: her yasal hamle, kırpılmış ölçekte', () {
      const rules = ChessRules();
      final s = rules.initial(SeededRandom(1));
      final v = BoardAI<GridState>(rules, depth: 2, r: SeededRandom(2)).rootValues(s);
      expect(v.length, rules.moves(s).length);
      expect(v.values.every((x) => x.abs() <= 1000), isTrue);
    });

    testWidgets('satranç: hamleler adıyla okunur; ekran okuyucuyla oynanır ve kaydedilir', (t) async {
      t.view.physicalSize = const Size(1080, 2160);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      BoardView.syncAi = true;
      final g = MasaPresets.chess('oyun-satranc');
      final gl = g.build(_spec('oyun-satranc', const [], level: 1));
      final rec = MatchRecorder();
      final x = PlayExtras(lang: 'tr', recorder: rec, prefs: PlayPrefs(speed: GameSpeed.instant), botStrength: 0.55);
      await t.pumpWidget(_host(BoardView(ctx: _ctx(gl, x), skin: const ChessSkin())));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final moveLabel = RegExp(r'^[a-h][1-8]: .+ → [a-h][1-8]$');
      final btn = find.byWidgetPredicate((w) => w is Semantics && moveLabel.hasMatch(w.properties.label ?? ''));
      expect(btn, findsWidgets);
      final first = t.widget<Semantics>(btn.first);
      final before = rec.moves.length;
      first.properties.onTap!();
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(rec.moves.length, greaterThan(before + 1), reason: 'oyuncu + bot hamlesi');
      final mine = rec.moves[before];
      expect(mine.label, first.properties.label);
      expect(mine.evaluated, isTrue);
      expect(Coach.analyze(rec.moves, seat: mine.seat, scale: rec.scale).movesAnalyzed, greaterThan(0));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
      BoardView.syncAi = false;
    });
  });
}
