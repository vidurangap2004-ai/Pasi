/// Original starter Japanese dataset written for MyLife OS.
/// This is NOT a complete JLPT dataset. Levels shown are approximate study
/// groupings for this starter set only. Licensed datasets can be imported
/// later using the JSON format documented in docs/API_INTEGRATIONS.md.
library;

class Kana {
  const Kana(this.hiragana, this.katakana, this.romaji);
  final String hiragana, katakana, romaji;
}

const kanaChart = <Kana>[
  Kana('あ', 'ア', 'a'),
  Kana('い', 'イ', 'i'),
  Kana('う', 'ウ', 'u'),
  Kana('え', 'エ', 'e'),
  Kana('お', 'オ', 'o'),
  Kana('か', 'カ', 'ka'),
  Kana('き', 'キ', 'ki'),
  Kana('く', 'ク', 'ku'),
  Kana('け', 'ケ', 'ke'),
  Kana('こ', 'コ', 'ko'),
  Kana('さ', 'サ', 'sa'),
  Kana('し', 'シ', 'shi'),
  Kana('す', 'ス', 'su'),
  Kana('せ', 'セ', 'se'),
  Kana('そ', 'ソ', 'so'),
  Kana('た', 'タ', 'ta'),
  Kana('ち', 'チ', 'chi'),
  Kana('つ', 'ツ', 'tsu'),
  Kana('て', 'テ', 'te'),
  Kana('と', 'ト', 'to'),
  Kana('な', 'ナ', 'na'),
  Kana('に', 'ニ', 'ni'),
  Kana('ぬ', 'ヌ', 'nu'),
  Kana('ね', 'ネ', 'ne'),
  Kana('の', 'ノ', 'no'),
  Kana('は', 'ハ', 'ha'),
  Kana('ひ', 'ヒ', 'hi'),
  Kana('ふ', 'フ', 'fu'),
  Kana('へ', 'ヘ', 'he'),
  Kana('ほ', 'ホ', 'ho'),
  Kana('ま', 'マ', 'ma'),
  Kana('み', 'ミ', 'mi'),
  Kana('む', 'ム', 'mu'),
  Kana('め', 'メ', 'me'),
  Kana('も', 'モ', 'mo'),
  Kana('や', 'ヤ', 'ya'),
  Kana('ゆ', 'ユ', 'yu'),
  Kana('よ', 'ヨ', 'yo'),
  Kana('ら', 'ラ', 'ra'),
  Kana('り', 'リ', 'ri'),
  Kana('る', 'ル', 'ru'),
  Kana('れ', 'レ', 're'),
  Kana('ろ', 'ロ', 'ro'),
  Kana('わ', 'ワ', 'wa'),
  Kana('を', 'ヲ', 'wo'),
  Kana('ん', 'ン', 'n'),
  Kana('が', 'ガ', 'ga'),
  Kana('ぎ', 'ギ', 'gi'),
  Kana('ぐ', 'グ', 'gu'),
  Kana('げ', 'ゲ', 'ge'),
  Kana('ご', 'ゴ', 'go'),
  Kana('ざ', 'ザ', 'za'),
  Kana('じ', 'ジ', 'ji'),
  Kana('ず', 'ズ', 'zu'),
  Kana('ぜ', 'ゼ', 'ze'),
  Kana('ぞ', 'ゾ', 'zo'),
  Kana('だ', 'ダ', 'da'),
  Kana('ぢ', 'ヂ', 'ji'),
  Kana('づ', 'ヅ', 'zu'),
  Kana('で', 'デ', 'de'),
  Kana('ど', 'ド', 'do'),
  Kana('ば', 'バ', 'ba'),
  Kana('び', 'ビ', 'bi'),
  Kana('ぶ', 'ブ', 'bu'),
  Kana('べ', 'ベ', 'be'),
  Kana('ぼ', 'ボ', 'bo'),
  Kana('ぱ', 'パ', 'pa'),
  Kana('ぴ', 'ピ', 'pi'),
  Kana('ぷ', 'プ', 'pu'),
  Kana('ぺ', 'ペ', 'pe'),
  Kana('ぽ', 'ポ', 'po'),
];

class Vocab {
  const Vocab(
    this.word,
    this.reading,
    this.romaji,
    this.si,
    this.en,
    this.type,
    this.example,
    this.level,
  );
  final String word, reading, romaji, si, en, type, example, level;
}

