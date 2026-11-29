// AR masa (pilot): Satranç/Tavla sahnesi, GLB ve USDZ yapısı, yerel sunucu,
// düğmenin yalnız destekleyen cihazda görünmesi. SHOTS_DIR verilirse 3B
// önizleme sayfası ve sahne dosyaları yazılır (başsız Chrome görüntüsü).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:masa_motoru/masa_motoru.dart';
import 'package:masa_motoru/src/ar_board.dart';
import 'package:masa_motoru/src/ar_page.dart';
import 'package:masa_motoru/src/ar_server_io.dart';
import 'package:masa_motoru/src/ar_view.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/app/studio_look.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

final _shots = Platform.environment['SHOTS_DIR'] ?? '';

/// GLB'yi ayrıştırır: (JSON, BIN).
(Map<String, dynamic>, Uint8List) _glb(Uint8List b) {
  final d = ByteData.sublistView(b);
  expect(d.getUint32(0, Endian.little), 0x46546C67);
  expect(d.getUint32(4, Endian.little), 2);
  expect(d.getUint32(8, Endian.little), b.length);
  final jl = d.getUint32(12, Endian.little);
  expect(d.getUint32(16, Endian.little), 0x4E4F534A);
  expect(jl % 4, 0);
  final js = jsonDecode(utf8.decode(b.sublist(20, 20 + jl))) as Map<String, dynamic>;
  final bl = d.getUint32(20 + jl, Endian.little);
  expect(d.getUint32(24 + jl, Endian.little), 0x004E4942);
  final bin = b.sublist(28 + jl, 28 + jl + bl);
  return (js, bin);
}

void _checkGlb(ArScene sc) {
  final (js, bin) = _glb(sc.toGlb());
  expect(js['asset']['version'], '2.0');
  expect((js['buffers'] as List).single['byteLength'], bin.length);
  final views = js['bufferViews'] as List;
  final acc = js['accessors'] as List;
  const sizes = {5126: 4, 5123: 2, 5125: 4};
  const comps = {'VEC3': 3, 'SCALAR': 1};
  for (final a in acc) {
    final v = views[a['bufferView'] as int] as Map;
    final need = (a['count'] as int) * sizes[a['componentType']]! * comps[a['type']]!;
    expect(v['byteLength'], need);
    expect((v['byteOffset'] as int) % 4, 0);
    expect((v['byteOffset'] as int) + need, lessThanOrEqualTo(bin.length));
  }
  final prims = (js['meshes'] as List).single['primitives'] as List;
  expect(prims.length, sc.parts.values.where((p) => p.idx.isNotEmpty).length);
  for (final p in prims) {
    final pos = acc[p['attributes']['POSITION'] as int] as Map;
    expect(pos['min'], hasLength(3));
    expect(pos['max'], hasLength(3));
    // İndeksler köşe sayısını aşmaz.
    final ia = acc[p['indices'] as int] as Map;
    final iv = views[ia['bufferView'] as int] as Map;
    final o = iv['byteOffset'] as int;
    final count = ia['count'] as int;
    final data = ByteData.sublistView(bin, o, o + (iv['byteLength'] as int));
    var maxI = 0;
    for (var i = 0; i < count; i++) {
      final x = ia['componentType'] == 5123 ? data.getUint16(i * 2, Endian.little) : data.getUint32(i * 4, Endian.little);
      if (x > maxI) maxI = x;
    }
    expect(maxI, lessThan(pos['count'] as int));
    expect(count % 3, 0);
  }
}

GridState _chessStart() => ChessRules().initial(SeededRandom(1));
TavlaState _tavlaStart() => TavlaRules().initial(SeededRandom(1));

PlayContext _ctx(GeneratedLevel gl) => PlayContext(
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
      finish: (_) {},
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
    );

