// On-device chat command parsing (MyLife Engine): Sinhala/English
// commands like "වියදම 500 කෑම දාන්න" become a proposed action that
// the user confirms in chat before anything is saved. Pure functions,
// unit-testable. No personal data leaves the device for parsing.
import 'logic.dart';

enum ChatActionKind {
  expense,
  income,
  plan,
  shift,
  note,
  shopping,
  reminder,
  deleteExpense,
  editExpense,
}

class ChatAction {
  const ChatAction({
    required this.kind,
    required this.title,
    required this.when,
    this.amount,
    this.category = 'Other',
    this.endWhen,
    this.hourlyWage = 0,
  });
  final ChatActionKind kind;
  final String title;
  final DateTime when;
  final double? amount;
  final String category;
  final DateTime? endWhen;
  final double hourlyWage;

  String get table => switch (kind) {
    ChatActionKind.expense || ChatActionKind.income => 'transactions',
    ChatActionKind.plan || ChatActionKind.reminder => 'tasks',
    ChatActionKind.shift => 'work_shifts',
    ChatActionKind.note => 'library_items',
    ChatActionKind.shopping => 'shopping_items',
    ChatActionKind.deleteExpense ||
    ChatActionKind.editExpense => 'transactions',
  };

  /// DB row matching the real table columns (Data Engine verify).
  Map<String, Object?> toRow() => switch (kind) {
    ChatActionKind.expense || ChatActionKind.income => {
      'type': kind == ChatActionKind.income ? 'income' : 'expense',
      'category': category,
      'title': title,
      'amount': amount ?? 0,
      'date': fmtDate(when),
      'note': 'AI chat',
      'account': 'Cash',
    },
    ChatActionKind.plan => {
      'kind': 'task',
      'title': title,
      'category': 'AI',
      'priority': 'medium',
      'status': 'pending',
      'due_at': when.toIso8601String(),
      'start_at': when.toIso8601String(),
      'recurrence': 'none',
      'reminder_offsets': '[]',
      'note': 'AI chat',
    },
    ChatActionKind.note => {
      'title': title,
      'category': 'Note',
      'status': 'saved',
      'note': title,
      'extra': '{"source":"AI chat"}',
    },
    ChatActionKind.shopping => {
      'title': title,
      'category': category,
      'status': 'pending',
      'amount': amount ?? 0,
      'note': 'AI chat',
    },
    ChatActionKind.reminder => {
      'kind': 'reminder',
      'title': title,
      'category': 'AI',
      'priority': 'high',
      'status': 'pending',
      'due_at': when.toIso8601String(),
      'start_at': when.toIso8601String(),
      'recurrence': 'none',
      'reminder_offsets': '[0]',
      'note': 'AI chat reminder',
    },
    ChatActionKind.deleteExpense || ChatActionKind.editExpense => {
      'type': 'expense',
      'category': category,
      'title': title,
      'amount': amount ?? 0,
      'date': fmtDate(when),
      'note': 'AI chat',
      'account': 'Cash',
    },
    ChatActionKind.shift => {
      'employer': title,
      'start_at': when.toIso8601String(),
      'end_at': (endWhen ?? when.add(const Duration(hours: 8)))
          .toIso8601String(),
      'hourly_wage': hourlyWage,
      'break_minutes': 0,
      'overtime': 0,
      'night': when.hour >= 22 || when.hour < 5 ? 1 : 0,
      'note': 'AI chat',
    },
  };

  String summarySi(String currency) {
    final date = fmtDate(when);
    final time =
        '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    return switch (kind) {
      ChatActionKind.expense =>
        'වියදම: ${formatMoney(amount ?? 0, currency)} — $title ($category), $date',
      ChatActionKind.income =>
        'ආදායම: ${formatMoney(amount ?? 0, currency)} — $title ($category), $date',
      ChatActionKind.plan => 'සැලසුම: $title — $date $time',
      ChatActionKind.shift =>
        'වැඩ මුරය: $title — $date $time සිට '
            '${(endWhen ?? when).hour.toString().padLeft(2, '0')}:'
            '${(endWhen ?? when).minute.toString().padLeft(2, '0')} දක්වා',
      ChatActionKind.note => 'සටහන: $title',
      ChatActionKind.shopping => 'සාප්පු ලැයිස්තුවට: $title',
      ChatActionKind.reminder => 'මතක් කිරීම: $title — $date $time',
      ChatActionKind.deleteExpense =>
        'මකන්න: වියදම ${formatMoney(amount ?? 0, currency)} — $title',
      ChatActionKind.editExpense =>
        'වෙනස් කරන්න: වියදම අලුත් ගාන ${formatMoney(amount ?? 0, currency)} — $title',
    };
  }
}

