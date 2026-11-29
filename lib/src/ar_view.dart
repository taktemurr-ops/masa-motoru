/// AR masa düğmesi ve açılışı (pilot): Satranç ve Tavla. Destekleyen
/// cihazlarda görünür (iOS: AR Quick Look; Android: ARCore'lu cihazda
/// Chrome WebXR — Google Play AR hizmetleri ve Chrome kurulu olmalı). Web,
/// masaüstü ve televizyonda gizlidir. Yerel SDK eklenmez: tahta konumundan
/// GLB/USDZ dosyası üretilir, sistemin görüntüleyicisi açar.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:studio_core/app/tv.dart';
import 'package:studio_core/core/strings.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ar_board.dart';
import 'ar_page.dart';
import 'ar_server_stub.dart' if (dart.library.io) 'ar_server_io.dart';
import 'board_game.dart';
import 'chess.dart';
import 'grid_state.dart';
import 'tavla.dart';

// Metinler: [tr, en, de, es, fr, ar, fa, he, ur, ru, uk, pl, cs, ro, hu, el,
// it, pt, nl, sv, da, nb, fi, ja, ko, zh, hi, bn, id, ms, th, vi, fil].
// ignore_for_file: lines_longer_than_80_chars
const kArView = ['Masada gör (AR)', 'View on your table (AR)', 'Auf dem Tisch ansehen (AR)', 'Ver en tu mesa (RA)', 'Voir sur ta table (RA)', 'اعرضها على طاولتك (الواقع المعزز)', 'روی میزت ببین (AR)', 'צפו על השולחן (AR)', 'اپنی میز پر دیکھیں (AR)', 'Посмотреть на столе (AR)', 'Переглянути на столі (AR)', 'Zobacz na stole (AR)', 'Zobrazit na stole (AR)', 'Vezi pe masă (AR)', 'Nézd meg az asztalon (AR)', 'Δες το στο τραπέζι (AR)', 'Guarda sul tavolo (AR)', 'Ver na sua mesa (RA)', 'Bekijk op je tafel (AR)', 'Se på bordet (AR)', 'Se på bordet (AR)', 'Se på bordet (AR)', 'Katso pöydälläsi (AR)', 'テーブルに置いて見る（AR）', '테이블 위에서 보기(AR)', '在桌面上查看（AR）', 'अपनी मेज़ पर देखें (AR)', 'আপনার টেবিলে দেখুন (AR)', 'Lihat di mejamu (AR)', 'Lihat di meja anda (AR)', 'ดูบนโต๊ะของคุณ (AR)', 'Xem trên bàn của bạn (AR)', 'Tingnan sa mesa mo (AR)'];
const kArPlace = ['Kamerayı düz bir masaya tut, tahtayı koymak için dokun.', 'Point the camera at a flat table and tap to place the board.', 'Richte die Kamera auf einen flachen Tisch und tippe, um das Brett abzulegen.', 'Apunta la cámara a una mesa plana y toca para colocar el tablero.', 'Vise une table plane avec la caméra et touche pour poser le plateau.', 'وجّه الكاميرا إلى طاولة مستوية واضغط لوضع اللوحة.', 'دوربین را به یک میز صاف بگیر و برای گذاشتن صفحه ضربه بزن.', 'כוונו את המצלמה לשולחן ישר והקישו כדי להניח את הלוח.', 'کیمرہ ہموار میز کی طرف کریں اور بورڈ رکھنے کے لیے ٹیپ کریں۔', 'Наведи камеру на ровный стол и коснись, чтобы поставить доску.', 'Наведи камеру на рівний стіл і торкнись, щоб поставити дошку.', 'Skieruj aparat na płaski stół i dotknij, aby postawić planszę.', 'Namiř fotoaparát na rovný stůl a klepnutím polož desku.', 'Îndreaptă camera spre o masă plană și atinge pentru a așeza tabla.', 'Irányítsd a kamerát egy sík asztalra, és koppints a tábla lerakásához.', 'Στόχευσε την κάμερα σε επίπεδο τραπέζι και πάτησε για να βάλεις το ταμπλό.', 'Inquadra un tavolo piano e tocca per posare la scacchiera.', 'Aponte a câmera para uma mesa plana e toque para colocar o tabuleiro.', 'Richt de camera op een vlakke tafel en tik om het bord neer te zetten.', 'Rikta kameran mot ett plant bord och tryck för att placera brädet.', 'Ret kameraet mod et fladt bord, og tryk for at placere brættet.', 'Rett kameraet mot et flatt bord og trykk for å plassere brettet.', 'Suuntaa kamera tasaiselle pöydälle ja aseta lauta napauttamalla.', 'カメラを平らなテーブルに向け、タップして盤を置きます。', '카메라를 평평한 테이블에 비추고 탭해서 판을 놓으세요.', '将相机对准平整的桌面，点按放置棋盘。', 'कैमरा समतल मेज़ की ओर करें और बोर्ड रखने के लिए टैप करें।', 'ক্যামেরা সমতল টেবিলের দিকে ধরুন এবং বোর্ড রাখতে ট্যাপ করুন।', 'Arahkan kamera ke meja datar lalu ketuk untuk menaruh papan.', 'Halakan kamera ke meja rata dan ketik untuk meletakkan papan.', 'หันกล้องไปที่โต๊ะเรียบแล้วแตะเพื่อวางกระดาน', 'Hướng camera vào mặt bàn phẳng và chạm để đặt bàn cờ.', 'Itutok ang camera sa patag na mesa at i-tap para ilagay ang board.'];
const kArNoAr = ['Bu cihaz AR desteklemiyor; 3B görünüm gösteriliyor.', 'This device does not support AR; showing a 3D view.', 'Dieses Gerät unterstützt kein AR; 3D-Ansicht wird gezeigt.', 'Este dispositivo no admite RA; se muestra una vista 3D.', 'Cet appareil ne prend pas en charge la RA ; vue 3D affichée.', 'هذا الجهاز لا يدعم الواقع المعزز؛ يُعرض منظر ثلاثي الأبعاد.', 'این دستگاه از AR پشتیبانی نمی‌کند؛ نمای سه‌بعدی نشان داده می‌شود.', 'המכשיר לא תומך ב-AR; מוצגת תצוגת תלת-ממד.', 'یہ ڈیوائس AR کو سپورٹ نہیں کرتی؛ 3D منظر دکھایا جا رہا ہے۔', 'Устройство не поддерживает AR; показан 3D-вид.', 'Пристрій не підтримує AR; показано 3D-вигляд.', 'To urządzenie nie obsługuje AR; pokazujemy widok 3D.', 'Toto zařízení nepodporuje AR; zobrazuje se 3D pohled.', 'Dispozitivul nu acceptă AR; se afișează o vedere 3D.', 'Ez az eszköz nem támogatja az AR-t; 3D nézet látható.', 'Η συσκευή δεν υποστηρίζει AR· εμφανίζεται τρισδιάστατη προβολή.', 'Il dispositivo non supporta la RA; viene mostrata una vista 3D.', 'Este aparelho não é compatível com RA; mostrando vista 3D.', 'Dit apparaat ondersteunt geen AR; 3D-weergave wordt getoond.', 'Enheten stöder inte AR; en 3D-vy visas.', 'Enheden understøtter ikke AR; viser 3D-visning.', 'Enheten støtter ikke AR; viser 3D-visning.', 'Laite ei tue AR:ää; näytetään 3D-näkymä.', 'この端末はARに対応していません。3D表示にします。', '이 기기는 AR을 지원하지 않아 3D 보기로 표시합니다.', '此设备不支持 AR，正在显示 3D 视图。', 'यह डिवाइस AR सपोर्ट नहीं करता; 3D दृश्य दिखाया जा रहा है।', 'এই ডিভাইস AR সমর্থন করে না; 3D দৃশ্য দেখানো হচ্ছে।', 'Perangkat ini tidak mendukung AR; menampilkan tampilan 3D.', 'Peranti ini tidak menyokong AR; paparan 3D ditunjukkan.', 'อุปกรณ์นี้ไม่รองรับ AR จึงแสดงมุมมอง 3 มิติ', 'Thiết bị không hỗ trợ AR; đang hiển thị chế độ 3D.', 'Hindi sinusuportahan ng device ang AR; 3D view ang ipinapakita.'];
const kArStart = ['AR\'yi başlat', 'Start AR', 'AR starten', 'Iniciar RA', 'Lancer la RA', 'ابدأ الواقع المعزز', 'شروع AR', 'התחלת AR', 'AR شروع کریں', 'Запустить AR', 'Запустити AR', 'Uruchom AR', 'Spustit AR', 'Pornește AR', 'AR indítása', 'Έναρξη AR', 'Avvia RA', 'Iniciar RA', 'AR starten', 'Starta AR', 'Start AR', 'Start AR', 'Käynnistä AR', 'ARを開始', 'AR 시작', '开始 AR', 'AR शुरू करें', 'AR শুরু করুন', 'Mulai AR', 'Mula AR', 'เริ่ม AR', 'Bắt đầu AR', 'Simulan ang AR'];
const kArDrag = ['Döndürmek için sürükle', 'Drag to turn', 'Zum Drehen ziehen', 'Arrastra para girar', 'Fais glisser pour tourner', 'اسحب للتدوير', 'برای چرخاندن بکش', 'גררו כדי לסובב', 'گھمانے کے لیے گھسیٹیں', 'Потяни, чтобы повернуть', 'Потягни, щоб повернути', 'Przeciągnij, aby obrócić', 'Tažením otočíš', 'Trage pentru a roti', 'Húzd a forgatáshoz', 'Σύρε για περιστροφή', 'Trascina per ruotare', 'Arraste para girar', 'Sleep om te draaien', 'Dra för att vrida', 'Træk for at dreje', 'Dra for å snu', 'Käännä vetämällä', 'ドラッグで回転', '드래그해서 돌리기', '拖动以旋转', 'घुमाने के लिए खींचें', 'ঘোরাতে টানুন', 'Seret untuk memutar', 'Seret untuk memutar', 'ลากเพื่อหมุน', 'Kéo để xoay', 'I-drag para paikutin'];
const kArOpen = ['AR\'de aç', 'Open in AR', 'In AR öffnen', 'Abrir en RA', 'Ouvrir en RA', 'افتح بالواقع المعزز', 'باز کردن در AR', 'פתיחה ב-AR', 'AR میں کھولیں', 'Открыть в AR', 'Відкрити в AR', 'Otwórz w AR', 'Otevřít v AR', 'Deschide în AR', 'Megnyitás AR-ben', 'Άνοιγμα σε AR', 'Apri in RA', 'Abrir em RA', 'Openen in AR', 'Öppna i AR', 'Åbn i AR', 'Åpne i AR', 'Avaa AR:ssä', 'ARで開く', 'AR로 열기', '在 AR 中打开', 'AR में खोलें', 'AR-এ খুলুন', 'Buka di AR', 'Buka dalam AR', 'เปิดใน AR', 'Mở trong AR', 'Buksan sa AR'];

