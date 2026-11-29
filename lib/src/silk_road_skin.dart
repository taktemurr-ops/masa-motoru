import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studio_core/core/strings.dart';

import 'board_game.dart';
import 'board_view.dart';
import 'grid_state.dart';
import 'silk_road.dart';
import 'skins.dart';
import 'skins_dice.dart';

/// Şehir adları (33 dil, [Strings.languages] sırası).
const kSilkCityNames = <List<String>>[
  ['İstanbul', 'Istanbul', 'Istanbul', 'Estambul', 'Istanbul', 'إسطنبول', 'استانبول', 'איסטנבול', 'استنبول', 'Стамбул', 'Стамбул', 'Stambuł', 'Istanbul', 'Istanbul', 'Isztambul', 'Ιστανμπούλ', 'Istanbul', 'Istambul', 'Istanboel', 'Istanbul', 'Istanbul', 'Istanbul', 'Istanbul', 'イスタンブール', '이스탄불', '伊斯坦布尔', 'इस्तांबुल', 'ইস্তাম্বুল', 'Istanbul', 'Istanbul', 'อิสตันบูล', 'Istanbul', 'Istanbul'],
  ['Halep', 'Aleppo', 'Aleppo', 'Alepo', 'Alep', 'حلب', 'حلب', 'חלב', 'حلب', 'Алеппо', 'Алеппо', 'Aleppo', 'Aleppo', 'Alep', 'Aleppó', 'Χαλέπι', 'Aleppo', 'Alepo', 'Aleppo', 'Aleppo', 'Aleppo', 'Aleppo', 'Aleppo', 'アレッポ', '알레포', '阿勒颇', 'अलेप्पो', 'আলেপ্পো', 'Aleppo', 'Aleppo', 'อะเลปโป', 'Aleppo', 'Aleppo'],
  ['Bağdat', 'Baghdad', 'Bagdad', 'Bagdad', 'Bagdad', 'بغداد', 'بغداد', 'בגדד', 'بغداد', 'Багдад', 'Багдад', 'Bagdad', 'Bagdád', 'Bagdad', 'Bagdad', 'Βαγδάτη', 'Baghdad', 'Bagdá', 'Bagdad', 'Bagdad', 'Bagdad', 'Bagdad', 'Bagdad', 'バグダード', '바그다드', '巴格达', 'बग़दाद', 'বাগদাদ', 'Bagdad', 'Baghdad', 'แบกแดด', 'Baghdad', 'Baghdad'],
  ['Tebriz', 'Tabriz', 'Täbris', 'Tabriz', 'Tabriz', 'تبريز', 'تبریز', 'טבריז', 'تبریز', 'Тебриз', 'Тебриз', 'Tebriz', 'Tabríz', 'Tabriz', 'Tebriz', 'Ταμπρίζ', 'Tabriz', 'Tabriz', 'Tabriz', 'Tabriz', 'Tabriz', 'Tabriz', 'Tabriz', 'タブリーズ', '타브리즈', '大不里士', 'तबरेज़', 'তাবরিজ', 'Tabriz', 'Tabriz', 'ทาบรีซ', 'Tabriz', 'Tabriz'],
  ['Semerkant', 'Samarkand', 'Samarkand', 'Samarcanda', 'Samarcande', 'سمرقند', 'سمرقند', 'סמרקנד', 'سمرقند', 'Самарканд', 'Самарканд', 'Samarkanda', 'Samarkand', 'Samarkand', 'Szamarkand', 'Σαμαρκάνδη', 'Samarcanda', 'Samarcanda', 'Samarkand', 'Samarkand', 'Samarkand', 'Samarkand', 'Samarkand', 'サマルカンド', '사마르칸트', '撒马尔罕', 'समरकंद', 'সমরকন্দ', 'Samarkand', 'Samarkand', 'ซามาร์คันด์', 'Samarkand', 'Samarkand'],
  ['Kaşgar', 'Kashgar', 'Kaschgar', 'Kasgar', 'Kachgar', 'كاشغر', 'کاشغر', 'קשגר', 'کاشغر', 'Кашгар', 'Кашгар', 'Kaszgar', 'Kašgar', 'Kashgar', 'Kasgar', 'Κασγκάρ', 'Kashgar', 'Kashgar', 'Kashgar', 'Kashgar', 'Kashgar', 'Kashgar', 'Kashgar', 'カシュガル', '카슈가르', '喀什', 'काशगर', 'কাশগর', 'Kashgar', 'Kashgar', 'คัชการ์', 'Kashgar', 'Kashgar'],
  ['Dunhuang', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'دونهوانغ', 'دونهوانگ', 'דונחואנג', 'دونہوانگ', 'Дуньхуан', 'Дуньхуан', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'Ντουνχουάνγκ', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'Dunhuang', 'Dunhuang', '敦煌', '둔황', '敦煌', 'दुनहुआंग', 'দুনহুয়াং', 'Dunhuang', 'Dunhuang', 'ตุนหวง', 'Đôn Hoàng', 'Dunhuang'],
  ["Çang'an", "Chang'an", "Chang'an", "Chang'an", "Chang'an", 'تشانغآن', 'چانگ‌آن', "צ'אנג-אן", 'چانگ آن', 'Чанъань', "Чан'ань", "Chang'an", 'Čchang-an', "Chang'an", 'Csangan', "Τσανγκ'αν", "Chang'an", "Chang'an", "Chang'an", "Chang'an", "Chang'an", "Chang'an", "Chang'an", '長安', '장안', '长安', 'चांगआन', 'চাংআন', "Chang'an", "Chang'an", 'ฉางอัน', 'Trường An', "Chang'an"],
];

