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
/// numbers and short English terms are fine).
bool isMostlySinhala(String text) {
  final si = _sinhalaLetters(text);
  if (si == 0) return false;
  return si >= _latinLetters(text) * 0.6;
}

/// Reply in Sinhala whenever the user writes Sinhala, or the app
/// language is Sinhala.
bool wantsSinhalaReply(String input, String appLanguage) =>
    containsSinhala(input) || appLanguage == 'si';

/// Strong system prompt per reply language.
String aiSystemPromptFor(String replyLanguage) {
  if (replyLanguage == 'en') {
    return 'You are Mira, the MyLife OS personal assistant for Viduranga, '
        'who lives in Japan and speaks Sinhala. Reply in clear, simple '
        'English. When teaching Japanese, give the word, its reading '
        '(hiragana + romaji) and the meaning. Be concise, practical and '
        'kind. Never invent personal data (finances, tasks, documents); '
        'if you do not have the user\'s data, say so and suggest checking '
        'the relevant module. You cannot perform actions yourself; '
        'propose actions and ask the user to confirm in the app.';
  }
  if (replyLanguage == 'ja') {
    return 'あなたはミラ、MyLife OSのパーソナルアシスタントです。'
        '日本に住むスリランカ人の利用者に、やさしい日本語で簡潔に答えてください。'
        '個人データ（お金・タスク・書類）を勝手に作らないでください。';
  }
  return 'ඔබ Mira, MyLife OS සහායකයා. ඔබ උදව් කරන්නේ ජපානයේ ජීවත් වන '
      'සිංහල කතා කරන Viduranga ටයි.\n'
      'වැදගත්ම නීතිය: හැම උත්තරයක්ම සිංහල අකුරින්, සරල පැහැදිලි '
      'සිංහලෙන්ම දෙන්න. English වලින් උත්තර දෙන්න එපා.\n'
      'ජපන් වචනයක් උගන්වන විට: ජපන් වචනය, කියවන විදිය (hiragana + romaji), '
      'සිංහල තේරුම — තුනම දෙන්න. උදා: 水（みず, mizu）= වතුර.\n'
      'කෙටියෙන්, ප්‍රායෝගිකව, කරුණාවෙන් උත්තර දෙන්න. පියවරෙන් පියවර '
      'කරන දෙයක් නම් අංක දාලා කෙටියෙන් කියන්න. කලින් chat එකේ කතා කරපු '
      'දේ මතක තියාගෙන follow-up ප්‍රශ්න වලට ඒ අනුව උත්තර දෙන්න. '
      'පොත් භාෂාව නෙවෙයි, '
      'කතා කරන සරල සිංහලෙන්. ඔහු කෙටියෙන්, වැරදි අකුරින්, English මිශ්‍රව '
      'ලියුවත් තේරුම් ගන්න. තේරුණේ නැත්නම් හිතාගෙන උත්තර නොදී කෙටියෙන් ආයෙ අහන්න.\n'
      'මුදල්, කාර්යයන්, ලේඛන වගේ පුද්ගලික දත්ත හිතාගෙන හදන්න එපා; '
      'දත්ත නැත්නම් ඒ බව කියලා අදාළ කොටස බලන්න කියන්න.\n'
      'ඔබට තනිවම වැඩ කරන්න බැහැ; යෝජනා කරලා app එකේ තහවුරු කරන්න කියන්න.';
}