class ArBoard {
  ArBoard._();

  static const MethodChannel _ch = MethodChannel('masa_motoru/ar');
  static bool? _android;

  /// Testler için: platform denetimini geçersiz kılar.
  @visibleForTesting
  static bool? debugSupported;

  /// Bu tahta için AR sahnesi kurulabilir mi (Satranç ve Tavla).
  static bool handles(BoardRules rules, BoardState s) =>
      (rules is ChessRules && s is GridState) || (rules is TavlaRules && s is TavlaState);

  /// Cihaz AR'yi destekliyor mu. Android'de eklenti ARCore (Google Play AR
  /// hizmetleri) ve Chrome kurulu mu diye bakar; yanıt yoksa gizli kalır.
  static Future<bool> supported() async {
    final d = debugSupported;
    if (d != null) return d;
    if (kIsWeb || !ArServer.supported || TvMode.isTv) return false;
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return true;
      case TargetPlatform.android:
        try {
          return _android ??= await _ch.invokeMethod<bool>('supported') ?? false;
        } catch (_) {
          return _android = false;
        }
      default:
        return false;
    }
  }

  /// Tahtanın o anki konumundan sahne.
  static ArScene? scene(BoardRules rules, BoardState s, String title) {
    if (rules is TavlaRules && s is TavlaState) return ArScene.tavla(s, title: title);
    if (rules is ChessRules && s is GridState) return ArScene.chess(s, title: title);
    return null;
  }

  static Map<String, String> texts(String lang) => {
        'place': Strings.pick(kArPlace, lang),
        'noar': Strings.pick(kArNoAr, lang),
        'start': Strings.pick(kArStart, lang),
        'drag': Strings.pick(kArDrag, lang),
        'open': Strings.pick(kArOpen, lang),
      };

  /// Sayfayı yerelde sunar ve açar: iOS'ta uygulama içi Safari (AR Quick
  /// Look), Android'de Chrome (WebXR). Açılamazsa false.
  static Future<bool> open(ArScene scene, String lang) async {
    final srv = await ArServer.serve(
      page: arPage(title: scene.title, lang: lang, texts: texts(lang)),
      glb: scene.toGlb(),
      usdz: scene.toUsdz,
    );
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    try {
      return await launchUrl(srv.url, mode: ios ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
