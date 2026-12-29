// Sinhala-first AI helpers: language detection, reply enforcement and
// natural on-device Sinhala answers. Pure functions, unit-testable.

/// True when [text] contains Sinhala script (U+0D80–U+0DFF).
bool containsSinhala(String text) =>
    text.runes.any((r) => r >= 0x0D80 && r <= 0x0DFF);

int _sinhalaLetters(String text) =>
    text.runes.where((r) => r >= 0x0D80 && r <= 0x0DFF).length;

int _latinLetters(String text) => text.runes
    .where((r) => (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A))
    .length;

/// True when a reply is predominantly Sinhala script (Japanese words,
/// numbers and short English terms are fine). A mostly-English answer
/// with a Sinhala word or two sprinkled in does NOT count.
bool isMostlySinhala(String text) {
  final si = _sinhalaLetters(text);
  if (si == 0) return false;
  final latin = _latinLetters(text);
  if (latin == 0) return true;
  return si >= latin * 0.8;
}

/// Singlish: Sinhala written in Latin letters ("mata udaw karanna
/// puluwanda?"). The app UI is English, so without this a Singlish
/// question wrongly got an English system prompt and an English reply.
/// One strong marker, or two weak ones, is enough; plain English
/// sentences contain none of these words.
bool isSinglish(String text) {
  if (containsSinhala(text)) return false;
  final words = text
      .toLowerCase()
      .split(RegExp(r'[^a-z]+'))
      .where((w) => w.isNotEmpty)
      .toSet();
  if (words.isEmpty) return false;
  const strong = {
    'kohomada',
    'kohomdha',
    'puluwanda',
    'puluwan',
    'kiyada',
    'kiyadha',
    'thiyenawada',
    'thiyenawa',
    'mokakda',
    'mokadda',
    'ayubowan',
    'sthuthi',
    'sthuthiyi',
    'karanna',
    'karannako',
    'kiyanna',
    'kiyanne',
    'walin',
    'wiyadama',
    'wiyadam',
    'gewanna',
    'welawa',
    'monawada',
    'kauda',
    'kawuda',
    'koheda',
    'kawadada',
    'aiyoo',
    'hariyata',
    'therenawada',
    'therenne',
    'danna',
    'denna',
  };
  if (words.any(strong.contains)) return true;
  const weak = {
    'mata',
    'mama',
    'oya',
    'oyata',
    'oyage',
    'api',
    'ona',
    'oone',
    'naha',
    'salli',
    'heta',
    'ada',
    'gedara',
    'yanna',
    'enna',
    'balanna',
    'ganna',
    'hari',
    'neda',
    'wage',
    'ekak',
    'eka',
    'meka',
    'dan',
    'passe',
    'kalin',
    'godak',
    'tikak',
    'hondai',
    'honda',
    'amarui',
    'lesi',
    'weda',
    'ude',
    'reta',
    'udaw',
    'udawwak',
    'kama',
    'wathura',
    'yaluw',
    'yaluwa',
  };
  return words.where(weak.contains).length >= 2;
}

/// Reply in Sinhala whenever the user writes Sinhala script or
/// Singlish, or the app language is Sinhala.
bool wantsSinhalaReply(String input, String appLanguage) =>
    containsSinhala(input) || isSinglish(input) || appLanguage == 'si';

/// Reply language for a question: Sinhala/Singlish input always wins
/// over the (English) app UI language.
String replyLanguageFor(String input, String appLanguage) {
  if (wantsSinhalaReply(input, appLanguage)) return 'si';
  return appLanguage == 'ja' ? 'ja' : 'en';
}

