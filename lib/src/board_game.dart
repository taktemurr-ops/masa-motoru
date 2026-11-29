import 'dart:convert';

import 'package:studio_core/core/rng.dart';

import 'grid_state.dart';

/// Hamle: tek tamsayı. [from] -1 ise yerleştirme hamlesidir.
/// Bit düzeni: extra << 20 | (from + 1) << 10 | to. Kare sayısı en çok 1022.
int mv(int from, int to, [int extra = 0]) => (extra << 20) | ((from + 1) << 10) | to;
int mvFrom(int m) => ((m >> 10) & 1023) - 1;
int mvTo(int m) => m & 1023;
int mvExtra(int m) => m >> 20;

/// Pas hamlesi (oynanacak hamle yokken).
const kPass = 1023;

/// Bütün masa oyunlarının durumu. [turn] sıradaki oyuncu, [ply] oynanan hamle.
abstract class BoardState {
  int turn = 0;
  int ply = 0;
  int last = -1; // son hamle (çizimde vurgulanır)

  BoardState copy();
  Map<String, Object?> toJson();

  /// Ortak alanları kopyala (alt sınıfların copy() içinde kullanılır).
  T copyBase<T extends BoardState>(T c) {
    c
      ..turn = turn
      ..ply = ply
      ..last = last;
    return c;
  }

  Map<String, Object?> baseJson() => {'t': turn, 'p': ply, 'l': last};
  void readBase(Map<String, dynamic> j) {
    turn = (j['t'] as num).toInt();
    ply = (j['p'] as num).toInt();
    last = (j['l'] as num?)?.toInt() ?? -1;
  }

  String serialize() => jsonEncode(toJson());
}

List<int> intList(Object? o) => [for (final x in o as List) (x as num).toInt()];

/// Bir masa oyununun kuralları. İki kişilik, tam bilgili oyunlarda yapay
/// zekâ alfa-beta araması kullanır; zarlı/çok oyunculu oyunlar [stochastic]
/// ile benzetim tabanlı aramaya geçer.
abstract class BoardRules<S extends BoardState> {
  const BoardRules();

  /// Oyunun kimliği (kayıt ve çizim için).
  String get id;
  int get players => 2;

  S initial(SeededRandom r);
  List<int> moves(S s);

  /// Hamleyi uygular (durumu değiştirir); [turn], [ply] ve [last]'ı da günceller.
  void apply(S s, int m);
  bool isOver(S s);

  /// Kazanan oyuncu; berabere ya da bitmemişse -1.
  int winner(S s);

  /// [player] açısından sezgisel değer, yaklaşık -100..100.
  double evaluate(S s, int player);

  S fromJson(Map<String, dynamic> j);
  S parse(String str) => fromJson(jsonDecode(str) as Map<String, dynamic>);

  /// Arama sırasında önce denenecek hamleler (büyük önce).
  int moveOrder(S s, int m) => 0;

  /// Büyük tahtalarda aramaya sokulacak aday hamleler.
  List<int> searchMoves(S s) => moves(s);

  /// Elle yazılmış oyun politikası (zar oyunları gibi aramanın pahalı ya da
  /// anlamsız olduğu yerlerde). [noise] 0 güçlü, 1 zayıf. null: arama kullan.
  int? policy(S s, double noise, SeededRandom r) => null;

  /// Zar gibi şans olayları.
  bool get stochastic => false;
  bool needsChance(S s) => false;
  void applyChance(S s, SeededRandom r) {}

  /// Doğrulamada erken karar: oyuncunun değerlendirmesi bu eşiği geçerse
  /// (uzun oyunlarda) maç kazanılmış sayılır.
  double get decisive => double.infinity;

  /// Sonsuz oyunlara karşı: bu kadar hamleden sonra berabere sayılır.
  int get maxPly => 400;

  /// İki koltuk aynı tarafta mı (ortaklı oyunlarda takım arkadaşları).
  bool sameSide(int a, int b) => a == b;

