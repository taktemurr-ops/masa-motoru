// İpek Yolu Tüccarları ekran görüntüleri (yalnız SHOTS=true ile; CI'da
// workflow_dispatch). Telefon/tablet; Türkçe, Arapça ve Japonca; açılış,
// oyun ortası ve sonuç.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masa_motoru/masa_motoru.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/studio_ui.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';

const _on = bool.fromEnvironment('SHOTS');

Future<void> _fonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) return;
  final files = dir.listSync().whereType<File>().toList();
  final roboto = FontLoader('Roboto');
  for (final f in files.where((f) => f.path.contains('Roboto') && f.path.endsWith('.ttf'))) {
    roboto.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
  }
  await roboto.load();
  // Tuvale yazılan metinler (TextPainter, aile belirtilmemiş) test motorunun
  // varsayılan ailesini kullanır: onu da gerçek yazı tipiyle doldur.
  for (final fam in const ['FlutterTest', 'Ahem']) {
    final l = FontLoader(fam);
    for (final f in files.where((f) => f.path.contains('Roboto-Regular') || f.path.contains('Roboto-Bold'))) {
      l.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
    }
    await l.load();
  }
  // Arapça (RTL) ve CJK görüntüleri için sistem Noto yazı tipleri (CI'da kurulur).
  const extra = {
    'NotoArabic': '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
    'NotoCJK': '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
  };
  for (final e in extra.entries) {
    final f = File(e.value);
    if (!f.existsSync()) continue;
    for (final fam in [e.key, 'FlutterTest', 'Roboto']) {
      final l = FontLoader(fam)..addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
      await l.load();
    }
  }
  final icons = FontLoader('MaterialIcons');
  for (final f in files.where((f) => f.path.contains('MaterialIcons'))) {
    icons.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
  }
  await icons.load();
}

PlayContext _ctx(GeneratedLevel gl, String lang, List<SeatRole> seats, void Function(RoundResult) fin) => PlayContext(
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
      finish: fin,
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
      seats: seats,
    );

final _key = GlobalKey();

Widget _host(Widget child, String lang) => RepaintBoundary(
      key: _key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            colorSchemeSeed: const Color(0xFF8A6239),
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['NotoArabic', 'NotoCJK'],
            extensions: [StudioLook.fromSeed(const Color(0xFF8A6239))]),
        home: Scaffold(
          backgroundColor: const Color(0xFF101426),
          body: SafeArea(child: Directionality(textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: child)),
        ),
      ),
    );

Future<void> _snap(WidgetTester t, String name) async {
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('build/shots/$name.png')..createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  if (!_on) return;
  for (final (lang, dev, size, level) in const [
    ('tr', 'p', Size(393, 852), 1),
    ('tr', 't', Size(1280, 800), 7),
    ('ar', 'p', Size(393, 852), 4),
    ('ja', 'p', Size(393, 852), 10),
  ]) {
    testWidgets('shots ipek $lang $dev', (t) async {
      await _fonts();
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      BoardView.syncAi = true;
      final g = MasaPresets.silkRoad('oyun-ipek-yolu-tuccarlari');
      final gl = g.build(const LevelPlanner(gameId: 'oyun-ipek-yolu-tuccarlari', optionalMechanics: []).spec(level));
      final n = g.rulesFor(level.clamp(1, 10)).players;
      RoundResult? res;
      // Açılış: oyuncu koltuğunda, pazar ve yollar seçilebilir.
      await t.pumpWidget(_host(BoardView(key: UniqueKey(), ctx: _ctx(gl, lang, const [], (r) => res = r), skin: const SilkRoadSkin()), lang));
      await t.pump(const Duration(seconds: 1));
      await _snap(t, 'ipek_${lang}_${dev}_0acilis');
      // Botlarla baştan sona: orta ve son.
      res = null;
      await t.pumpWidget(_host(
          BoardView(key: UniqueKey(), ctx: _ctx(gl, lang, List.filled(n, SeatRole.ai), (r) => res = r), skin: const SilkRoadSkin()), lang));
      var ms = 0;
      var mid = false;
      while (res == null && ms < 600000) {
        await t.pump(const Duration(milliseconds: 500));
        ms += 500;
        if (!mid && ms >= 12000) {
          mid = true;
          await _snap(t, 'ipek_${lang}_${dev}_1orta');
        }
      }
      await t.pump(const Duration(seconds: 1));
      await _snap(t, 'ipek_${lang}_${dev}_2son');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
      BoardView.syncAi = false;
      t.view.reset();
    }, timeout: const Timeout(Duration(minutes: 8)));
  }
}