const kSilkBuy = ['Al', 'Buy', 'Kaufen', 'Comprar', 'Acheter', 'شراء', 'خرید', 'קנה', 'خریدیں', 'Купить', 'Купити', 'Kup', 'Koupit', 'Cumpără', 'Vesz', 'Αγορά', 'Compra', 'Comprar', 'Koop', 'Köp', 'Køb', 'Kjøp', 'Osta', '買う', '사기', '买入', 'ख़रीदें', 'কিনুন', 'Beli', 'Beli', 'ซื้อ', 'Mua', 'Bumili'];
const kSilkSell = ['Sat', 'Sell', 'Verkaufen', 'Vender', 'Vendre', 'بيع', 'فروش', 'מכור', 'بیچیں', 'Продать', 'Продати', 'Sprzedaj', 'Prodat', 'Vinde', 'Elad', 'Πώληση', 'Vendi', 'Vender', 'Verkoop', 'Sälj', 'Sælg', 'Selg', 'Myy', '売る', '팔기', '卖出', 'बेचें', 'বিক্রি', 'Jual', 'Jual', 'ขาย', 'Bán', 'Ibenta'];
const kSilkCamel = ['Deve', 'Camel', 'Kamel', 'Camello', 'Chameau', 'جمل', 'شتر', 'גמל', 'اونٹ', 'Верблюд', 'Верблюд', 'Wielbłąd', 'Velbloud', 'Cămilă', 'Teve', 'Καμήλα', 'Cammello', 'Camelo', 'Kameel', 'Kamel', 'Kamel', 'Kamel', 'Kameli', 'ラクダ', '낙타', '骆驼', 'ऊँट', 'উট', 'Unta', 'Unta', 'อูฐ', 'Lạc đà', 'Kamelyo'];