/// Saves a confirmed action via [insert] (table, row). Returns the
/// Sinhala confirmation text. Throws on failure so the UI can show the
/// real error — never silent (MyLife Core rule).
Future<String> saveChatAction(
  ChatAction action, {
  required Future<int> Function(String table, Map<String, Object?> row) insert,
  required String currency,
}) async {
  await insert(action.table, action.toRow());
  return 'Saved ✓ ${action.summarySi(currency)}';
}

const _categories = <String, List<String>>{
  'Food': [
    'කෑම',
    'ආහාර',
    'food',
    'lunch',
    'dinner',
    'breakfast',
    'රේමන්',
    'ramen',
  ],
  'Transport': [
    'ගමන්',
    'බස්',
    'කෝච්චි',
    'train',
    'bus',
    'transport',
    'පෙට්‍රල්',
  ],
  'Rent': ['කුලී', 'rent', 'ගෙවල් කුලිය'],
  'Bills': ['බිල්', 'bill', 'විදුලිය', 'වතුර බිල', 'phone', 'දුරකථන'],
  'Shopping': ['සාප්පු', 'shopping', 'ඇඳුම්', 'clothes'],
  'Health': ['බෙහෙත්', 'health', 'රෝහල', 'hospital', 'medicine'],
  'Entertainment': ['විනෝද', 'entertainment', 'movie', 'game'],
  'Salary': ['salary', 'වැටුප', 'වැටුප්', 'පඩිය'],
};

String _categoryFor(String q, {required bool income}) {
  final lower = q.toLowerCase();
  for (final e in _categories.entries) {
    if (e.value.any((w) => q.contains(w) || lower.contains(w))) return e.key;
  }
  return income ? 'Income' : 'Other';
}

double? _amount(String q) {
  // 1,000 / ¥500 / 500円 / 500.50 — first number that is not a time.
  final cleaned = q.replaceAllMapped(
    RegExp(r'(\d),(\d)'),
    (m) => '${m.group(1)}${m.group(2)}',
  );
  for (final m in RegExp(r'(\d+(?:\.\d+)?)').allMatches(cleaned)) {
    final after = cleaned.substring(m.end);
    if (after.startsWith(':') || after.startsWith('ට')) continue; // time
    final v = double.tryParse(m.group(1)!);
    if (v != null && v > 0 && v.isFinite) return v;
  }
  return null;
}

DateTime _dateFor(String q, DateTime now, {required bool defaultTomorrow}) {
  final lower = q.toLowerCase();
  final base = DateTime(now.year, now.month, now.day);
  if (q.contains('අනිද්දා') || lower.contains('day after tomorrow')) {
    return base.add(const Duration(days: 2));
  }
  if (q.contains('හෙට') || lower.contains('tomorrow')) {
    return base.add(const Duration(days: 1));
  }
  if (q.contains('අද') || lower.contains('today')) return base;
  return defaultTomorrow ? base.add(const Duration(days: 1)) : base;
}

/// Parses "9ට", "9:30ට", "උදේ 9", "හවස 5", "9am", "5 pm". Null if none
/// or invalid ("99:99ට" must not silently become a reminder days later
/// via DateTime normalisation).
(int, int)? _timeFor(String q) {
  final lower = q.toLowerCase();
  (int, int)? valid(int h, String? minute, {bool twelveHour = false}) {
    final min = int.tryParse(minute ?? '0') ?? 0;
    if (min > 59) return null;
    if (twelveHour ? (h < 1 || h > 12) : h > 23) return null;
    return (h, min);
  }

  var m = RegExp(r'(\d{1,2})(?::(\d{2}))?\s*(am|pm)').firstMatch(lower);
  if (m != null) {
    final base = valid(int.parse(m.group(1)!), m.group(2), twelveHour: true);
    if (base == null) return null;
    var h = base.$1;
    if (m.group(3) == 'pm' && h < 12) h += 12;
    if (m.group(3) == 'am' && h == 12) h = 0;
    return (h, base.$2);
  }
  m = RegExp(r'(\d{1,2})(?::(\d{2}))?\s*ට').firstMatch(q);
  if (m != null) {
    final base = valid(int.parse(m.group(1)!), m.group(2));
    if (base == null) return null;
    var h = base.$1;
    if ((q.contains('හවස') || q.contains('රාත්‍රී') || q.contains('දහවල්')) &&
        h < 12) {
      h += 12;
    }
    return (h, base.$2);
  }
  m = RegExp(r'(උදේ|හවස|දහවල්|රාත්‍රී)\s*(\d{1,2})(?::(\d{2}))?').firstMatch(q);
  if (m != null) {
    final base = valid(int.parse(m.group(2)!), m.group(3));
    if (base == null) return null;
    var h = base.$1;
    if (m.group(1) != 'උදේ' && h < 12) h += 12;
    return (h, base.$2);
  }
  return null;
}

