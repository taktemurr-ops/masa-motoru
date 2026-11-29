/// AR masa (pilot): Satranç ve Tavla tahtasının o anki konumundan basit bir
/// 3B sahne üretir ve iki biçimde yazar:
///  * glTF 2.0 ikili (GLB): Android'de Chrome WebXR sayfası (ar_page.dart) okur.
///  * USDZ (USDA + UsdPreviewSurface): iOS'ta AR Quick Look açar.
/// Ölçüler metredir (gerçek boyutlu tahta, ~36 cm), Y yukarı. Yerel SDK yoktur:
/// AR işini sistemin kendi görüntüleyicisi yapar, uygulamaya yalnız bu dosya
/// üreticisi eklenir.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'chess.dart';
import 'grid_state.dart';
import 'tavla.dart';

/// Renk (0..1).
class ArColor {
  final double r, g, b;
  const ArColor(this.r, this.g, this.b);
  String get key => '${(r * 255).round()},${(g * 255).round()},${(b * 255).round()}';
}

/// Aynı renkteki üçgenler.
class ArPart {
  final ArColor color;
  final List<double> pos = [], nrm = [];
  final List<int> idx = [];
  ArPart(this.color);
  int get vertexCount => pos.length ~/ 3;
}

/// Basit sahne kurucu: kutu, döner yüzey (satranç taşı, pul) ve düz üçgen.
class ArScene {
  final Map<String, ArPart> parts = {};
  final String title;
  ArScene(this.title);

  ArPart _part(ArColor c) => parts.putIfAbsent(c.key, () => ArPart(c));

  int get triangleCount => parts.values.fold(0, (a, p) => a + p.idx.length ~/ 3);

  void _quad(ArPart p, List<double> a, List<double> b, List<double> c, List<double> d, List<double> n) {
    final base = p.vertexCount;
    for (final v in [a, b, c, d]) {
      p.pos.addAll(v);
      p.nrm.addAll(n);
    }
    p.idx.addAll([base, base + 1, base + 2, base, base + 2, base + 3]);
  }