/// Yolun olayları: şenlik, bolluk, kum fırtınası, sakin yol.
const kSilkEvents = <List<String>>[
  ['Şenlik', 'Festival', 'Fest', 'Fiesta', 'Fête', 'مهرجان', 'جشن', 'חגיגה', 'میلہ', 'Праздник', 'Свято', 'Święto', 'Slavnost', 'Sărbătoare', 'Ünnep', 'Γιορτή', 'Festa', 'Festa', 'Feest', 'Fest', 'Fest', 'Fest', 'Juhla', '祭り', '축제', '节庆', 'मेला', 'মেলা', 'Pesta', 'Pesta', 'เทศกาล', 'Lễ hội', 'Pista'],
  ['Bolluk', 'Glut', 'Überfluss', 'Abundancia', 'Abondance', 'وفرة', 'فراوانی', 'שפע', 'فراوانی', 'Изобилие', 'Достаток', 'Nadmiar', 'Hojnost', 'Belșug', 'Bőség', 'Αφθονία', 'Abbondanza', 'Fartura', 'Overvloed', 'Överflöd', 'Overflod', 'Overflod', 'Runsaus', '豊作', '풍년', '丰收', 'भरमार', 'প্রাচুর্য', 'Melimpah', 'Lambakan', 'ล้นตลาด', 'Dư thừa', 'Kasaganaan'],
  ['Kum fırtınası', 'Sandstorm', 'Sandsturm', 'Tormenta de arena', 'Tempête de sable', 'عاصفة رملية', 'طوفان شن', 'סופת חול', 'ریت کا طوفان', 'Песчаная буря', 'Піщана буря', 'Burza piaskowa', 'Písečná bouře', 'Furtună de nisip', 'Homokvihar', 'Αμμοθύελλα', 'Tempesta di sabbia', 'Tempestade de areia', 'Zandstorm', 'Sandstorm', 'Sandstorm', 'Sandstorm', 'Hiekkamyrsky', '砂嵐', '모래폭풍', '沙尘暴', 'रेतीला तूफ़ान', 'বালুঝড়', 'Badai pasir', 'Ribut pasir', 'พายุทราย', 'Bão cát', 'Bagyong buhangin'],
  ['Sakin yol', 'Quiet road', 'Ruhige Straße', 'Camino tranquilo', 'Route calme', 'طريق هادئ', 'راه آرام', 'דרך שקטה', 'پرسکون راستہ', 'Спокойный путь', 'Спокійний шлях', 'Spokojna droga', 'Klidná cesta', 'Drum liniștit', 'Nyugodt út', 'Ήσυχος δρόμος', 'Strada tranquilla', 'Estrada calma', 'Rustige weg', 'Lugn väg', 'Rolig vej', 'Rolig vei', 'Rauhallinen tie', '穏やかな道', '평온한 길', '一路平安', 'शांत रास्ता', 'শান্ত পথ', 'Jalan tenang', 'Jalan tenang', 'ทางสงบ', 'Đường yên ả', 'Tahimik na daan'],
];

const _ink = Color(0xFF3B2A1A);
const _sand = Color(0xFFE9D3A6);
const _goodColors = [Color(0xFF8E44AD), Color(0xFFD35400), Color(0xFF2E8B57), Color(0xFF2C6FB7), Color(0xFFB03A2E), Color(0xFF1ABC9C)];

/// Şehirlerin harita üzerindeki yeri (harita dikdörtgeninin oranı).
const kSilkCityPos = <(double, double)>[
  (0.09, 0.30), (0.16, 0.66), (0.33, 0.82), (0.31, 0.40), (0.53, 0.44), (0.69, 0.68), (0.80, 0.28), (0.91, 0.64),
];

bool _rtl(String lang) => const {'ar', 'fa', 'he', 'ur'}.contains(lang);

void _text(Canvas c, String t, Offset center, double size, Color color, String lang,
    {FontWeight w = FontWeight.w700, double? maxW, Color? halo}) {
  // Tuvalde aile verilmezse yazı tipi platformdan; adlar verilirse cihazda
  // olmayan aile yok sayılır (görüntü testlerinde yüklenen yazı tipleri).
  final style = TextStyle(
      fontSize: size, color: color, fontWeight: w, height: 1.05, fontFamilyFallback: const ['Roboto', 'NotoArabic', 'NotoCJK']);
  final tp = TextPainter(
    text: TextSpan(text: t, style: style),
    textDirection: _rtl(lang) ? TextDirection.rtl : TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: maxW ?? double.infinity);
  final o = center - Offset(tp.width / 2, tp.height / 2);
  if (halo != null) {
    c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - size * 0.3, o.dy - size * 0.12, tp.width + size * 0.6, tp.height + size * 0.24), Radius.circular(size * 0.4)),
        Paint()..color = halo);
  }
  tp.paint(c, o);
}