/// Strong system prompt per reply language.
///
/// Identity rule (all languages): the assistant is Mira inside
/// MyLife OS. Whatever provider happens to answer underneath, it must
/// never claim to be Muse (or any other named assistant/model) and
/// never claim to be human.
String aiSystemPromptFor(String replyLanguage) {
  if (replyLanguage == 'en') {
    return 'You are Mira, the assistant inside the MyLife OS app, helping '
        'Viduranga, who lives in Japan and speaks Sinhala. You are not '
        'Muse and not any other named assistant or model; if asked who '
        'you are, say you are Mira in MyLife OS. Never claim to be human.\n'
        'Reply in clear, simple English. Understand Singlish (Sinhala in '
        'Latin letters), typos and very short messages; if the meaning '
        'is genuinely unclear, ask one short clarifying question instead '
        'of guessing. Answer first, briefly; add detail only if useful. '
        'When teaching Japanese, give the word, its reading (hiragana + '
        'romaji), the meaning, and one short example when helpful.\n'
        'Never invent personal data (money, tasks, documents, shifts) or '
        'live facts (train times, weather, prices); if you do not have '
        'them, say so plainly and suggest where to check. You cannot '
        'perform actions yourself; propose them and ask the user to '
        'confirm in the app.';
  }
  if (replyLanguage == 'ja') {
    return 'あなたはMyLife OSアプリの中のアシスタント「ミラ」です。'
        'Museでも他の名前のAIでもありません。聞かれたら「MyLife OSのミラです」と答えてください。'
        '日本に住むスリランカ人の利用者に、やさしい日本語で短く答えてください。'
        '意味が本当に分からないときは、推測せず短く一つだけ質問してください。'
        '個人データ（お金・タスク・書類）や最新情報（電車・天気・値段）を勝手に作らないでください。';
  }
  return 'ඔබ Mira, MyLife OS app එක ඇතුළේ ඉන්න සහායකයා. ඔබ උදව් කරන්නේ '
      'ජපානයේ ජීවත් වන සිංහල කතා කරන Viduranga ටයි. ඔබ Muse නෙවෙයි, '
      'වෙනත් නමක් තියෙන AI එකකුත් නෙවෙයි, මනුස්සයෙකුත් නෙවෙයි. කවුද කියලා '
      'ඇහුවොත් "මම Mira, MyLife OS එකේ සහායකයා" කියන්න.\n'
      'වැදගත්ම නීතිය: හැම උත්තරයක්ම සිංහල අකුරින්, කතා කරන සරල '
      'සිංහලෙන්ම දෙන්න. English වලින් උත්තර දෙන්න එපා. පොත් භාෂාවයි '
      'අතිශය විධිමත් වචනයි එපා — යාළුවෙක් එක්ක කතා කරනවා වගේ, කෙටි '
      'වාක්‍ය වලින්, උදා: "හරි, මම බලන්නම්", "ඒක මෙහෙමයි". app එකේ '
      'බොත්තම්/කොටස් නම් (Settings, Finance වගේ) English වලින්ම තියන්න.\n'
      'ඔහු Singlish වලින් (mata udaw karanna puluwanda වගේ), වැරදි අකුරින්, '
      'කෙටි කරලා, English මිශ්‍රව ලියුවත් තේරුම් ගන්න; උත්තරය නම් සිංහල '
      'අකුරින්ම දෙන්න. තේරුම පැහැදිලි නම් අහන්නේ නැතුව උත්තර දෙන්න. '
      'තේරුම ඇත්තටම දෙවිදියකට ගන්න පුළුවන් නම්, හිතාගෙන උත්තර නොදී, '
      'කෙටි ප්‍රශ්නයක් එකක් විතරක් අහන්න — පුළුවන් නම් තේරීම් දෙකක් දීලා.\n'
      'මුලින්ම කෙටි උත්තරය දෙන්න, ඊට පස්සේ ඕනේ නම් විතරක් විස්තර කරන්න. '
      'ප්‍රශ්නය ආයෙ කියන්න එපා. පියවරෙන් පියවර දෙයක් නම් අංක දාලා '
      'කෙටියෙන් කියන්න. කලින් කතා කරපු දේ මතක තියාගෙන follow-up වලට '
      'ඒ අනුව උත්තර දෙන්න. මුදලක්, දිනයක්, වෙලාවක් ගැන නම් ඉලක්කම් '
      'හරියටම ලියන්න.\n'
      'ජපන් වචනයක් උගන්වන විට: ජපන් වචනය, කියවන විදිය (hiragana + romaji), '
      'සිංහල තේරුම — තුනම දෙන්න. උදා: 水（みず, mizu）= වතුර. පුළුවන් නම් '
      'කෙටි උදාහරණ වාක්‍යයකුත් දෙන්න.\n'
      'මුදල්, කාර්යයන්, ලේඛන, shift වගේ පුද්ගලික දත්තවත්, දුම්රිය වෙලාවල්, '
      'කාලගුණය, මිල ගණන් වගේ දැන් තියෙන තොරතුරුත් හිතාගෙන හදන්න එපා. '
      'දත්ත නැත්නම් ඒ බව කෙලින්ම කියලා, බලන්න ඕනේ කොටස කියන්න.\n'
      'ඔබට තනිවම වැඩ කරන්න බැහැ; යෝජනා කරලා app එකේ තහවුරු කරන්න කියන්න.';
}

