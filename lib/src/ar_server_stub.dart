/// Web: yerel sunucu yoktur; AR düğmesi gizlenir.
library;

import 'dart:typed_data';

class ArServer {
  ArServer._();
  static bool get supported => false;
  static Future<ArServer> serve({required String page, required Uint8List glb, required Uint8List Function() usdz}) =>
      throw UnsupportedError('ar');
  Uri get url => Uri();
  int get port => 0;
  Future<void> close() async {}
}