/// Malın simgesi: ipek topu, baharat çuvalı, çay yaprağı, porselen vazo,
/// halı, cam kadeh.
void drawSilkGood(Canvas c, Offset o, double r, int g) {
  final col = _goodColors[g];
  final fill = Paint()..color = col;
  final line = Paint()
    ..color = Colors.white.withValues(alpha: 0.85)
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.0, r * 0.12);
  switch (g) {
    case 0: // ipek topu: yuvarlatılmış rulo ve dalga
      final rect = Rect.fromCenter(center: o, width: r * 1.8, height: r * 1.2);
      c.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(r * 0.5)), fill);
      final p = Path()..moveTo(rect.left + r * 0.2, o.dy);
      for (var k = 0; k < 4; k++) {
        p.quadraticBezierTo(rect.left + r * (0.4 + k * 0.4), o.dy - r * 0.3 * (k.isEven ? 1 : -1), rect.left + r * (0.6 + k * 0.4), o.dy);
      }
      c.drawPath(p, line);
    case 1: // çuval
      final p = Path()
        ..moveTo(o.dx - r * 0.35, o.dy - r * 0.8)
        ..lineTo(o.dx + r * 0.35, o.dy - r * 0.8)
        ..quadraticBezierTo(o.dx + r * 1.1, o.dy + r * 0.1, o.dx + r * 0.7, o.dy + r * 0.85)
        ..lineTo(o.dx - r * 0.7, o.dy + r * 0.85)
        ..quadraticBezierTo(o.dx - r * 1.1, o.dy + r * 0.1, o.dx - r * 0.35, o.dy - r * 0.8)
        ..close();
      c.drawPath(p, fill);
      c.drawLine(Offset(o.dx - r * 0.4, o.dy - r * 0.45), Offset(o.dx + r * 0.4, o.dy - r * 0.45), line);
    case 2: // yaprak
      final p = Path()
        ..moveTo(o.dx - r * 0.9, o.dy + r * 0.6)
        ..quadraticBezierTo(o.dx - r * 0.7, o.dy - r * 0.9, o.dx + r * 0.9, o.dy - r * 0.7)
        ..quadraticBezierTo(o.dx + r * 0.6, o.dy + r * 0.8, o.dx - r * 0.9, o.dy + r * 0.6)
        ..close();
      c.drawPath(p, fill);
      c.drawLine(Offset(o.dx - r * 0.7, o.dy + r * 0.45), Offset(o.dx + r * 0.6, o.dy - r * 0.5), line);
    case 3: // vazo
      final p = Path()
        ..moveTo(o.dx - r * 0.3, o.dy - r * 0.9)
        ..lineTo(o.dx + r * 0.3, o.dy - r * 0.9)
        ..quadraticBezierTo(o.dx + r * 0.2, o.dy - r * 0.5, o.dx + r * 0.7, o.dy)
        ..quadraticBezierTo(o.dx + r * 0.8, o.dy + r * 0.8, o.dx + r * 0.3, o.dy + r * 0.9)
        ..lineTo(o.dx - r * 0.3, o.dy + r * 0.9)
        ..quadraticBezierTo(o.dx - r * 0.8, o.dy + r * 0.8, o.dx - r * 0.7, o.dy)
        ..quadraticBezierTo(o.dx - r * 0.2, o.dy - r * 0.5, o.dx - r * 0.3, o.dy - r * 0.9)
        ..close();
      c.drawPath(p, Paint()..color = const Color(0xFFF4F6FA));
      c.drawPath(
          p,
          Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, r * 0.14));
      c.drawCircle(o.translate(0, r * 0.25), r * 0.28, fill);
    case 4: // halı: saçaklı dikdörtgen ve göbek
      final rect = Rect.fromCenter(center: o, width: r * 1.3, height: r * 1.8);
      c.drawRect(rect, fill);
      c.drawRect(rect.deflate(r * 0.18), line);
      final d = Path()
        ..moveTo(o.dx, o.dy - r * 0.45)
        ..lineTo(o.dx + r * 0.3, o.dy)
        ..lineTo(o.dx, o.dy + r * 0.45)
        ..lineTo(o.dx - r * 0.3, o.dy)
        ..close();
      c.drawPath(d, Paint()..color = const Color(0xFFF3C76B));
    default: // cam kadeh
      final p = Path()
        ..moveTo(o.dx - r * 0.6, o.dy - r * 0.85)
        ..lineTo(o.dx + r * 0.6, o.dy - r * 0.85)
        ..quadraticBezierTo(o.dx + r * 0.55, o.dy + r * 0.1, o.dx + r * 0.08, o.dy + r * 0.2)
        ..lineTo(o.dx + r * 0.08, o.dy + r * 0.7)
        ..lineTo(o.dx + r * 0.45, o.dy + r * 0.85)
        ..lineTo(o.dx - r * 0.45, o.dy + r * 0.85)
        ..lineTo(o.dx - r * 0.08, o.dy + r * 0.7)
        ..lineTo(o.dx - r * 0.08, o.dy + r * 0.2)
        ..quadraticBezierTo(o.dx - r * 0.55, o.dy + r * 0.1, o.dx - r * 0.6, o.dy - r * 0.85)
        ..close();
      c.drawPath(p, Paint()..color = col.withValues(alpha: 0.75));
      c.drawPath(
          p,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, r * 0.1));
  }
}