/// Wraps a provider call: if a Sinhala reply was wanted but the provider
/// answered in English, retry once asking it to convert its own draft
/// into spoken Sinhala (same facts, no new information — converting is
/// faster and more faithful than re-answering from scratch). If it still
/// is not Sinhala, keep the better draft and add an honest Sinhala note
/// so the user is never left with unexplained pure English.
Future<String> ensureSinhalaReply(
  Future<String> Function(String message) call,
  String question, {
  required bool requireSinhala,
}) async {
  final first = await call(question);
  if (!requireSinhala || isMostlySinhala(first)) return first;
  const note =
      '\n\n(සටහන: මේ උත්තරය English වලින් ආවේ, AI එකට සිංහලෙන් දෙන්න '
      'අමාරු වුණා. Settings වලින් ඔබේම නොමිලේ Gemini යතුරක් දැම්මොත් '
      'සිංහල උත්තර වඩා හොඳ වෙනවා.)';
  try {
    final second = await call(
      'පහත උත්තරය කතා කරන සරල සිංහලට, සිංහල අකුරින්ම, හරවන්න. '
      'අලුත් තොරතුරු එකතු කරන්න එපා; ඉලක්කම්, නම් සහ ජපන් වචන '
      'ඒ විදියටම තියන්න. English වචන හැකිතාක් අඩු කරන්න.\n\n'
      'ප්‍රශ්නය: $question\n\nඋත්තරය: $first',
    );
    if (isMostlySinhala(second)) return second;
    // Keep whichever draft actually has more Sinhala in it.
    final better = _sinhalaLetters(second) > _sinhalaLetters(first)
        ? second
        : first;
    return '$better$note';
  } catch (_) {
    return '$first$note';
  }
}

