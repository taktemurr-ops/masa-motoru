// EK6 görsel denetim: arkadaşla oyun kurulum paneli (Satranç960, saat),
// saatli satranç ve tavla katlama küpü düğmeleri; telefon ve tablet, tr ve ar.
// Görüntüler günlüğe base64 PNG olarak yazılır (EK6SHOT|ad|veri).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masa_motoru/masa_motoru.dart';
import 'package:masa_motoru/src/studio_chrome.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/studio_look.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, Iterable<File> files) async {
    final l = FontLoader(family);
    var n = 0;
    for (final f in files) {
      if (!f.existsSync()) continue;
      l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
      n++;
    }
    if (n > 0) await l.load();
  }

  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final mf = Directory('${artifacts.path}/material_fonts');
  if (mf.existsSync()) {
    final all = mf.listSync().whereType<File>().toList();
    await load('Roboto', all.where((f) => f.path.contains('Roboto-') && f.path.endsWith('.ttf')));
    await load('MaterialIcons', all.where((f) => f.path.contains('MaterialIcons')));
  }
  const noto = '/usr/share/fonts/truetype/noto';
  await load('Noto Naskh Arabic', [File('$noto/NotoNaskhArabic-Regular.ttf'), File('$noto/NotoNaskhArabic-Bold.ttf')]);
  await load('Noto Sans CJK', [File('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc')]);
}

final _key = GlobalKey();

PlayContext _ctx(GeneratedLevel gl, String lang) => PlayContext(
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
      colorBlind: false,
      reducedMotion: true,
      leftHanded: false,
      lang: lang,
      t: (k, [p = const {}]) => k,
      finish: (_) {},
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
      seats: const [SeatRole.local, SeatRole.local],
    );

Widget _host(Widget child, String lang) => MaterialApp(
      theme: ThemeData(
        brightness: Brightness.light,
        extensions: const [StudioLook()],
        fontFamily: 'Roboto',
        fontFamilyFallback: const ['Noto Naskh Arabic', 'Noto Sans CJK'],
      ),
      home: Directionality(
        textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(backgroundColor: const Color(0xFF101426), body: RepaintBoundary(key: _key, child: child)),
      ),
    );

Future<void> _shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 50));
  final ro = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final img = await ro.toImage(pixelRatio: 0.6);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    // ignore: avoid_print
    print('EK6SHOT|$name|${base64Encode(data!.buffer.asUint8List())}');
  });
}

void main() {
  for (final (dev, size) in const [('tel', Size(393, 852)), ('tab', Size(1280, 800))]) {
    for (final lang in const ['tr', 'ar']) {
      testWidgets('kurulum ve saat $dev $lang', (t) async {
        await _loadFonts();
        BoardView.syncAi = true;
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        final g = MasaPresets.chess('oyun-satranc');
        final gl = g.build(const LevelPlanner(gameId: 'oyun-satranc', optionalMechanics: []).spec(1, mode: GameModeId.versus));
        await t.pumpWidget(_host(BoardView(ctx: _ctx(gl, lang), skin: const ChessSkin()), lang));
        await t.pump();
        await _shot(t, 'satranc-kurulum-$dev-$lang');
        final choices = find.byType(StudioChoice);
        await t.tap(choices.at(1)); // Satranç960
        await t.tap(choices.at(4)); // 3+2
        await t.pump();
        await t.tap(find.byType(StudioButton));
        await t.pump();
        await t.pump(const Duration(seconds: 3));
        await _shot(t, 'satranc-saat-$dev-$lang');
        await t.pumpWidget(const SizedBox());
        final tv = MasaPresets.tavla('oyun-tavla');
        final tl = tv.build(const LevelPlanner(gameId: 'oyun-tavla', optionalMechanics: []).spec(1, mode: GameModeId.versus));
        await t.pumpWidget(_host(BoardView(ctx: _ctx(tl, lang), skin: const TavlaSkin()), lang));
        await t.pump();
        await t.tap(find.byType(StudioChoice).at(1)); // küp açık
        await t.pump();
        await t.tap(find.byType(StudioButton));
        await t.pump();
        // İlk hamleyi oyna: sıra karşıya geçince katla/zar at düğmeleri çıkar.
        for (var i = 0; i < 40; i++) {
          await t.pump(const Duration(milliseconds: 600));
          final roll = find.byIcon(Icons.casino_rounded);
          if (roll.evaluate().isNotEmpty) break;
          final st = t.state(find.byType(BoardView)) as dynamic;
          st.debugPlayFirst();
        }
        await _shot(t, 'tavla-kup-$dev-$lang');
        await t.pumpWidget(const SizedBox());
        BoardView.syncAi = false;
        t.view.resetPhysicalSize();
      });
    }
  }
}