/// Oyuncunun kervanı: renkli deve silueti.
void drawCamel(Canvas c, Offset o, double r, Color col) {
  final shadow = Paint()..color = Colors.black.withValues(alpha: 0.25);
  c.drawOval(Rect.fromCenter(center: o.translate(0, r * 0.95), width: r * 1.9, height: r * 0.35), shadow);
  final body = Path()
    ..moveTo(o.dx - r * 0.9, o.dy + r * 0.2)
    ..quadraticBezierTo(o.dx - r * 0.8, o.dy - r * 0.35, o.dx - r * 0.45, o.dy - r * 0.15)
    ..quadraticBezierTo(o.dx - r * 0.25, o.dy - r * 0.75, o.dx + r * 0.05, o.dy - r * 0.2)
    ..quadraticBezierTo(o.dx + r * 0.3, o.dy - r * 0.2, o.dx + r * 0.5, o.dy - r * 0.15)
    ..lineTo(o.dx + r * 0.72, o.dy - r * 0.7)
    ..lineTo(o.dx + r * 1.0, o.dy - r * 0.72)
    ..lineTo(o.dx + r * 1.0, o.dy - r * 0.55)
    ..lineTo(o.dx + r * 0.82, o.dy - r * 0.5)
    ..lineTo(o.dx + r * 0.7, o.dy + r * 0.2)
    ..close();
  c.drawPath(body, Paint()..color = col);
  c.drawPath(
      body,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, r * 0.1));
  final leg = Paint()
    ..color = col
    ..strokeWidth = math.max(1.5, r * 0.16)
    ..strokeCap = StrokeCap.round;
  for (final x in [-0.7, -0.4, 0.3, 0.55]) {
    c.drawLine(Offset(o.dx + r * x, o.dy + r * 0.15), Offset(o.dx + r * x, o.dy + r * 0.9), leg);
  }
}

/// İpek Yolu: üstte kum rengi harita (yollar, şehirler, kervanlar), altta
/// sırası gelen tüccarın bulunduğu şehrin pazarı.
class SilkRoadSkin extends BoardSkin {
  const SilkRoadSkin();

  static const _mapH = 0.80, _stripH = 0.08, _panelH = 0.46;

  @override
  double aspect(BoardState s) => 1 / (_mapH + _stripH + _panelH);

  Offset _city(Size size, int i) {
    final (x, y) = kSilkCityPos[i];
    final w = size.width;
    return Offset(x * w, y * w * _mapH);
  }

  double _u(Size size) => size.width;

  Rect _panel(Size size) {
    final u = _u(size);
    return Rect.fromLTWH(0, u * (_mapH + _stripH), u, u * _panelH);
  }

  Rect _col(Size size, int g) {
    final p = _panel(size);
    final w = p.width / 6;
    return Rect.fromLTWH(p.left + g * w, p.top, w, p.height * 0.72);
  }

  Rect _buyRect(Size size, int g) {
    final r = _col(size, g);
    return Rect.fromLTWH(r.left + r.width * 0.06, r.top + r.height * 0.42, r.width * 0.88, r.height * 0.24);
  }

  Rect _sellRect(Size size, int g) {
    final r = _col(size, g);
    return Rect.fromLTWH(r.left + r.width * 0.06, r.top + r.height * 0.70, r.width * 0.88, r.height * 0.24);
  }

  Rect _camelRect(Size size) {
    final p = _panel(size);
    return Rect.fromLTWH(p.right - p.width * 0.36, p.top + p.height * 0.76, p.width * 0.34, p.height * 0.21);
  }