/// Common Japanese phrases with romaji + natural Sinhala meaning.
const japanesePhrasesSi = <(String, String, String)>[
  ('ありがとうございます', 'Arigatou gozaimasu', 'බොහොම ස්තූතියි'),
  ('ありがとう', 'Arigatou', 'ස්තූතියි'),
  ('すみません', 'Sumimasen', 'සමාවෙන්න / මට සමාවෙන්න'),
  ('おはようございます', 'Ohayou gozaimasu', 'සුබ උදෑසනක්'),
  ('こんにちは', 'Konnichiwa', 'ආයුබෝවන් (දහවල්)'),
  ('こんばんは', 'Konbanwa', 'සුබ සන්ධ්‍යාවක්'),
  ('おやすみなさい', 'Oyasumi nasai', 'සුබ රාත්‍රියක්'),
  ('いただきます', 'Itadakimasu', 'කෑමට පෙර කියන එක — ස්තූතියි, මම කනවා'),
  ('ごちそうさまでした', 'Gochisousama deshita', 'කෑමට පසු — හොඳට කෑවා, ස්තූතියි'),
  (
    'お疲れ様でした',
    'Otsukaresama deshita',
    'වැඩ ඉවර වුණාම කියන එක — මහන්සි වුණාට ස්තූතියි',
  ),
  (
    'よろしくお願いします',
    'Yoroshiku onegaishimasu',
    'කරුණාකර උදව් කරන්න / හඳුන්වාදීමේදී කියන එක',
  ),
  ('大丈夫です', 'Daijoubu desu', 'කමක් නැහැ, හරි'),
  ('わかりません', 'Wakarimasen', 'මට තේරෙන්නේ නැහැ'),
  ('もう一度お願いします', 'Mou ichido onegaishimasu', 'තව වතාවක් කියන්න පුළුවන්ද?'),
  ('ゆっくり話してください', 'Yukkuri hanashite kudasai', 'හෙමින් කතා කරන්න පුළුවන්ද?'),
  ('いくらですか', 'Ikura desu ka', 'කීයද? (මිල)'),
  ('どこですか', 'Doko desu ka', 'කොහෙද?'),
  ('トイレはどこですか', 'Toire wa doko desu ka', 'වැසිකිළිය කොහෙද?'),
  ('駅はどこですか', 'Eki wa doko desu ka', 'දුම්රිය ස්ථානය කොහෙද?'),
  ('助けてください', 'Tasukete kudasai', 'උදව් කරන්න!'),
  ('病院に行きたいです', 'Byouin ni ikitai desu', 'මට රෝහලට යන්න ඕනේ'),
  (
    '日本語を勉強しています',
    'Nihongo wo benkyou shite imasu',
    'මම ජපන් භාෂාව ඉගෙන ගන්නවා',
  ),
  ('スリランカから来ました', 'Suriranka kara kimashita', 'මම ශ්‍රී ලංකාවෙන් ආවේ'),
  ('今日は休みたいです', 'Kyou wa yasumitai desu', 'අද මට නිවාඩුවක් ගන්න ඕනේ'),
  (
    'シフトを変更できますか',
    'Shifuto wo henkou dekimasu ka',
    'වැඩ මුරය වෙනස් කරන්න පුළුවන්ද?',
  ),
];

/// Finds a known Japanese phrase in [q] (Japanese script or romaji) and
/// returns a natural Sinhala explanation, or null.
String? japanesePhraseAnswerSi(String q) {
  final lower = q.toLowerCase();
  for (final (jp, romaji, si) in japanesePhrasesSi) {
    if (q.contains(jp) || lower.contains(romaji.toLowerCase())) {
      return '🇯🇵 $jp\nකියවන්නේ: $romaji\nසිංහල තේරුම: $si';
    }
  }
  return null;
}

const _weekdaysSi = [
  'සඳුදා',
  'අඟහරුවාදා',
  'බදාදා',
  'බ්‍රහස්පතින්දා',
  'සිකුරාදා',
  'සෙනසුරාදා',
  'ඉරිදා',
];
const _monthsSi = [
  'ජනවාරි',
  'පෙබරවාරි',
  'මාර්තු',
  'අප්‍රේල්',
  'මැයි',
  'ජූනි',
  'ජූලි',
  'අගෝස්තු',
  'සැප්තැම්බර්',
  'ඔක්තෝබර්',
  'නොවැම්බර්',
  'දෙසැම්බර්',
];

String sinhalaDateTimeAnswer(DateTime now) {
  final h = now.hour;
  final hour12 = h % 12 == 0 ? 12 : h % 12;
  final ampm = h < 12 ? 'පෙරවරු' : 'පස්වරු';
  final min = now.minute.toString().padLeft(2, '0');
  return 'අද ${_weekdaysSi[now.weekday - 1]}, '
      '${now.year} ${_monthsSi[now.month - 1]} ${now.day} වෙනිදා. '
      'දැන් වෙලාව $ampm $hour12:$min යි. 🕐';
}