void main() {
  tearDown(() => ArBoard.debugSupported = null);

  test('crc32 bilinen değer', () {
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
  });

  test('satranç: 64 kare, 32 taş, gerçek boyut', () {
    final s = _chessStart();
    expect(s.cells.where((c) => c > 0).length, 32);
    final sc = ArScene.chess(s, title: 'Satranç');
    final (lo, hi) = sc.bounds();
    expect(hi[0] - lo[0], closeTo(0.36, 0.001));
    expect(hi[2] - lo[2], closeTo(0.36, 0.001));
    expect(lo[1], 0);
    expect(hi[1], inInclusiveRange(0.06, 0.08)); // şah en uzun taş
    // 5 renk: çerçeve, açık/koyu kare, beyaz/siyah taş.
    expect(sc.parts.length, 5);
    _checkGlb(sc);
    // Boş tahtada taş rengi yok.
    final empty = GridState(8, 8, List.filled(64, -1));
    expect(ArScene.chess(empty).parts.length, 3);
  });

  test('tavla: 24 nokta, 30 pul, kırık ve toplanan pullar', () {
    final s = _tavlaStart();
    final sc = ArScene.tavla(s);
    final one = ArScene('x').._checkerForTest();
    final per = one.parts.values.single.vertexCount;
    int verts(ArColor c) => sc.parts[c.key]?.vertexCount ?? 0;
    expect(verts(const ArColor(0.95, 0.93, 0.86)), 15 * per);
    expect(verts(const ArColor(0.42, 0.08, 0.10)), 15 * per);
    _checkGlb(sc);
    // Kırık ve toplanan pullar da çizilir.
    final t = s.copy();
    t.cells[23] -= 1;
    t.cells[TavlaRules.bar0] = 1;
    t.cells[0] += 1; // oyuncu 1'in bir pulu toplandı
    t.cells[TavlaRules.off1] = 1;
    final sc2 = ArScene.tavla(t);
    // Kırık beyaz pul çubukta (beyaz pul sayısı aynı), kırmızının biri toplandı.
    expect(sc2.parts[const ArColor(0.95, 0.93, 0.86).key]!.vertexCount, 15 * per);
    expect(sc2.parts[const ArColor(0.42, 0.08, 0.10).key]!.vertexCount, greaterThan(14 * per));
    final (lo, hi) = sc2.bounds();
    expect(hi[0] - lo[0], greaterThan(0.52)); // toplanan pullar tahtanın dışında
  });

  test('USDZ: ilk dosya USDA, veri 64 bayta hizalı, CRC doğru', () {
    final sc = ArScene.chess(_chessStart());
    final z = sc.toUsdz();
    final d = ByteData.sublistView(z);
    expect(d.getUint32(0, Endian.little), 0x04034B50);
    expect(d.getUint16(8, Endian.little), 0, reason: 'sıkıştırmasız');
    final size = d.getUint32(18, Endian.little);
    final nl = d.getUint16(26, Endian.little), el = d.getUint16(28, Endian.little);
    expect(utf8.decode(z.sublist(30, 30 + nl)), 'board.usda');
    final start = 30 + nl + el;
    expect(start % 64, 0);
    final usda = z.sublist(start, start + size);
    expect(crc32(usda), d.getUint32(14, Endian.little));
    final text = utf8.decode(usda);
    expect(text, startsWith('#usda 1.0'));
    expect('def Mesh'.allMatches(text).length, sc.parts.length);
    expect('UsdPreviewSurface'.allMatches(text).length, sc.parts.length);
    expect(text, contains('metersPerUnit = 1'));
    // Merkez dizin sonu kaydı.
    expect(d.getUint32(z.length - 22, Endian.little), 0x06054B50);
    expect(d.getUint16(z.length - 22 + 10, Endian.little), 1);
  });

  test('sayfa: dış kaynak yok, metinler kaçışlı, RTL', () {
    final p = arPage(title: 'Satranç <1>', lang: 'ar', texts: ArBoard.texts('ar'));
    expect(p, contains('dir="rtl"'));
    expect(p, contains('Satranç &lt;1&gt;'));
    expect(p, isNot(contains('http')));
    expect(p, contains("fetch('scene.glb')"));
    expect(p, contains('rel="ar" href="scene.usdz"'));
    expect(p, contains('immersive-ar'));
    final tr = arPage(title: 'T', lang: 'tr', texts: ArBoard.texts('tr'));
    expect(tr, contains('AR&#39;yi başlat'));
    expect('<script>'.allMatches(tr).length, 1);
  });

  test('33 dil metni', () {
    for (final l in [kArView, kArPlace, kArNoAr, kArStart, kArDrag, kArOpen]) {
      expect(l.length, 33);
      expect(l.every((x) => x.trim().isNotEmpty), isTrue);
    }
  });

  test('yerel sunucu: yalnız 127.0.0.1, anahtarlı yol, doğru türler', () async {
    // Widget test bağlaması HttpClient'ı sahteler (her istek 400); gerçek istemci.
    HttpOverrides.global = null;
    final sc = ArScene.chess(_chessStart());
    final glb = sc.toGlb();
    final srv = await ArServer.serve(page: arPage(title: 'T', lang: 'en', texts: ArBoard.texts('en')), glb: glb, usdz: sc.toUsdz);
    final c = HttpClient();
    try {
      expect(srv.url.host, '127.0.0.1');
      Future<(int, String?, List<int>)> get(Uri u) async {
        final res = await (await c.getUrl(u)).close();
        final b = await res.fold<List<int>>([], (a, x) => a..addAll(x));
        return (res.statusCode, res.headers.contentType?.mimeType, b);
      }

      final (s1, t1, _) = await get(srv.url);
      expect((s1, t1), (200, 'text/html'));
      final (s2, t2, b2) = await get(srv.url.resolve('scene.glb'));
      expect((s2, t2), (200, 'model/gltf-binary'));
      expect(b2, glb);
      final (s3, t3, b3) = await get(srv.url.resolve('scene.usdz'));
      expect((s3, t3), (200, 'model/vnd.usdz+zip'));
      expect(b3.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);
      final (s4, _, _) = await get(Uri.parse('http://127.0.0.1:${srv.port}/scene.glb'));
      expect(s4, 404, reason: 'anahtarsız yol');
      // Yeni sunucu eskisini kapatır.
      final old = srv.port;
      final srv2 = await ArServer.serve(page: 'x', glb: glb, usdz: sc.toUsdz);
      await expectLater(c.getUrl(Uri.parse('http://127.0.0.1:$old/')).then((r) => r.close()), throwsA(anything));
      await srv2.close();
    } finally {
      c.close(force: true);
      await srv.close();
    }
  });

  test('yalnız satranç ve tavla', () {
    expect(ArBoard.handles(ChessRules(), _chessStart()), isTrue);
    expect(ArBoard.handles(TavlaRules(), _tavlaStart()), isTrue);
    expect(ArBoard.scene(ChessRules(), _chessStart(), 'x'), isNotNull);
    expect(ArBoard.scene(TavlaRules(), _tavlaStart(), 'x'), isNotNull);
  });

  testWidgets('AR düğmesi yalnız destekleyen cihazda (satranç ve tavla)', (t) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    for (final (rules, skin) in [
      (MasaPresets.chess('t-satranc'), const ChessSkin()),
      (MasaPresets.tavla('t-tavla'), const TavlaSkin()),
    ]) {
      for (final ok in [false, true]) {
        ArBoard.debugSupported = ok;
        final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
        final gl = rules.build(planner.spec(3));
        await t.pumpWidget(MaterialApp(
          theme: ThemeData(extensions: const [StudioLook()]),
          home: Scaffold(body: SafeArea(child: BoardView(key: UniqueKey(), ctx: _ctx(gl), skin: skin))),
        ));
        await t.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const ValueKey('ar-board')), ok ? findsOneWidget : findsNothing, reason: '${rules.gameId} $ok');
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 3));
      }
    }
  });

  test('görüntü dosyaları (SHOTS_DIR)', () {
    if (_shots.isEmpty) return;
    final s = _chessStart();
    // Birkaç hamle oynanmış görünüm: e4, e5, Af3.
    final mid = s.copy();
    void mv(int from, int to) {
      mid.cells[to] = mid.cells[from];
      mid.cells[from] = -1;
    }

    mv(6 * 8 + 4, 4 * 8 + 4);
    mv(1 * 8 + 4, 3 * 8 + 4);
    mv(7 * 8 + 6, 5 * 8 + 5);
    final ts = _tavlaStart();
    for (final (name, sc) in [('satranc', ArScene.chess(mid, title: 'Satranç')), ('tavla', ArScene.tavla(ts, title: 'Tavla'))]) {
      for (final lang in ['tr', 'ar']) {
        final dir = Directory('$_shots/$name-$lang')..createSync(recursive: true);
        File('${dir.path}/index.html').writeAsStringSync(arPage(title: sc.title, lang: lang, texts: ArBoard.texts(lang)));
        File('${dir.path}/scene.glb').writeAsBytesSync(sc.toGlb());
        File('${dir.path}/scene.usdz').writeAsBytesSync(sc.toUsdz());
      }
    }
  });
}

extension on ArScene {
  void _checkerForTest() => ArScene.tavla(TavlaState(List.filled(28, 0)..[5] = 1, List.filled(8, 0), List.filled(31, 0))).parts.values
      .where((p) => p.color.key == const ArColor(0.95, 0.93, 0.86).key)
      .forEach((p) {
        final q = parts.putIfAbsent('c', () => ArPart(p.color));
        q.pos.addAll(p.pos);
        q.nrm.addAll(p.nrm);
        q.idx.addAll(p.idx);
      });
}