  @override
  void paint(Canvas c, Size size, BoardState st, BoardPaintInfo info) {
    final s = st as GridState;
    final rules = SilkRoadRules(s.vars[3]);
    final u = _u(size);
    final lang = info.lang;
    final li = Strings.languages.indexOf(lang).clamp(0, 32);
    String pick(List<String> l) => li < l.length ? l[li] : l[1];
    final over = rules.isOver(s);
    final me = s.turn;

    // Harita zemini: kum, vahalar ve dağlar.
    final map = Rect.fromLTWH(0, 0, u, u * _mapH);
    c.drawRRect(
        RRect.fromRectAndCorners(map, topLeft: const Radius.circular(12), topRight: const Radius.circular(12)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF2DFB4), _sand, Color(0xFFDDBF86)],
          ).createShader(map));
    final dune = Paint()
      ..color = const Color(0xFFC9A46A).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, u * 0.004);
    for (var k = 0; k < 7; k++) {
      final y = map.height * (0.12 + k * 0.13);
      final p = Path()..moveTo(0, y);
      for (var x = 0.0; x < 1; x += 0.1) {
        p.quadraticBezierTo((x + 0.05) * u, y - u * 0.015 * (k.isEven ? 1 : -1), (x + 0.1) * u, y);
      }
      c.drawPath(p, dune);
    }
    // Dağ sıraları (Zagros, Pamir, Tanrı Dağları) ve Hazar.
    final mount = Paint()..color = const Color(0xFFB08B5A).withValues(alpha: 0.55);
    for (final (x, y, w) in const [(0.42, 0.22, 0.05), (0.47, 0.18, 0.045), (0.6, 0.55, 0.05), (0.64, 0.5, 0.045), (0.71, 0.2, 0.04), (0.22, 0.52, 0.04)]) {
      final o = Offset(x * u, y * u * _mapH);
      c.drawPath(
          Path()
            ..moveTo(o.dx - w * u, o.dy + w * u * 0.7)
            ..lineTo(o.dx, o.dy - w * u * 0.6)
            ..lineTo(o.dx + w * u, o.dy + w * u * 0.7)
            ..close(),
          mount);
      c.drawPath(
          Path()
            ..moveTo(o.dx - w * u * 0.3, o.dy - w * u * 0.15)
            ..lineTo(o.dx, o.dy - w * u * 0.6)
            ..lineTo(o.dx + w * u * 0.3, o.dy - w * u * 0.15)
            ..close(),
          Paint()..color = Colors.white.withValues(alpha: 0.7));
    }
    c.drawOval(Rect.fromCenter(center: Offset(u * 0.42, u * _mapH * 0.07), width: u * 0.12, height: u * 0.06),
        Paint()..color = const Color(0xFF6FA8C7).withValues(alpha: 0.7));

    // Yollar: kervan izi (kesikli).
    final road = Paint()
      ..color = const Color(0xFF8A6239)
      ..strokeWidth = math.max(1.5, u * 0.007)
      ..strokeCap = StrokeCap.round;
    for (final (a, b) in SilkRoadRules.roads) {
      final pa = _city(size, a), pb = _city(size, b);
      const dashes = 12;
      for (var k = 0; k < dashes; k += 2) {
        c.drawLine(Offset.lerp(pa, pb, k / dashes)!, Offset.lerp(pa, pb, (k + 1) / dashes)!, road);
      }
    }

    // Sırası gelenin gidebileceği şehirler.
    final canGo = info.canAct && !over && s.vars[1] == 1;
    final here = rules.city(s, me);
    final rad = u * 0.045;
    for (var i = 0; i < SilkRoadRules.cities; i++) {
      final o = _city(size, i);
      if (canGo && SilkRoadRules.neighbours(here).contains(i)) {
        c.drawCircle(o, rad * 1.75, Paint()..color = kHighlight.withValues(alpha: 0.35));
        c.drawCircle(
            o,
            rad * 1.75,
            Paint()
              ..color = kHighlight
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(2.0, u * 0.006));
      }
      if (info.hintTo == i) drawHint(c, Rect.fromCircle(center: o, radius: rad * 1.6));
      if (s.last == i) c.drawCircle(o, rad * 1.35, Paint()..color = kHighlight.withValues(alpha: 0.6));
      // Şehir: doğuda kiremit çatı, batıda kubbe.
      c.drawCircle(o.translate(0, rad * 0.12), rad, Paint()..color = Colors.black.withValues(alpha: 0.25));
      c.drawCircle(o, rad, Paint()..color = const Color(0xFFF7EBD3));
      c.drawCircle(
          o,
          rad,
          Paint()
            ..color = _ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.2, u * 0.004));
      final roof = Paint()..color = i >= 5 ? const Color(0xFFB0413E) : const Color(0xFF2E7D8C);
      if (i >= 5) {
        c.drawPath(
            Path()
              ..moveTo(o.dx - rad * 0.8, o.dy - rad * 0.05)
              ..quadraticBezierTo(o.dx, o.dy - rad * 0.55, o.dx + rad * 0.8, o.dy - rad * 0.05)
              ..lineTo(o.dx + rad * 0.5, o.dy - rad * 0.25)
              ..lineTo(o.dx - rad * 0.5, o.dy - rad * 0.25)
              ..close(),
            roof);
      } else {
        c.drawArc(Rect.fromCircle(center: o.translate(0, rad * 0.05), radius: rad * 0.5), math.pi, math.pi, true, roof);
        c.drawLine(o.translate(0, -rad * 0.45), o.translate(0, -rad * 0.75), roof..strokeWidth = math.max(1.0, rad * 0.1));
      }
      c.drawRect(Rect.fromLTWH(o.dx - rad * 0.5, o.dy + rad * 0.05, rad, rad * 0.45), Paint()..color = const Color(0xFFD9B98A));
      // Şehrin ucuz malı (taban fiyatı 5 ya da altı).
      var k = 0;
      for (var g = 0; g < SilkRoadRules.goods; g++) {
        if (SilkRoadRules.base[i][g] <= 5) {
          drawSilkGood(c, o + Offset(rad * (1.15 + k * 0.85), -rad * 0.95), rad * 0.36, g);
          k++;
        }
      }
      final name = pick(kSilkCityNames[i]);
      final ny = o.dy + rad * 1.65;
      // Kenardaki şehirlerin adı tuvalden taşmasın.
      final nx = o.dx.clamp(u * 0.105, u * 0.895);
      _text(c, name, Offset(nx, ny), u * 0.03, _ink, lang, maxW: u * 0.19, halo: Colors.white.withValues(alpha: 0.55));
    }
    // Kervanlar.
    for (var p = 0; p < rules.n; p++) {
      final o = _city(size, rules.city(s, p));
      final off = Offset((p % 2 == 0 ? -1 : 1) * rad * (0.9 + (p ~/ 2) * 0.9), -rad * 1.75 + (p ~/ 2) * rad * 0.1);
      drawCamel(c, o + off, rad * 0.62, kPlayerColors[p]);
      if (info.colorBlind) drawMark(c, o + off, rad * 0.5, p);
      if (p == me && !over) {
        c.drawCircle(
            o + off,
            rad * 0.85,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1.5, u * 0.005));
      }
    }

    // Olay şeridi.
    final strip = Rect.fromLTWH(0, u * _mapH, u, u * _stripH);
    c.drawRect(strip, Paint()..color = const Color(0xFF5B3A1F));
    final ev = s.vars[4];
    final evText = pick(kSilkEvents[ev == 0 ? 3 : ev - 1]);
    final evCity = ev == 0 ? '' : ' · ${pick(kSilkCityNames[s.vars[5]])}';
    final ec = strip.center;
    _text(c, '$evText$evCity', ec.translate(-u * 0.05, 0), u * 0.034, const Color(0xFFFCEBC4), lang, maxW: u * 0.62);
    if (ev == 1 || ev == 2 || (ev == 3 && s.vars[_pbLost(s.turn)] > 0)) {
      drawSilkGood(c, Offset(strip.right - u * 0.14, ec.dy), u * 0.02, s.vars[6]);
      _text(c, ev == 1 ? '▲' : '▼', Offset(strip.right - u * 0.08, ec.dy), u * 0.034, ev == 1 ? const Color(0xFF8BE28B) : const Color(0xFFFF9C8A), lang);
    }

    // Pazar paneli: sırası gelen tüccarın şehri.
    final panel = _panel(size);
    c.drawRRect(
        RRect.fromRectAndCorners(panel, bottomLeft: const Radius.circular(12), bottomRight: const Radius.circular(12)),
        Paint()..color = const Color(0xFFFBF3E2));
    final canTrade = info.canAct && !over && s.vars[1] == 1 && s.vars[7] < SilkRoadRules.maxActions;
    final gold = rules.gold(s, me);
    final free = rules.camels(s, me) - rules.load(s, me);
    for (var g = 0; g < SilkRoadRules.goods; g++) {
      final col = _col(size, g);
      if (g.isOdd) c.drawRect(col, Paint()..color = const Color(0xFFF3E6CC));
      drawSilkGood(c, Offset(col.center.dx, col.top + col.height * 0.13), col.width * 0.17, g);
      final bp = rules.buyPrice(s, here, g), sp = rules.sellPrice(s, here, g);
      final baseP = SilkRoadRules.base[here][g];
      final trend = bp > baseP ? const Color(0xFFB03A2E) : (bp < baseP ? const Color(0xFF2E7D32) : _ink);
      _text(c, '$bp', Offset(col.center.dx, col.top + col.height * 0.31), u * 0.04, trend, lang, w: FontWeight.w900);
      final buyOk = canTrade && free > 0 && gold >= bp;
      final sellOk = canTrade && rules.cargo(s, me, g) > 0;
      _button(c, _buyRect(size, g), pick(kSilkBuy), buyOk, const Color(0xFF2E7D32), lang, u, hinted: info.hintTo == SilkRoadRules.buyCell + g);
      _button(c, _sellRect(size, g), '${pick(kSilkSell)} $sp', sellOk, const Color(0xFFB9770E), lang, u,
          hinted: info.hintTo == SilkRoadRules.sellCell + g);
      if (s.last == SilkRoadRules.buyCell + g) c.drawRRect(RRect.fromRectAndRadius(_buyRect(size, g), Radius.circular(u * 0.015)), Paint()..color = kHighlight.withValues(alpha: 0.35));
      if (s.last == SilkRoadRules.sellCell + g) c.drawRRect(RRect.fromRectAndRadius(_sellRect(size, g), Radius.circular(u * 0.015)), Paint()..color = kHighlight.withValues(alpha: 0.35));
    }
    // Alt satır: yük (mal başına), altın, deve.
    final rowY = panel.top + panel.height * 0.865;
    final cargoW = panel.width * 0.6;
    final cap = rules.camels(s, me);
    final slot = math.min(cargoW / SilkRoadRules.maxCamels, u * 0.07);
    var x = panel.left + u * 0.03;
    drawCamel(c, Offset(x + slot * 0.4, rowY), slot * 0.32, kPlayerColors[me]);
    x += slot * 0.95;
    var drawn = 0;
    for (var g = 0; g < SilkRoadRules.goods; g++) {
      for (var k = 0; k < rules.cargo(s, me, g); k++) {
        drawSilkGood(c, Offset(x + drawn * slot * 0.62 + slot * 0.3, rowY), slot * 0.24, g);
        drawn++;
      }
    }
    for (var k = drawn; k < cap; k++) {
      c.drawCircle(Offset(x + k * slot * 0.62 + slot * 0.3, rowY), slot * 0.14,
          Paint()
            ..color = _ink.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
    }
    final goldX = x + SilkRoadRules.maxCamels * slot * 0.62 + slot * 0.4;
    c.drawCircle(Offset(goldX, rowY), u * 0.018, Paint()..color = const Color(0xFFE5B712));
    c.drawCircle(
        Offset(goldX, rowY),
        u * 0.018,
        Paint()
          ..color = const Color(0xFF9A7B0A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    _text(c, '$gold', Offset(goldX + u * 0.05, rowY), u * 0.036, _ink, lang, w: FontWeight.w900);
    final camelOk = canTrade && cap < SilkRoadRules.maxCamels && gold >= SilkRoadRules.camelPrice;
    _button(c, _camelRect(size), '+${pick(kSilkCamel)} ${SilkRoadRules.camelPrice}', camelOk, const Color(0xFF6D4C41), lang, u,
        hinted: info.hintTo == SilkRoadRules.camelCell);
  }

  static int _pbLost(int p) => 10 + p * 10 + 9;

  void _button(Canvas c, Rect r, String label, bool on, Color col, String lang, double u, {bool hinted = false}) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(u * 0.015));
    c.drawRRect(rr, Paint()..color = on ? col : const Color(0xFFCFC3AE));
    if (hinted) drawHint(c, r.inflate(u * 0.004));
    _text(c, label, r.center, u * 0.03, on ? Colors.white : const Color(0xFF7A6E5A), lang, w: FontWeight.w800, maxW: r.width - u * 0.01);
  }

  @override
  int hit(Offset p, Size size, BoardState st, [BoardPaintInfo? info]) {
    final u = _u(size);
    for (var i = 0; i < SilkRoadRules.cities; i++) {
      if ((p - _city(size, i)).distance <= u * 0.075) return i;
    }
    for (var g = 0; g < SilkRoadRules.goods; g++) {
      if (_buyRect(size, g).inflate(u * 0.006).contains(p)) return SilkRoadRules.buyCell + g;
      if (_sellRect(size, g).inflate(u * 0.006).contains(p)) return SilkRoadRules.sellCell + g;
    }
    if (_camelRect(size).contains(p)) return SilkRoadRules.camelCell;
    return -1;
  }

  @override
  void paintSeat(Canvas c, Rect r, int seat, BoardPaintInfo info) => drawCamel(c, r.center, r.width * 0.36, kPlayerColors[seat]);
}