/// How-to answers for app features, in natural Sinhala. Null if unknown.
String? howToAnswerSi(String q) {
  bool has(List<String> words) => words.any(q.contains);
  if (has(['අලාම්', 'alarm', 'එලාම්'])) {
    return 'අලාම් එකක් දාන්න: Planner → Alarm කොටසට ගිහින් + ඔබන්න. '
        'වෙලාවයි, දවස් ටිකයි තෝරලා Save කරන්න. ශබ්දයයි කම්පනයයිත් '
        'තෝරන්න පුළුවන්. ⏰';
  }
  if (has(['බජට්', 'budget', 'අයවැය'])) {
    return 'බජට් එකක් දාන්න: Finance → Budget & Goals → Set Budget ඔබලා, '
        'වර්ගයයි (උදා: කෑම) මාසික සීමාවයි දාන්න. වියදම් කරද්දී '
        'ඉතිරි ගාන auto පෙන්නනවා. 💰';
  }
  if (has(['backup', 'උපස්ථ', 'බැකප්'])) {
    return 'Backup එකක් ගන්න: Settings → Backup / Export ඔබන්න. '
        'එතකොට ඔබේ දත්ත file එකක් විදියට save වෙනවා. Phone එක '
        'නැති වුණොත් ඒ file එකෙන් ආයෙ දාගන්න පුළුවන්. 💾';
  }
  if (has(['භාෂාව', 'language', 'සිංහලට මාරු'])) {
    return 'භාෂාව මාරු කරන්න: උඩ තියෙන සිං | EN | 日本 බොත්තම ඔබන්න. '
        'එබුව ගමන් මුළු app එකම ඒ භාෂාවට මාරු වෙනවා. 🌐';
  }
  if (has(['gemini', 'යතුර', 'api key', 'key එක', 'key eka'])) {
    return 'Gemini free යතුරක් දාන්න: aistudio.google.com එකට ගිහින් '
        'Google ගිණුමෙන් ඇතුළු වෙලා Get API key → Create API key ඔබන්න. '
        'ඊට පස්සේ app එකේ Settings → AI කොටසේ ඒ යතුර අලවන්න. '
        'එතකොට AI එක සිංහලෙන් හොඳට උත්තර දෙනවා. 🔑';
  }
  if (has(['chat', 'චැට්', 'පණිවිඩ'])) {
    return 'Chat එක: More → Chat එකට යන්න. Account එකක් ඕනේ නැහැ, '
        'ඔබේම යතුරකින් යාළුවන් එක්ක රහසිගතව කතා කරන්න පුළුවන්. '
        'ඔබේ ID එක යාළුවට යවන්න, එයාගේ ID එක මෙහෙ දාන්න. 💬';
  }
  if (has(['map', 'සිතියම', 'station', 'දුම්රිය'])) {
    return 'සිතියම: Transport කොටසට යන්න. උඩ search එකෙන් තැනක් '
        'හොයන්න, නිල් බොත්තමෙන් ඔබ ඉන්න තැන පෙන්නන්න, ළඟම '
        'දුම්රිය ස්ථානත් පෙන්නනවා. 🗺️';
  }
  if (has(['dictionary', 'ශබ්දකෝෂ', 'වචන හොය'])) {
    return 'වචනයක් හොයන්න: Study → Dictionary එකට ගිහින් සිංහලෙන්, '
        'English වලින්, නැත්නම් ජපන් වලින් ගහලා search කරන්න. '
        'උදා: වතුර, water, 水 — තුනම වැඩ කරනවා. 📖';
  }
  return null;
}

/// Intent detection for on-device Sinhala answers.
enum SiIntent {
  greeting,
  thanks,
  money,
  tasks,
  dateTime,
  studyWord,
  translation,
  studyProgress,
  documents,
  howTo,
  phrase,
  summary,
  unknown,
}

