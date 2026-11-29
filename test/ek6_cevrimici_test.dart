// Çevrimiçi masada kurulum (Satranç960, satranç saati, katlama küpü, tavla
// maçı): masa sahibinin seçimi maçın ilk kaydına yazılır, katılan aynı ayarla
// oynar; saat hamlelerin sunucu zamanından hesaplanır, iki cihaz ayrışmaz.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masa_motoru/masa_motoru.dart';
import 'package:masa_motoru/src/studio_chrome.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/turn_clock.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/online/online_service.dart';
import 'package:studio_core/online/online_testing.dart';

PlayContext _ctx(GeneratedLevel gl, OnlineMatchLink link, void Function(RoundResult) fin) => PlayContext(
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
      colorBlind: false,
      reducedMotion: true,
      leftHanded: false,
      lang: 'tr',
      t: (k, [p = const {}]) => k,
      finish: fin,
      saveResume: (_) {},
      requestHint: () async => false,
      requestBooster: () async => false,
      requestContinue: () async => false,
      sfx: (_) {},
      seats: [for (var i = 0; i < 2; i++) i == link.mySeat ? SeatRole.local : SeatRole.remote],
      match: link,
    );

class _Two {
  final OnlineTestTable t;
  final List<OnlineMatchLink> links;
  final List<RoundResult?> res = [null, null];
  final Widget Function(PlayContext) view;
  final GeneratedLevel gl;
  _Two(this.t, this.gl, this.view) : links = [OnlineMatchLink(t.matches[0]), OnlineMatchLink(t.matches[1])];

  Widget build() => MaterialApp(
        home: Row(children: [
          for (var i = 0; i < 2; i++)
            Expanded(child: KeyedSubtree(key: ValueKey('c$i'), child: view(_ctx(gl, links[i], (r) => res[i] = r)))),
        ]),
      );
}

Future<_Two> _open(WidgetTester tester, GameRules rules, Widget Function(PlayContext) view) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(900, 820);
  addTearDown(tester.view.reset);
  BoardView.syncAi = true;
  final t = await OnlineTestTable.open(gameId: rules.gameId, seats: 2, humans: 2);
  final spec = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).run(GameModeId.online, t.seed, difficulty: 4);
  final two = _Two(t, rules.build(spec), view);
  await tester.pumpWidget(two.build());
  await tester.pump();
  return two;
}

dynamic _state(WidgetTester tester, int i) => tester.state(find.byType(BoardView).at(i));

/// Ev sahibinin koltuğu: kurulum panelini gösteren istemci.
int _hostIndex(_Two two) => two.links[0].isHost ? 0 : 1;

void main() {
  tearDown(() {
    BoardView.syncAi = false;
    TurnClock.seconds = 30;
  });

  testWidgets('Satranç960 + 1+0: katılan bekler, aynı diziliş; saat sunucu zamanıyla, bayrakta iki cihaz aynı sonuç', (tester) async {
    final two = await _open(tester, MasaPresets.chess('oyun-satranc'), (c) => BoardView(ctx: c, skin: const ChessSkin()));
    final h = _hostIndex(two);
    expect(find.text('Oyun ayarları'), findsOneWidget, reason: 'yalnız masa sahibinde');
    expect(find.textContaining('Masa sahibi oyun ayarlarını'), findsOneWidget, reason: 'katılan bekler');
    await tester.tap(find.text('Satranç960'));
    await tester.tap(find.text('1+0 Bullet'));
    await tester.pump();
    await tester.tap(find.byType(StudioButton));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining('Masa sahibi oyun ayarlarını'), findsNothing);
    final s0 = _state(tester, 0).s.serialize(), s1 = _state(tester, 1).s.serialize();
    expect(s0, s1, reason: 'iki cihazda aynı 960 dizilişi');
    // Dört hamle: her hamleden önce sunucu saati ilerler.
    for (var k = 0; k < 4; k++) {
      two.t.advance(Duration(seconds: 3 + k));
      for (var i = 0; i < 2; i++) {
        final st = _state(tester, i);
        if (st.s.turn == two.links[i].mySeat) st.debugPlayFirst();
      }
      for (var j = 0; j < 4; j++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }
    final c0 = List<int>.from(_state(tester, 0).debugClock), c1 = List<int>.from(_state(tester, 1).debugClock);
    expect((c0[0] - c1[0]).abs(), lessThan(300), reason: 'beyazın süresi iki cihazda aynı: $c0 $c1');
    expect((c0[1] - c1[1]).abs(), lessThan(300));
    expect(c0[0], lessThan(60000 - 3000));
    // Kimse oynamaz: sıradakinin süresi biter, iki cihaz aynı kazananı görür.
    for (var j = 0; j < 80 && (two.res[0] == null || two.res[1] == null); j++) {
      two.t.advance(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(two.res[0], isNotNull);
    expect(two.res[1], isNotNull);
    expect(two.res[0]!.won, isNot(two.res[1]!.won), reason: 'biri kazanır, diğeri kaybeder');
    expect(h, inInclusiveRange(0, 1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Tavla: küp + 3 puanlık maç çevrimiçi aynı ayarla, sonuna kadar oynanır', (tester) async {
    TurnClock.seconds = 1;
    final two = await _open(tester, MasaPresets.tavla('oyun-tavla'), (c) => BoardView(ctx: c, skin: const TavlaSkin()));
    await tester.tap(find.byType(StudioChoice).at(1)); // küp açık
    await tester.tap(find.byType(StudioChoice).at(3)); // 3 puan
    await tester.pump();
    await tester.tap(find.byType(StudioButton));
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 2; i++) {
      final st = _state(tester, i).s as TavlaState;
      expect(st.cubeOn, isTrue);
      expect(st.matchTo, 3);
    }
    var ms = 0;
    while ((two.res[0] == null || two.res[1] == null) && ms < 3600 * 1000) {
      await tester.pump(const Duration(milliseconds: 250));
      ms += 250;
    }
    expect(two.res[0], isNotNull, reason: 'maç bitti');
    expect(_state(tester, 0).s.serialize(), _state(tester, 1).s.serialize(), reason: 'ayrışma yok');
    expect(two.res[0]!.won, isNot(two.res[1]!.won));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }, timeout: const Timeout(Duration(minutes: 10)));
}