const vocabData = <Vocab>[
  Vocab('水', 'みず', 'mizu', 'වතුර', 'water', 'noun', '水をください。', 'N5'),
  Vocab(
    'ご飯',
    'ごはん',
    'gohan',
    'බත් / ආහාරය',
    'rice / meal',
    'noun',
    'ご飯を食べます。',
    'N5',
  ),
  Vocab('学校', 'がっこう', 'gakkou', 'පාසල', 'school', 'noun', '学校へ行きます。', 'N5'),
  Vocab(
    '仕事',
    'しごと',
    'shigoto',
    'රැකියාව',
    'work / job',
    'noun',
    '仕事は忙しいです。',
    'N5',
  ),
  Vocab('電車', 'でんしゃ', 'densha', 'දුම්රිය', 'train', 'noun', '電車で行きます。', 'N5'),
  Vocab('駅', 'えき', 'eki', 'දුම්රිය ස්ථානය', 'station', 'noun', '駅は近いです。', 'N5'),
  Vocab('お金', 'おかね', 'okane', 'මුදල්', 'money', 'noun', 'お金がありません。', 'N5'),
  Vocab(
    '時間',
    'じかん',
    'jikan',
    'කාලය / වේලාව',
    'time',
    'noun',
    '時間がありますか。',
    'N5',
  ),
  Vocab(
    '友達',
    'ともだち',
    'tomodachi',
    'මිතුරා',
    'friend',
    'noun',
    '友達と話します。',
    'N5',
  ),
  Vocab('家', 'いえ', 'ie', 'ගෙදර', 'house / home', 'noun', '家に帰ります。', 'N5'),
  Vocab('買う', 'かう', 'kau', 'මිලදී ගන්නවා', 'to buy', 'verb', 'パンを買います。', 'N5'),
  Vocab('食べる', 'たべる', 'taberu', 'කනවා', 'to eat', 'verb', '朝ご飯を食べます。', 'N5'),
  Vocab('飲む', 'のむ', 'nomu', 'බොනවා', 'to drink', 'verb', 'お茶を飲みます。', 'N5'),
  Vocab('行く', 'いく', 'iku', 'යනවා', 'to go', 'verb', '明日、東京へ行きます。', 'N5'),
  Vocab('来る', 'くる', 'kuru', 'එනවා', 'to come', 'verb', '友達が来ます。', 'N5'),
  Vocab('見る', 'みる', 'miru', 'බලනවා', 'to see / watch', 'verb', '映画を見ます。', 'N5'),
  Vocab('大きい', 'おおきい', 'ookii', 'ලොකු', 'big', 'adjective', '大きい家です。', 'N5'),
  Vocab(
    '小さい',
    'ちいさい',
    'chiisai',
    'කුඩා',
    'small',
    'adjective',
    '小さい鞄です。',
    'N5',
  ),
  Vocab(
    '新しい',
    'あたらしい',
    'atarashii',
    'අලුත්',
    'new',
    'adjective',
    '新しい携帯です。',
    'N5',
  ),
  Vocab(
    '忙しい',
    'いそがしい',
    'isogashii',
    'කාර්යබහුල',
    'busy',
    'adjective',
    '今日は忙しいです。',
    'N5',
  ),
  Vocab(
    '給料',
    'きゅうりょう',
    'kyuuryou',
    'වැටුප',
    'salary',
    'noun',
    '給料は月末です。',
    'N4',
  ),
  Vocab(
    '残業',
    'ざんぎょう',
    'zangyou',
    'අතිකාල වැඩ',
    'overtime work',
    'noun',
    '今日は残業があります。',
    'N4',
  ),
  Vocab(
    '予定',
    'よてい',
    'yotei',
    'සැලසුම',
    'plan / schedule',
    'noun',
    '明日の予定は何ですか。',
    'N4',
  ),
  Vocab('病院', 'びょういん', 'byouin', 'රෝහල', 'hospital', 'noun', '病院へ行きます。', 'N4'),
  Vocab(
    '予約',
    'よやく',
    'yoyaku',
    'වෙන් කිරීම',
    'reservation',
    'noun',
    '予約をしました。',
    'N4',
  ),
  Vocab(
    '経験',
    'けいけん',
    'keiken',
    'අත්දැකීම',
    'experience',
    'noun',
    '経験があります。',
    'N3',
  ),
  Vocab(
    '説明',
    'せつめい',
    'setsumei',
    'පැහැදිලි කිරීම',
    'explanation',
    'noun',
    '説明を聞きます。',
    'N3',
  ),
  Vocab(
    '確認',
    'かくにん',
    'kakunin',
    'තහවුරු කිරීම',
    'confirmation',
    'noun',
    '確認してください。',
    'N3',
  ),
  Vocab(
    '責任',
    'せきにん',
    'sekinin',
    'වගකීම',
    'responsibility',
    'noun',
    '責任があります。',
    'N2',
  ),
  Vocab(
    '効率',
    'こうりつ',
    'kouritsu',
    'කාර්යක්ෂමතාව',
    'efficiency',
    'noun',
    '効率が大切です。',
    'N2',
  ),
  Vocab(
    '概念',
    'がいねん',
    'gainen',
    'සංකල්පය',
    'concept',
    'noun',
    '概念を理解します。',
    'N1',
  ),
  Vocab(
    '曖昧',
    'あいまい',
    'aimai',
    'අවිනිශ්චිත',
    'ambiguous',
    'adjective',
    '曖昧な答えです。',
    'N1',
  ),
];

