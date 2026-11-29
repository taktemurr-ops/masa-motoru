/// AR sayfasını yalnız bu cihazda (127.0.0.1) sunar: sayfa, scene.glb,
/// scene.usdz. Adres rastgele bir yol anahtarı içerir; ağdan erişilemez.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

class ArServer {
  final HttpServer _http;
  final String token;
  final String page;
  final Uint8List glb;
  final Uint8List Function() _usdz;
  Uint8List? _usdzCache;
  Timer? _idle;

  ArServer._(this._http, this.token, this.page, this.glb, this._usdz);

  static ArServer? _current;

  static bool get supported => true;

  /// Bir önceki sunucuyu kapatıp yenisini açar; 15 dakika sonra kendiliğinden kapanır.
  static Future<ArServer> serve({required String page, required Uint8List glb, required Uint8List Function() usdz}) async {
    await _current?.close();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final r = math.Random.secure();
    final token = List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join();
    final s = ArServer._(http, token, page, glb, usdz);
    http.listen(s._handle, onError: (Object _) {});
    s._idle = Timer(const Duration(minutes: 15), s.close);
    return _current = s;
  }

  Uri get url => Uri.parse('http://127.0.0.1:${_http.port}/$token/');
  int get port => _http.port;

  Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    try {
      res.headers.set('Cache-Control', 'no-store');
      final path = r.uri.path;
      final pre = '/$token/';
      if (r.method != 'GET' || !path.startsWith(pre)) {
        res.statusCode = HttpStatus.notFound;
      } else {
        switch (path.substring(pre.length)) {
          case '':
          case 'index.html':
            res.headers.contentType = ContentType.html;
            res.headers.set('Content-Security-Policy',
                "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src 'self' data:");
            res.write(page);
          case 'scene.glb':
            res.headers.contentType = ContentType('model', 'gltf-binary');
            res.add(glb);
          case 'scene.usdz':
            res.headers.contentType = ContentType('model', 'vnd.usdz+zip');
            res.add(_usdzCache ??= _usdz());
          default:
            res.statusCode = HttpStatus.notFound;
        }
      }
      await res.close();
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    _idle?.cancel();
    if (identical(_current, this)) _current = null;
    await _http.close(force: true);
  }
}