  /// Oyun sürerken ekranda gösterilecek kısa durum (skor, taş sayısı…).
  String status(S s, String lang) => '';

  /// Arkadaşla oyunda başlamadan önce seçilen seçenekler.
  List<BoardOption> get setupOptions => const [];

  /// Seçimlere göre başlangıç durumu ([picks] [setupOptions] sırasıyla).
  S setupStart(S start, List<int> picks, SeededRandom r) => start;

  /// Satranç saati seçilebilir mi.
  bool get clockable => false;

  /// [flagged] oyuncunun süresi bitti: kazanan (-1 berabere).
  int flagWinner(S s, int flagged) => 1 - flagged;

  /// Tahtada karşılığı olmayan özel hamlenin düğme yazısı (ör. katla,
  /// kabul et); null ise hamle tahtadan oynanır.
  String? moveLabel(int m, String lang) => null;

  /// Oyuncunun seçtiği ev kuralları (oyun içi ayarlar); desteklenmeyenler
  /// yok sayılır.
  BoardRules withHouseRules(Map<String, Object> rules) => this;

  /// Ekran okuyucu için hücre adı. Izgara oyunlarında "a1" biçimi (satranç
  /// gibi: sütun harfi, sıra alttan yukarı; 0. satır en üstte çizilir),
  /// diğerlerinde 1'den başlayan sıra.
  String cellName(S s, int cell) {
    final BoardState st = s;
    if (st is GridState && st.rows > 1 && st.cols <= 26) {
      return '${String.fromCharCode(97 + cell % st.cols)}${st.rows - cell ~/ st.cols}';
    }
    return '${cell + 1}';
  }

  /// Hücrede ne var (ekran okuyucu): null ise yalnız hücre adı okunur.
  String? cellContent(S s, int cell, String lang) => null;

  /// Seçili taştan dokunulan kareye özel eşleme (ör. şahı kendi kalesine
  /// götürmek = rok). null: olağan eşleme.
  int? tapMove(S s, int from, int cell) => null;
}

/// Arkadaşla oyun öncesi seçilebilen bir seçenek (ör. Satranç960, katlama
/// küpü). [title] ve her seçeneğin adı 33 dilde ([Strings.pick] sırası).
class BoardOption {
  final String id;
  final List<String> title;
  final List<List<String>> choices;
  const BoardOption(this.id, this.title, this.choices);
}

/// Satranç saati: başlangıç süresi ve hamle başına eklenen süre (Fischer).
class ClockSpec {
  final int baseSeconds, incrementSeconds;
  const ClockSpec(this.baseSeconds, this.incrementSeconds);

  /// "3+2" gibi kısa yazım.
  String get label => '${baseSeconds ~/ 60}+$incrementSeconds';

  /// FIDE: oyun başına 60 hamlede toplam süre 10 dakika ya da daha azsa
  /// yıldırım (blitz), 10–60 dakika arasıysa hızlı (rapid) oyun (FIDE Satranç
  /// Kuralları, Ek A ve B). 3 dakikanın altı halk arasında "bullet".
  int get category {
    final total = baseSeconds + 60 * incrementSeconds;
    if (total < 180) return 0; // bullet
    if (total <= 600) return 1; // blitz
    return 2; // rapid
  }
}

/// Seçilebilen saat ayarları (popüler çevrimiçi satranç sitelerindeki gibi).
const kClockPresets = [ClockSpec(60, 0), ClockSpec(180, 2), ClockSpec(300, 3), ClockSpec(600, 5), ClockSpec(900, 10)];

/// Ortak sonuç: [player] kazandı mı, berabere mi.
enum Outcome { win, draw, loss }

Outcome outcomeFor<S extends BoardState>(BoardRules<S> rules, S s, int player) {
  final w = rules.winner(s);
  if (w < 0) return Outcome.draw;
  if (w == player || rules.sameSide(w, player)) return Outcome.win;
  return Outcome.loss;
}