  /// Eksenlere hizalı kutu: merkez (x, z), alt y0, boyutlar.
  void box(double x, double y0, double z, double sx, double sy, double sz, ArColor c) {
    final p = _part(c);
    final x0 = x - sx / 2, x1 = x + sx / 2, y1 = y0 + sy, z0 = z - sz / 2, z1 = z + sz / 2;
    _quad(p, [x0, y1, z1], [x1, y1, z1], [x1, y1, z0], [x0, y1, z0], [0, 1, 0]); // üst
    _quad(p, [x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1], [0, -1, 0]); // alt
    _quad(p, [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1], [0, 0, 1]); // ön
    _quad(p, [x1, y0, z0], [x0, y0, z0], [x0, y1, z0], [x1, y1, z0], [0, 0, -1]); // arka
    _quad(p, [x1, y0, z1], [x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [1, 0, 0]); // sağ
    _quad(p, [x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0], [-1, 0, 0]); // sol
  }

  /// Döner yüzey: [profile] (yarıçap, yükseklik) noktaları alttan üste; düz gölge.
  void lathe(double x, double y0, double z, List<(double, double)> profile, ArColor c, {int seg = 14}) {
    final p = _part(c);
    for (var i = 0; i + 1 < profile.length; i++) {
      final (r0, h0) = profile[i];
      final (r1, h1) = profile[i + 1];
      final dr = r1 - r0, dh = h1 - h0;
      final len = math.sqrt(dr * dr + dh * dh);
      if (len == 0) continue;
      final nr = dh / len, ny = -dr / len;
      for (var s = 0; s < seg; s++) {
        final a0 = 2 * math.pi * s / seg, a1 = 2 * math.pi * (s + 1) / seg;
        final am = (a0 + a1) / 2;
        final n = [nr * math.cos(am), ny, nr * math.sin(am)];
        List<double> v(double r, double h, double a) => [x + r * math.cos(a), y0 + h, z + r * math.sin(a)];
        _quad(p, v(r0, h0, a1), v(r0, h0, a0), v(r1, h1, a0), v(r1, h1, a1), n);
      }
    }
  }

  /// Yukarı bakan düz üçgen (tavla noktaları).
  void flatTri(List<double> a, List<double> b, List<double> c, ArColor col) {
    final p = _part(col);
    final base = p.vertexCount;
    for (final v in [a, b, c]) {
      p.pos.addAll(v);
      p.nrm.addAll(const [0, 1, 0]);
    }
    // Saat yönünün tersine (yukarıdan bakınca) sıralı.
    final cross = (b[0] - a[0]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[0] - a[0]);
    p.idx.addAll(cross <= 0 ? [base, base + 1, base + 2] : [base, base + 2, base + 1]);
  }

  /// Sınır kutusu (min, max).
  (List<double>, List<double>) bounds() {
    final lo = [double.infinity, double.infinity, double.infinity];
    final hi = [-double.infinity, -double.infinity, -double.infinity];
    for (final p in parts.values) {
      for (var i = 0; i < p.pos.length; i++) {
        lo[i % 3] = math.min(lo[i % 3], p.pos[i]);
        hi[i % 3] = math.max(hi[i % 3], p.pos[i]);
      }
    }
    return (lo, hi);
  }

  // ------------------------------------------------------------- Satranç

  static const _light = ArColor(0.93, 0.85, 0.70), _dark = ArColor(0.55, 0.36, 0.22), _frame = ArColor(0.30, 0.18, 0.10);
  static const _white = ArColor(0.96, 0.94, 0.88), _black = ArColor(0.13, 0.13, 0.15);

  /// Satranç (ve 5×5/6×6 çeşitleri) konumu: hücre -1 boş, 1..6 beyaz, 9..14 siyah.
  static ArScene chess(GridState s, {String title = ''}) {
    final sc = ArScene(title);
    final n = math.max(s.cols, s.rows);
    final sq = 0.32 / n;
    final w = sq * s.cols, d = sq * s.rows;
    const top = 0.018;
    sc.box(0, 0, 0, w + 0.04, top, d + 0.04, _frame);
    for (var r = 0; r < s.rows; r++) {
      for (var c = 0; c < s.cols; c++) {
        final x = (c - (s.cols - 1) / 2) * sq, z = (r - (s.rows - 1) / 2) * sq;
        sc.box(x, top, z, sq, 0.002, sq, (r + c).isEven ? _light : _dark);
        final v = s.at(c, r);
        if (v <= 0) continue;
        final black = v >= 8;
        sc._piece(v & 7, x, top + 0.002, z, sq / 0.04, black ? _black : _white, black);
      }
    }
    return sc;
  }

  void _piece(int type, double x, double y, double z, double k, ArColor c, bool black) {
    List<(double, double)> prof(List<(double, double)> top) =>
        [(0.014 * k, 0.0), (0.014 * k, 0.004 * k), (0.011 * k, 0.006 * k), for (final (r, h) in top) (r * k, h * k)];
    switch (type) {
      case cP:
        lathe(x, y, z, prof([(0.006, 0.012), (0.0045, 0.018), (0.0075, 0.022), (0.0075, 0.027), (0.004, 0.031), (0, 0.032)]), c);
      case cR:
        lathe(x, y, z, prof([(0.009, 0.008), (0.008, 0.026), (0.0105, 0.028), (0.0105, 0.036), (0, 0.036)]), c);
      case cB:
        lathe(x, y, z, prof([(0.007, 0.012), (0.005, 0.026), (0.008, 0.03), (0.006, 0.038), (0.002, 0.042), (0, 0.043)]), c);
      case cN:
        lathe(x, y, z, prof([(0.009, 0.012), (0.008, 0.018), (0, 0.018)]), c);
        // Baş: rakibe bakan kutular (siyah için -z yönü).
        final f = black ? 1.0 : -1.0;
        box(x, y + 0.018 * k, z, 0.009 * k, 0.018 * k, 0.012 * k, c);
        box(x, y + 0.026 * k, z + f * 0.006 * k, 0.008 * k, 0.008 * k, 0.014 * k, c);
        box(x, y + 0.034 * k, z - f * 0.002 * k, 0.006 * k, 0.005 * k, 0.004 * k, c);
      case cQ:
        lathe(x, y, z, prof([(0.007, 0.014), (0.005, 0.032), (0.009, 0.038), (0.006, 0.043), (0.003, 0.046), (0, 0.047)]), c);
      case cK:
        lathe(x, y, z, prof([(0.0075, 0.014), (0.0055, 0.034), (0.009, 0.04), (0.006, 0.045), (0, 0.046)]), c);
        box(x, y + 0.046 * k, z, 0.0025 * k, 0.010 * k, 0.0025 * k, c);
        box(x, y + 0.050 * k, z, 0.008 * k, 0.0025 * k, 0.0025 * k, c);
    }
  }

  // --------------------------------------------------------------- Tavla

  static const _wood = ArColor(0.36, 0.22, 0.12), _felt = ArColor(0.86, 0.76, 0.58);
  static const _ptA = ArColor(0.62, 0.20, 0.14), _ptB = ArColor(0.20, 0.34, 0.28);
  static const _pul0 = ArColor(0.95, 0.93, 0.86), _pul1 = ArColor(0.42, 0.08, 0.10);

  /// Tavla konumu: hücre 0..23 noktalar (artı: oyuncu 0, eksi: oyuncu 1),
  /// 24/25 kırık, 26/27 toplanan pullar. Oyuncu 0'ın evi (0..5) sağ altta.
  static ArScene tavla(TavlaState s, {String title = ''}) {
    final sc = ArScene(title);
    const halfW = 0.24, bar = 0.015, edge = 0.18, ptLen = 0.15, base = 0.015;
    const w = (halfW - bar) / 6;
    sc.box(0, 0, 0, 2 * halfW + 0.04, base, 2 * edge + 0.04, _wood);
    sc.box(-(halfW + bar) / 2, base, 0, halfW - bar, 0.002, 2 * edge, _felt);
    sc.box((halfW + bar) / 2, base, 0, halfW - bar, 0.002, 2 * edge, _felt);
    sc.box(0, base, 0, 2 * bar, 0.008, 2 * edge, _wood);
    const y = base + 0.0022;
    for (var i = 0; i < 24; i++) {
      final (x, bottom) = _pointX(i, halfW, bar, w);
      final z0 = bottom ? edge : -edge, z1 = bottom ? edge - ptLen : -edge + ptLen;
      sc.flatTri([x - w / 2 + 0.002, y, z0], [x + w / 2 - 0.002, y, z0], [x, y, z1], i.isEven ? _ptA : _ptB);
      final v = s.cells[i];
      if (v == 0) continue;
      final col = v > 0 ? _pul0 : _pul1;
      for (var k = 0; k < v.abs(); k++) {
        final layer = k ~/ 5, pos = k % 5;
        final zz = bottom ? edge - 0.016 - pos * 0.032 : -edge + 0.016 + pos * 0.032;
        sc._checker(x, y + layer * 0.007, zz, col);
      }
    }
    // Kırık pullar: çubuğun üstünde, kendi tarafında üst üste.
    for (final (cell, col, sign) in [(TavlaRules.bar0, _pul0, 1.0), (TavlaRules.bar1, _pul1, -1.0)]) {
      for (var k = 0; k < s.cells[cell]; k++) {
        sc._checker(0, base + 0.008 + k * 0.007, sign * 0.05, col);
      }
    }
    // Toplanan pullar: tahtanın sağında ince diskler.
    for (final (cell, col, sign) in [(TavlaRules.off0, _pul0, 1.0), (TavlaRules.off1, _pul1, -1.0)]) {
      for (var k = 0; k < s.cells[cell]; k++) {
        sc.lathe(halfW + 0.045, 0.0 + k * 0.0035, sign * 0.12, const [(0.016, 0.0), (0.016, 0.0035), (0.0, 0.0035)], col);
      }
    }
    return sc;
  }

  /// Noktanın x konumu ve alt yarıda mı (0..11 alt, 0 sağda; 12..23 üst, 12 solda).
  static (double, bool) _pointX(int i, double halfW, double bar, double w) {
    if (i < 12) {
      final k = i;
      return (k < 6 ? halfW - (k + 0.5) * w : -bar - (k - 6 + 0.5) * w, true);
    }
    final j = i - 12;
    return (j < 6 ? -halfW + (j + 0.5) * w : bar + (j - 6 + 0.5) * w, false);
  }

  void _checker(double x, double y, double z, ArColor c) =>
      lathe(x, y, z, const [(0.0155, 0.0), (0.0160, 0.001), (0.0160, 0.006), (0.0130, 0.007), (0.0, 0.007)], c, seg: 16);

  // ---------------------------------------------------------------- GLB

  /// glTF 2.0 ikili: her renk bir malzeme ve bir parça (primitive).
  Uint8List toGlb() {
    final bin = BytesBuilder();
    final views = <Map<String, Object>>[], accessors = <Map<String, Object>>[], prims = <Map<String, Object>>[];
    final materials = <Map<String, Object>>[];
    void pad4() {
      while (bin.length % 4 != 0) {
        bin.addByte(0);
      }
    }

    int view(Uint8List data, int target) {
      pad4();
      views.add({'buffer': 0, 'byteOffset': bin.length, 'byteLength': data.length, 'target': target});
      bin.add(data);
      return views.length - 1;
    }

    for (final p in parts.values) {
      if (p.idx.isEmpty) continue;
      final pos = Float32List.fromList(p.pos), nrm = Float32List.fromList(p.nrm);
      final lo = [double.infinity, double.infinity, double.infinity], hi = [-double.infinity, -double.infinity, -double.infinity];
      for (var i = 0; i < pos.length; i++) {
        lo[i % 3] = math.min(lo[i % 3], pos[i]);
        hi[i % 3] = math.max(hi[i % 3], pos[i]);
      }
      final small = p.vertexCount < 65536;
      final idx = small ? Uint16List.fromList(p.idx).buffer.asUint8List() : Uint32List.fromList(p.idx).buffer.asUint8List();
      final vp = view(pos.buffer.asUint8List(), 34962), vn = view(nrm.buffer.asUint8List(), 34962), vi = view(idx, 34963);
      accessors.add({'bufferView': vp, 'componentType': 5126, 'count': p.vertexCount, 'type': 'VEC3', 'min': lo, 'max': hi});
      accessors.add({'bufferView': vn, 'componentType': 5126, 'count': p.vertexCount, 'type': 'VEC3'});
      accessors.add({'bufferView': vi, 'componentType': small ? 5123 : 5125, 'count': p.idx.length, 'type': 'SCALAR'});
      materials.add({
        'pbrMetallicRoughness': {
          'baseColorFactor': [p.color.r, p.color.g, p.color.b, 1.0],
          'metallicFactor': 0.0,
          'roughnessFactor': 0.75,
        },
      });
      final a = accessors.length;
      prims.add({
        'attributes': {'POSITION': a - 3, 'NORMAL': a - 2},
        'indices': a - 1,
        'material': materials.length - 1,
      });
    }
    pad4();
    final binData = bin.takeBytes();
    final json = {
      'asset': {'version': '2.0', 'generator': 'masa-motoru'},
      'scene': 0,
      'scenes': [
        {
          'nodes': [0],
        },
      ],
      'nodes': [
        {'mesh': 0, 'name': title.isEmpty ? 'board' : title},
      ],
      'meshes': [
        {'primitives': prims},
      ],
      'materials': materials,
      'accessors': accessors,
      'bufferViews': views,
      'buffers': [
        {'byteLength': binData.length},
      ],
    };
    final js = utf8.encode(jsonEncode(json)).toList();
    while (js.length % 4 != 0) {
      js.add(0x20);
    }
    final total = 12 + 8 + js.length + 8 + binData.length;
    final out = ByteData(total);
    var o = 0;
    void u32(int v) {
      out.setUint32(o, v, Endian.little);
      o += 4;
    }

    u32(0x46546C67); // glTF
    u32(2);
    u32(total);
    u32(js.length);
    u32(0x4E4F534A); // JSON
    final bytes = out.buffer.asUint8List();
    bytes.setRange(o, o + js.length, js);
    o += js.length;
    u32(binData.length);
    u32(0x004E4942); // BIN
    bytes.setRange(o, o + binData.length, binData);
    return bytes;
  }

  // ---------------------------------------------------------------- USDZ

  static String _f(double v) {
    final s = v.toStringAsFixed(5);
    return s == '-0.00000' ? '0.00000' : s;
  }

  /// USDA metni: her renk bir Mesh ve bir UsdPreviewSurface malzemesi.
  String toUsda() {
    final b = StringBuffer()
      ..writeln('#usda 1.0')
      ..writeln('(')
      ..writeln('    defaultPrim = "Board"')
      ..writeln('    metersPerUnit = 1')
      ..writeln('    upAxis = "Y"')
      ..writeln(')')
      ..writeln()
      ..writeln('def Xform "Board" (')
      ..writeln('    assetInfo = {')
      ..writeln('        string name = "board"')
      ..writeln('    }')
      ..writeln('    kind = "component"')
      ..writeln(')')
      ..writeln('{')
      ..writeln('    def Scope "Materials"')
      ..writeln('    {');
    final list = parts.values.where((p) => p.idx.isNotEmpty).toList();
    for (var i = 0; i < list.length; i++) {
      final c = list[i].color;
      b
        ..writeln('        def Material "M$i"')
        ..writeln('        {')
        ..writeln('            token outputs:surface.connect = </Board/Materials/M$i/Surface.outputs:surface>')
        ..writeln('            def Shader "Surface"')
        ..writeln('            {')
        ..writeln('                uniform token info:id = "UsdPreviewSurface"')
        ..writeln('                color3f inputs:diffuseColor = (${_f(c.r)}, ${_f(c.g)}, ${_f(c.b)})')
        ..writeln('                float inputs:metallic = 0')
        ..writeln('                float inputs:roughness = 0.75')
        ..writeln('                token outputs:surface')
        ..writeln('            }')
        ..writeln('        }');
    }
    b.writeln('    }');
    for (var i = 0; i < list.length; i++) {
      final p = list[i];
      String vecs(List<double> v) => [for (var k = 0; k < v.length; k += 3) '(${_f(v[k])}, ${_f(v[k + 1])}, ${_f(v[k + 2])})'].join(', ');
      b
        ..writeln('    def Mesh "P$i" (')
        ..writeln('        prepend apiSchemas = ["MaterialBindingAPI"]')
        ..writeln('    )')
        ..writeln('    {')
        ..writeln('        uniform bool doubleSided = 0')
        ..writeln('        int[] faceVertexCounts = [${List.filled(p.idx.length ~/ 3, 3).join(', ')}]')
        ..writeln('        int[] faceVertexIndices = [${p.idx.join(', ')}]')
        ..writeln('        rel material:binding = </Board/Materials/M$i>')
        ..writeln('        normal3f[] normals = [${vecs(p.nrm)}] (')
        ..writeln('            interpolation = "vertex"')
        ..writeln('        )')
        ..writeln('        point3f[] points = [${vecs(p.pos)}]')
        ..writeln('        uniform token orientation = "rightHanded"')
        ..writeln('        uniform token subdivisionScheme = "none"')
        ..writeln('    }');
    }
    b.writeln('}');
    return b.toString();
  }

  /// USDZ: sıkıştırmasız ZIP, ilk dosya USDA, veri 64 bayta hizalı.
  Uint8List toUsdz() => storedZip({'board.usda': Uint8List.fromList(utf8.encode(toUsda()))}, align: 64);
}

// ------------------------------------------------------------------ ZIP

final Uint32List _crcTable = () {
  final t = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    t[n] = c;
  }
  return t;
}();