class GrammarPoint {
  const GrammarPoint(
    this.pattern,
    this.si,
    this.en,
    this.formation,
    this.usage,
    this.example,
    this.mistake,
    this.level,
  );
  final String pattern, si, en, formation, usage, example, mistake, level;
}

const grammarData = <GrammarPoint>[
  GrammarPoint(
    '〜は〜です',
    'මාතෘකාව හඳුන්වා දීමට',
    'Topic + is',
    'Noun は Noun です',
    'හඳුන්වාදීම් සහ විස්තර',
    '私は学生です。',
    'は වෙනුවට が වැරදි ලෙස යෙදීම',
    'N5',
  ),
  GrammarPoint(
    '〜を〜ます',
    'කර්මය පෙන්වීමට',
    'Object marker を',
    'Noun を Verb-ます',
    'ක්‍රියාවේ වස්තුව',
    'パンを食べます。',
    'を උච්චාරණය "o" ලෙසයි',
    'N5',
  ),
  GrammarPoint(
    '〜へ行きます',
    'දෙසට යාම',
    'Go to (direction)',
    'Place へ 行きます',
    'ගමනාන්තය',
    '学校へ行きます。',
    'へ උච්චාරණය "e" ලෙසයි',
    'N5',
  ),
  GrammarPoint(
    '〜たいです',
    'අවශ්‍යතාවය / කැමැත්ත',
    'Want to do',
    'Verb stem + たいです',
    'තමන්ගේ කැමැත්ත',
    '日本へ行きたいです。',
    'අන් අය ගැන කෙලින්ම නොයෙදේ',
    'N5',
  ),
  GrammarPoint(
    '〜てください',
    'ආචාරශීලී ඉල්ලීම',
    'Please do',
    'Verb-て + ください',
    'ඉල්ලීම්',
    '待ってください。',
    'て-ආකාරය වැරදි වීම',
    'N5',
  ),
  GrammarPoint(
    '〜てもいいです',
    'අවසරය',
    'May / permission',
    'Verb-て + もいいです',
    'අවසර ඉල්ලීම',
    '写真を撮ってもいいですか。',
    'අවසරය සහ හැකියාව පටලවා ගැනීම',
    'N4',
  ),
  GrammarPoint(
    '〜なければならない',
    'අනිවාර්යතාවය',
    'Must do',
    'Verb-ない stem + ければならない',
    'නීති සහ යුතුකම්',
    '宿題をしなければならない。',
    'දිගු ආකාරය කෙටි කිරීම ව්‍යාකූල වීම',
    'N4',
  ),
  GrammarPoint(
    '〜と思います',
    'අදහස ප්‍රකාශ කිරීම',
    'I think that',
    'Plain form + と思います',
    'අදහස්',
    '明日は雨だと思います。',
    'plain form වෙනුවට polite form යෙදීම',
    'N4',
  ),
  GrammarPoint(
    '〜ようにする',
    'උත්සාහය / පුරුද්ද',
    'Try to / make sure to',
    'Verb dictionary + ようにする',
    'පුරුදු සෑදීම',
    '毎日勉強するようにしています。',
    'ようになる සමඟ පටලවා ගැනීම',
    'N3',
  ),
  GrammarPoint(
    '〜わけではない',
    'අර්ධ ප්‍රතික්ෂේපය',
    'It does not mean that',
    'Plain form + わけではない',
    'නිවැරදි කිරීම',
    '嫌いなわけではない。',
    'සම්පූර්ණ ප්‍රතික්ෂේපයක් ලෙස ගැනීම',
    'N2',
  ),
  GrammarPoint(
    '〜にほかならない',
    'අවධාරණය',
    'Nothing but / precisely',
    'Noun + にほかならない',
    'ලියවිලි භාෂාව',
    '努力の結果にほかならない。',
    'දෛනික කතාවේ අධිකව යෙදීම',
    'N1',
  ),
];

class KanjiItem {
  const KanjiItem(
    this.char,
    this.onYomi,
    this.kunYomi,
    this.si,
    this.en,
    this.examples,
    this.level,
  );
  final String char, onYomi, kunYomi, si, en, examples, level;
}