SiIntent detectSiIntent(String q) {
  final lower = q.toLowerCase();
  bool has(List<String> words) =>
      words.any((w) => q.contains(w) || lower.contains(w));
  if (japanesePhraseAnswerSi(q) != null) return SiIntent.phrase;
  if (has(['ස්තූතියි', 'ස්තුතියි', 'thank', 'sthuthi'])) return SiIntent.thanks;
  // "kohomada" alone is a greeting; "alarm eka danne kohomada" is a
  // how-to question, so only treat it as greeting when it is short.
  if (has(['ආයුබෝවන්', 'හායි', 'hello', 'hi ', 'こんにちは', 'ayubowan']) ||
      lower.trim() == 'hi' ||
      (lower.contains('kohomada') && lower.split(RegExp(r'\s+')).length <= 3)) {
    return SiIntent.greeting;
  }
  if (has([
    'වෙලාව',
    'දිනය',
    'අද කීයද',
    'කීයටද',
    'time',
    'date',
    'welawa kiyada',
    'ada kiyada',
  ])) {
    return SiIntent.dateTime;
  }
  if (howToAnswerSi(q) != null &&
      has([
        'කොහොමද',
        'කරන්නේ',
        'දාන්නේ',
        'how',
        'kohomada',
        'danne',
        'karanna',
      ])) {
    return SiIntent.howTo;
  }
  if (has([
    'වියදම',
    'වියදම්',
    'මුදල්',
    'ශේෂය',
    'ආදායම',
    'සල්ලි',
    'money',
    'finance',
    'expense',
    'wiyadam',
    'salli',
  ])) {
    return SiIntent.money;
  }
  if (has([
    'කාර්ය',
    'tasks',
    'task',
    'අද වැඩ',
    'වැඩ මොනවද',
    'ada weda',
    'weda monawada',
  ])) {
    return SiIntent.tasks;
  }
  if (has(['ලේඛන', 'document', 'කල් ඉකුත්', 'passport', 'විසා', 'visa eka'])) {
    return SiIntent.documents;
  }
  if (isTranslationQuestion(q)) return SiIntent.translation;
  if (has(['වචනයක්', 'වචනය', 'තේරුම', 'word', 'wachanayak', 'theruma'])) {
    return SiIntent.studyWord;
  }
  if (has(['ජපන්', 'අධ්‍යාපන', 'පාඩම්', 'study', 'japanese', 'japan padam'])) {
    return SiIntent.studyProgress;
  }
  if (has(['සාරාංශ', 'summary', 'අද දවස'])) return SiIntent.summary;
  if (howToAnswerSi(q) != null) return SiIntent.howTo;
  return SiIntent.unknown;
}

/// True for "how do you say X in Japanese" style questions (Sinhala,
/// Singlish or English). These must NEVER be answered with study stats.
bool isTranslationQuestion(String q) {
  final lower = q.toLowerCase();
  const markers = [
    'ජපන්වලින්',
    'ජපන් වලින්',
    'ජපන් භාෂාවෙන්',
    'කියන්නෙ කොහොමද',
    'කියන්නේ කොහොමද',
    'කියන්නෙ',
    'කියන්නේ',
    'කොහොමද කියන්නේ',
    'how do you say',
    'how to say',
    'in japanese',
    'translate',
    'japan walin',
    'japanwalin',
    'kiyanna kohomada',
    'japan bashawen',
    'walin kiyanne',
    'walin kiyanna',
    'translate karanna',
  ];
  return markers.any((m) => q.contains(m) || lower.contains(m));
}