int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Sıkıştırmasız ZIP; her dosyanın verisi [align] bayta hizalanır (USDZ kuralı).
Uint8List storedZip(Map<String, Uint8List> files, {int align = 1}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  var count = 0;
  for (final e in files.entries) {
    final name = utf8.encode(e.key);
    final data = e.value;
    final crc = crc32(data);
    final offset = out.length;
    var extra = 0;
    if (align > 1) {
      final dataStart = offset + 30 + name.length;
      extra = (align - dataStart % align) % align;
      if (extra > 0 && extra < 4) extra += align; // ek alan en az 4 bayt (başlık + uzunluk)
    }
    u32(out, 0x04034B50);
    u16(out, 10);
    u16(out, 0);
    u16(out, 0); // stored
    u16(out, 0);
    u16(out, 0x21); // 1980-01-01
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, name.length);
    u16(out, extra);
    out.add(name);
    if (extra > 0) {
      u16(out, 0x1986); // yerel dolgu alanı
      u16(out, extra - 4);
      out.add(Uint8List(extra - 4));
    }
    out.add(data);
    u32(central, 0x02014B50);
    u16(central, 10);
    u16(central, 10);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, crc);
    u32(central, data.length);
    u32(central, data.length);
    u16(central, name.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(name);
    count++;
  }
  final cdOffset = out.length;
  final cd = central.takeBytes();
  out.add(cd);
  u32(out, 0x06054B50);
  u16(out, 0);
  u16(out, 0);
  u16(out, count);
  u16(out, count);
  u32(out, cd.length);
  u32(out, cdOffset);
  u16(out, 0);
  return out.takeBytes();
}