const kanjiData = <KanjiItem>[
  KanjiItem('日', 'ニチ・ジツ', 'ひ', 'දවස / හිරු', 'day / sun', '日本、今日', 'N5'),
  KanjiItem('月', 'ゲツ・ガツ', 'つき', 'මාසය / සඳ', 'month / moon', '今月、月曜日', 'N5'),
  KanjiItem('水', 'スイ', 'みず', 'වතුර', 'water', '水曜日、水道', 'N5'),
  KanjiItem('火', 'カ', 'ひ', 'ගින්න', 'fire', '火曜日、火事', 'N5'),
  KanjiItem('木', 'モク・ボク', 'き', 'ගස / ලී', 'tree / wood', '木曜日、木材', 'N5'),
  KanjiItem(
    '金',
    'キン・コン',
    'かね',
    'මුදල් / රත්‍රන්',
    'money / gold',
    '金曜日、お金',
    'N5',
  ),
  KanjiItem(
    '土',
    'ド・ト',
    'つち',
    'පස / සෙනසුරාදා',
    'earth / Saturday',
    '土曜日、土地',
    'N5',
  ),
  KanjiItem('人', 'ジン・ニン', 'ひと', 'මිනිසා', 'person', '日本人、人々', 'N5'),
  KanjiItem('大', 'ダイ・タイ', 'おお', 'ලොකු', 'big', '大学、大きい', 'N5'),
  KanjiItem('小', 'ショウ', 'ちい', 'කුඩා', 'small', '小学校、小さい', 'N5'),
  KanjiItem('学', 'ガク', 'まな', 'ඉගෙනීම', 'learn', '学校、学生', 'N5'),
  KanjiItem('校', 'コウ', '—', 'පාසල', 'school', '学校、高校', 'N5'),
  KanjiItem('電', 'デン', '—', 'විදුලිය', 'electricity', '電車、電話', 'N5'),
  KanjiItem('車', 'シャ', 'くるま', 'වාහනය', 'car / vehicle', '電車、車', 'N5'),
  KanjiItem('駅', 'エキ', '—', 'ස්ථානය', 'station', '駅、駅前', 'N4'),
  KanjiItem('働', 'ドウ', 'はたら', 'වැඩ කිරීම', 'work', '働く、労働', 'N4'),
  KanjiItem('給', 'キュウ', '—', 'වැටුප සැපයීම', 'supply / salary', '給料、給付', 'N3'),
  KanjiItem('責', 'セキ', 'せ', 'වගකීම', 'responsibility', '責任', 'N2'),
  KanjiItem('概', 'ガイ', 'おおむ', 'දළ වශයෙන්', 'roughly / concept', '概念、概要', 'N1'),
  KanjiItem(
    '曖',
    'アイ',
    '—',
    'අඳුරු / අවිනිශ්චිත',
    'dark / ambiguous',
    '曖昧',
    'N1',
  ),
];

const workplacePhrases = <(String, String, String)>[
  ('お疲れ様です。', 'Otsukaresama desu.', 'වැඩ අවසානයේ / සගයන්ට ආචාරය'),
  (
    'よろしくお願いします。',
    'Yoroshiku onegaishimasu.',
    'කරුණාකර සහාය වන්න / හඳුන්වාදීමේදී',
  ),
  ('少々お待ちください。', 'Shoushou omachi kudasai.', 'කරුණාකර ටිකක් රැඳී සිටින්න'),
  ('確認します。', 'Kakunin shimasu.', 'මම තහවුරු කරන්නම්'),
  ('申し訳ありません。', 'Moushiwake arimasen.', 'සමාවෙන්න (විධිමත්)'),
  ('お先に失礼します。', 'Osaki ni shitsurei shimasu.', 'මම කලින් යනවා (වැඩපොළේ)'),
  (
    '休憩を取ってもいいですか。',
    'Kyuukei wo totte mo ii desu ka.',
    'විවේකයක් ගන්න පුළුවන්ද?',
  ),
  (
    'シフトを変更できますか。',
    'Shifuto wo henkou dekimasu ka.',
    'වැඩ මුරය වෙනස් කරන්න පුළුවන්ද?',
  ),
];

/// Search starter vocabulary by Sinhala, English, kanji, kana or romaji.
/// Case-insensitive for Latin text; exact/prefix matches rank first.
List<Vocab> searchStarterVocab(String query) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  final lower = q.toLowerCase();
  bool matches(Vocab v) =>
      v.word.contains(q) ||
      v.reading.contains(q) ||
      v.romaji.toLowerCase().contains(lower) ||
      v.en.toLowerCase().contains(lower) ||
      v.si.contains(q);
  int rank(Vocab v) {
    if (v.word == q || v.reading == q || v.si == q) return 0;
    if (v.en.toLowerCase() == lower || v.romaji.toLowerCase() == lower) {
      return 0;
    }
    if (v.word.startsWith(q) ||
        v.reading.startsWith(q) ||
        v.si.startsWith(q) ||
        v.en.toLowerCase().startsWith(lower)) {
      return 1;
    }
    return 2;
  }

  final out = vocabData.where(matches).toList()
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  return out;
}