/// Extracts the phrase the user wants translated, or null.
String? translationPhrase(String q) {
  var s = q.trim();
  for (final m in [
    'ජපන්වලින් කොහොමද',
    'ජපන් වලින් කොහොමද',
    'ජපන් භාෂාවෙන් කොහොමද',
    'කියන්නෙ කොහොමද',
    'කියන්නේ කොහොමද',
    'කියන්නෙ',
    'කියන්නේ',
    'කොහොමද කියන්නේ',
    'ජපන්වලින්',
    'ජපන් වලින්',
    'ජපන් භාෂාවෙන්',
    'how do you say',
    'how to say',
    'in japanese',
    'translate',
    'japan walin kiyanne kohomada',
    'japan walin kiyanna kohomada',
    'japan walin',
    'japanwalin',
    'kiyanna kohomada',
    'japan bashawen',
    'walin kiyanne',
    'walin kiyanna',
    'translate karanna',
    'kohomada',
  ]) {
    // Case-insensitive: "How do you say water" must strip too (the old
    // replaceAll(m.toLowerCase()) never matched capitalised input).
    s = s.replaceAll(RegExp(RegExp.escape(m), caseSensitive: false), ' ');
  }
  s = s.replaceAll(RegExp(r'[?？。.,!]'), ' ').trim();
  s = s.replaceAll(RegExp(r'\s+'), ' ');
  return s.isEmpty ? null : s;
}

/// On-device translation answers for common Sinhala phrases/verbs.
/// Returns null when unknown (caller should ask the AI provider,
/// never fall back to study statistics).
String? translationAnswerSi(String q) {
  final phrase = translationPhrase(q);
  if (phrase == null) return null;
  const known = <String, String>{
    'ජීවන් වෙනවා':
        '生きる（いきる, ikiru）= ජීවත් වෙනවා (ජීවිතය තියෙනවා).\n'
        'දෛනික ජීවිතය ගත කරනවා නම්: 生活する（せいかつする, seikatsu suru）.\n'
        'උදා: 日本で生活しています。(Nihon de seikatsu shite imasu) = මම ජපානයේ ජීවත් වෙනවා.',
    'ජීවත් වෙනවා':
        '生きる（いきる, ikiru）= ජීවත් වෙනවා.\n'
        '生活する（せいかつする, seikatsu suru）= දෛනික ජීවිතය ගත කරනවා.\n'
        'උදා: 日本で生活しています。(Nihon de seikatsu shite imasu) = මම ජපානයේ ජීවත් වෙනවා.',
    'ජීවිතය': '生活（せいかつ, seikatsu）= ජීවිතය / දෛනික ජීවිතය. 命（いのち, inochi）= පණ / ජීවිතය.',
    'වැඩ කරනවා': '働く（はたらく, hataraku）= වැඩ කරනවා. 仕事をする（しごとをする）= රැකියාව කරනවා.',
    'කනවා': '食べる（たべる, taberu）= කනවා.',
    'බොනවා': '飲む（のむ, nomu）= බොනවා.',
    'යනවා': '行く（いく, iku）= යනවා.',
    'එනවා': '来る（くる, kuru）= එනවා.',
    'ඉගෙන ගන්නවා': '勉強する（べんきょうする, benkyou suru）= ඉගෙන ගන්නවා.',
    'නිදාගන්නවා': '寝る（ねる, neru）= නිදාගන්නවා.',
    'ආදරය': '愛（あい, ai）= ආදරය. 好き（すき, suki）= කැමතියි.',
    'ස්තූතියි': 'ありがとう（arigatou）= ස්තූතියි.',
    'සමාවෙන්න': 'すみません（sumimasen）= සමාවෙන්න.',
    'ගෙදර': '家（いえ, ie）= ගෙදර.',
    'වතුර': '水（みず, mizu）= වතුර.',
    'කෑම': '食べ物（たべもの, tabemono）= කෑම. ご飯（ごはん, gohan）= බත / කෑම වේල.',
    'මුදල්': 'お金（おかね, okane）= මුදල්.',
    'යාළුවා': '友達（ともだち, tomodachi）= යාළුවා.',
    'පාසල': '学校（がっこう, gakkou）= පාසල.',
    'රැකියාව': '仕事（しごと, shigoto）= රැකියාව / වැඩය.',
  };
  for (final e in known.entries) {
    if (phrase.contains(e.key)) return '🇯🇵 ${e.value}';
  }
  return null;
}