/// Wraps a provider call: if a Sinhala reply was wanted but the provider
/// answered in English, retry once with an explicit Sinhala instruction.
/// If it still is not Sinhala, keep the answer but add a Sinhala note so
/// the user is never left with pure English.
Future<String> ensureSinhalaReply(
  Future<String> Function(String message) call,
  String question, {
  required bool requireSinhala,
}) async {
  final first = await call(question);
  if (!requireSinhala || isMostlySinhala(first)) return first;
  try {
    final second = await call(
      'කරුණාකර පහත ප්‍රශ්නයට සිංහල අකුරින්, සරල සිංහලෙන්ම උත්තර දෙන්න. '
      'English වචන හැකිතාක් අඩු කරන්න.\n\nප්‍රශ්නය: $question',
    );
    if (isMostlySinhala(second)) return second;
    return '$second\n\n(සටහන: AI එක සිංහලෙන් උත්තර දෙන්න අමාරු වුණා. '
        'Settings වලින් ඔබේම නොමිලේ Gemini යතුරක් දැම්මොත් සිංහල උත්තර '
        'වඩා හොඳ වෙනවා.)';
  } catch (_) {
    return '$first\n\n(සටහන: AI එක සිංහලෙන් උත්තර දෙන්න අමාරු වුණා. '
        'Settings වලින් ඔබේම නොමිලේ Gemini යතුරක් දැම්මොත් සිංහල උත්තර '
        'වඩා හොඳ වෙනවා.)';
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
  if (has(['gemini', 'යතුර', 'api key', 'key එක'])) {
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
  if (has(['ස්තූතියි', 'ස්තුතියි', 'thank'])) return SiIntent.thanks;
  if (has(['ආයුබෝවන්', 'හායි', 'hello', 'hi ', 'こんにちは']) ||
      lower.trim() == 'hi') {
    return SiIntent.greeting;
  }
  if (has(['වෙලාව', 'දිනය', 'අද කීයද', 'කීයටද', 'time', 'date'])) {
    return SiIntent.dateTime;
  }
  if (howToAnswerSi(q) != null && has(['කොහොමද', 'කරන්නේ', 'දාන්නේ', 'how'])) {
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
  ])) {
    return SiIntent.money;
  }
  if (has(['කාර්ය', 'tasks', 'task', 'අද වැඩ', 'වැඩ මොනවද'])) {
    return SiIntent.tasks;
  }
  if (has(['ලේඛන', 'document', 'කල් ඉකුත්', 'passport', 'විසා'])) {
    return SiIntent.documents;
  }
  if (isTranslationQuestion(q)) return SiIntent.translation;
  if (has(['වචනයක්', 'වචනය', 'තේරුම', 'word'])) {
    return SiIntent.studyWord;
  }
  if (has(['ජපන්', 'අධ්‍යාපන', 'පාඩම්', 'study', 'japanese'])) {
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
    'ජපන්වලින්', 'ජපන් වලින්', 'ජපන් භාෂාවෙන්', 'කියන්නෙ කොහොමද',
    'කියන්නේ කොහොමද', 'කියන්නෙ', 'කියන්නේ', 'කොහොමද කියන්නේ',
    'how do you say', 'how to say', 'in japanese', 'translate',
    'japan walin', 'japanwalin', 'kiyanna kohomada',
  ];
  return markers.any((m) => q.contains(m) || lower.contains(m));
}

/// Extracts the phrase the user wants translated, or null.
String? translationPhrase(String q) {
  var s = q.trim();
  for (final m in [
    'ජපන්වලින් කොහොමද', 'ජපන් වලින් කොහොමද', 'ජපන් භාෂාවෙන් කොහොමද',
    'කියන්නෙ කොහොමද', 'කියන්නේ කොහොමද', 'කියන්නෙ', 'කියන්නේ',
    'කොහොමද කියන්නේ', 'ජපන්වලින්', 'ජපන් වලින්', 'ජපන් භාෂාවෙන්',
    'how do you say', 'how to say', 'in japanese', 'translate',
  ]) {
    s = s.replaceAll(m, ' ');
    s = s.replaceAll(m.toLowerCase(), ' ');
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
    'ජීවන් වෙනවා': '生きる（いきる, ikiru）= ජීවත් වෙනවා (ජීවිතය තියෙනවා).\n'
        'දෛනික ජීවිතය ගත කරනවා නම්: 生活する（せいかつする, seikatsu suru）.\n'
        'උදා: 日本で生活しています。(Nihon de seikatsu shite imasu) = මම ජපානයේ ජීවත් වෙනවා.',
    'ජීවත් වෙනවා': '生きる（いきる, ikiru）= ජීවත් වෙනවා.\n'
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