String _cleanTitle(String q, List<String> remove) {
  var t = q;
  for (final w in remove) {
    t = t.replaceAll(w, ' ');
  }
  t = t
      .replaceAll(RegExp(r'[0-9,¥円:.]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return t;
}

/// Normalizes how Viduranga actually types: short, misspelled,
/// Sinhala+English mixed and Singlish (mata, eka, dannako...).
String normalizeChatInput(String q) {
  var t = ' ${q.trim()} ';
  const singlish = <String, String>{
    'mata': 'මට',
    'eka': 'එක',
    'ekak': 'එකක්',
    'dannako': 'දාන්න',
    'danna': 'දාන්න',
    'viyadama': 'වියදම',
    'viyadam': 'වියදම',
    'kaama': 'කෑම',
    'kama': 'කෑම',
    'heta': 'හෙට',
    'ada': 'අද',
    'kiyada': 'කීයද',
    'monawada': 'මොනවද',
    'aadayama': 'ආදායම',
    'adayama': 'ආදායම',
    'weda': 'වැඩ',
    'shift eka': 'shift එක',
    'plan eka': 'plan එක',
    'kohomada': 'කොහොමද',
    'kawadada': 'කවදාද',
    'gaman': 'ගමන්',
    'salli': 'සල්ලි',
    'padiya': 'පඩිය',
  };
  singlish.forEach((k, v) {
    t = t.replaceAll(RegExp('\\b$k\\b', caseSensitive: false), v);
  });
  const typos = <String, String>{
    'වියදන්': 'වියදම',
    'වියදමක්': 'වියදම',
    'අදයම': 'ආදායම',
    'දාන්නකො': 'දාන්න',
    'ප්ලෑන්': 'plan',
    'ශිෆ්ට්': 'shift',
    'සිප්ට්': 'shift',
    'ටාස්ක්': 'task',
    'කාර්යයක්': 'කාර්යය',
    'හෙටට': 'හෙට',
    'කියද': 'කීයද',
  };
  typos.forEach((k, v) => t = t.replaceAll(k, v));
  return t.trim();
}

/// Short clarifying question when a command is almost understood but
/// missing the key detail — ask instead of doing the wrong action.
String? chatClarification(String raw) {
  final q = normalizeChatInput(raw);
  final lower = q.toLowerCase();
  bool has(List<String> ws) =>
      ws.any((w) => q.contains(w) || lower.contains(w));
  final addVerb = has(['දාන්න', 'එකතු', 'add']);
  if (!addVerb) return null;
  if (has(['වියදම', 'expense']) && _amount(q) == null) {
    return 'වියදම කීයක්ද? උදාහරණයක්: "වියදම 500 කෑම දාන්න" කියලා කියන්න. 🌸';
  }
  if (has(['ආදායම', 'income', 'salary', 'පඩිය']) && _amount(q) == null) {
    return 'ආදායම කීයක්ද? උදාහරණයක්: "income 100000 salary දාන්න". 🌸';
  }
  return null;
}

/// Parses a chat command into a proposed action, or null when the
/// message is a question / general chat (handled elsewhere).
ChatAction? parseChatCommand(String raw, DateTime now) {
  final q = normalizeChatInput(raw);
  final lower = q.toLowerCase();
  bool has(List<String> ws) =>
      ws.any((w) => q.contains(w) || lower.contains(w));
  final isQuestion = has(['කීයද', 'කොහොමද', 'මොනවද', 'කවදාද', '?']);
  final addVerb = has(['දාන්න', 'එකතු', 'add', 'record', 'දාන්නකෝ', 'save']);

  // --- Shift ---
  if (has(['shift', 'ෂිෆ්ට්', 'වැඩ මුරය', 'වැඩමුරය']) &&
      (addVerb || has(['ඇති', 'තියෙනවා']))) {
    final date = _dateFor(q, now, defaultTomorrow: true);
    var startH = 9, startM = 0, endH = 17, endM = 0;
    final range = RegExp(
      r'(\d{1,2})(?::(\d{2}))?\s*(?:-|–|ඉඳන්|සිට|to)\s*(\d{1,2})(?::(\d{2}))?',
    ).firstMatch(q);
    final rangeValid =
        range != null &&
        int.parse(range.group(1)!) <= 23 &&
        int.parse(range.group(3)!) <= 23 &&
        (int.tryParse(range.group(2) ?? '0') ?? 0) <= 59 &&
        (int.tryParse(range.group(4) ?? '0') ?? 0) <= 59;
    if (rangeValid) {
      startH = int.parse(range.group(1)!);
      startM = int.tryParse(range.group(2) ?? '0') ?? 0;
      endH = int.parse(range.group(3)!);
      endM = int.tryParse(range.group(4) ?? '0') ?? 0;
      if (endH <= startH && endH < 12) endH += 12; // 9-5 => 9:00-17:00
    } else {
      final t = _timeFor(q);
      if (t != null) {
        startH = t.$1;
        startM = t.$2;
        endH = startH + 8;
        endM = startM;
      }
    }
    var start = DateTime(date.year, date.month, date.day, startH, startM);
    var end = DateTime(date.year, date.month, date.day, endH % 24, endM);
    if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
    final wageMatch = RegExp(r'පැයට\s*([\d,]+)').firstMatch(q);
    final parsedWage = wageMatch == null
        ? 0.0
        : double.tryParse(wageMatch.group(1)!.replaceAll(',', '')) ?? 0;
    final wage = parsedWage.isFinite ? parsedWage : 0.0;
    var employer = _cleanTitle(q, [
      'shift',
      'ෂිෆ්ට්',
      'වැඩ මුරය',
      'වැඩමුරය',
      'දාන්න',
      'එකතු කරන්න',
      'add',
      'හෙට',
      'අද',
      'අනිද්දා',
      'tomorrow',
      'today',
      'එකක්',
      'එක',
      'පැයට',
      'ඉඳන්',
      'සිට',
      'වෙනකම්',
      'දක්වා',
      'ට',
    ]);
    if (employer.isEmpty) employer = 'Work';
    return ChatAction(
      kind: ChatActionKind.shift,
      title: employer,
      when: start,
      endWhen: end,
      hourlyWage: wage,
    );
  }

  // --- Delete / edit expense ---
  if (has(['මකන්න', 'delete', 'අයින් කරන්න']) &&
      has(['වියදම', 'expense', 'අන්තිම'])) {
    return ChatAction(
      kind: ChatActionKind.deleteExpense,
      title:
          _cleanTitle(q, [
            'මකන්න',
            'delete',
            'අයින් කරන්න',
            'වියදම',
            'expense',
            'අන්තිම',
            'එක',
            'එකක්',
          ]).isEmpty
          ? 'අන්තිම වියදම'
          : _cleanTitle(q, [
              'මකන්න',
              'delete',
              'අයින් කරන්න',
              'වියදම',
              'expense',
              'එක',
              'එකක්',
            ]),
      when: now,
      amount: _amount(q),
      category: _categoryFor(q, income: false),
    );
  }
  if (has(['වෙනස් කරන්න', 'edit', 'හදන්න']) &&
      has(['වියදම', 'expense']) &&
      _amount(q) != null) {
    return ChatAction(
      kind: ChatActionKind.editExpense,
      title: 'අන්තිම වියදම',
      when: now,
      amount: _amount(q),
      category: _categoryFor(q, income: false),
    );
  }
  // --- Note ---
  if (has(['සටහන', 'note']) && addVerb && !isQuestion) {
    var title = q
        .replaceAll(
          RegExp(r'(සටහනක්|සටහන|note එකක්|note|දාන්න|එකතු කරන්න|add)'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) title = 'Note';
    return ChatAction(kind: ChatActionKind.note, title: title, when: now);
  }
  // --- Shopping item ---
  if (has([
        'සාප්පු',
        'shopping list',
        'shopping එකට',
        'ගන්න ඕනේ',
        'ගන්න ඕනි',
      ]) &&
      (addVerb || has(['ගන්න'])) &&
      !isQuestion) {
    var title = _cleanTitle(q, [
      'සාප්පු',
      'shopping list',
      'shopping',
      'ලැයිස්තුවට',
      'එකට',
      'දාන්න',
      'එකතු කරන්න',
      'add',
      'ගන්න ඕනේ',
      'ගන්න ඕනි',
      'ගන්න',
      'එකක්',
      'එක',
    ]);
    if (title.isEmpty) title = 'Item';
    return ChatAction(
      kind: ChatActionKind.shopping,
      title: title,
      when: now,
      category: _categoryFor(q, income: false),
    );
  }
  // --- Reminder (before plan: මතක් කරන්න) ---
  if (has(['මතක් කරන්න', 'remind', 'reminder එකක්']) && !isQuestion) {
    final date = _dateFor(q, now, defaultTomorrow: false);
    final t = _timeFor(q) ?? (9, 0);
    var title = _cleanTitle(q, [
      'මතක් කරන්න',
      'remind',
      'reminder',
      'දාන්න',
      'එකක්',
      'එක',
      'හෙට',
      'අද',
      'උදේ',
      'හවස',
      'දහවල්',
      'රාත්‍රී',
      'ට',
    ]);
    if (title.isEmpty) title = 'Reminder';
    var when = DateTime(date.year, date.month, date.day, t.$1, t.$2);
    if (when.isBefore(now) && !has(['හෙට', 'tomorrow'])) {
      when = when.add(const Duration(days: 1));
    }
    return ChatAction(kind: ChatActionKind.reminder, title: title, when: when);
  }

  // --- Money ---
  final amount = _amount(q);
  final incomeWords = [
    'ආදායම',
    'ආදායම්',
    'income',
    'salary',
    'වැටුප',
    'පඩිය',
    'ලැබුණා',
  ];
  final expenseWords = [
    'වියදම',
    'වියදම්',
    'expense',
    'spent',
    'ගෙව්වා',
    'ගත්තා',
  ];
  if (amount != null && !isQuestion) {
    if (has(incomeWords) && (addVerb || has(['salary', 'වැටුප', 'පඩිය']))) {
      final cat = _categoryFor(q, income: true);
      var title = _cleanTitle(q, [
        ...incomeWords,
        'දාන්න',
        'එකතු කරන්න',
        'add',
        'record',
        'එකක්',
        'එක',
      ]);
      if (title.isEmpty) title = cat;
      return ChatAction(
        kind: ChatActionKind.income,
        title: title,
        when: _dateFor(q, now, defaultTomorrow: false),
        amount: amount,
        category: cat,
      );
    }
    if (has(expenseWords) || (addVerb && has(['කෑම', 'food']))) {
      final cat = _categoryFor(q, income: false);
      var title = _cleanTitle(q, [
        ...expenseWords,
        'දාන්න',
        'එකතු කරන්න',
        'add',
        'record',
        'එකක්',
        'එක',
      ]);
      if (title.isEmpty) title = cat;
      return ChatAction(
        kind: ChatActionKind.expense,
        title: title,
        when: _dateFor(q, now, defaultTomorrow: false),
        amount: amount,
        category: cat,
      );
    }
  }

  // --- Plan / task ---
  if (has(['plan', 'සැලසුම', 'කාර්යය', 'task', 'reminder', 'මතක් කිරීම']) &&
      addVerb &&
      !isQuestion) {
    final date = _dateFor(q, now, defaultTomorrow: true);
    final t = _timeFor(q) ?? (9, 0);
    var title = _cleanTitle(q, [
      'plan',
      'සැලසුම',
      'කාර්යය',
      'task',
      'reminder',
      'මතක් කිරීම',
      'දාන්න',
      'එකතු කරන්න',
      'add',
      'හෙට',
      'අද',
      'අනිද්දා',
      'tomorrow',
      'today',
      'එකක්',
      'එක',
      'උදේ',
      'හවස',
      'දහවල්',
      'රාත්‍රී',
      'ට',
    ]);
    if (title.isEmpty) title = 'Plan / සැලසුම';
    return ChatAction(
      kind: ChatActionKind.plan,
      title: title,
      when: DateTime(date.year, date.month, date.day, t.$1, t.$2),
    );
  }
  return null;
}
