"""Checks that need no Flutter SDK: the real schema SQL, and translation keys."""
import pathlib, re, sqlite3

root = pathlib.Path(__file__).resolve().parent.parent
db = sqlite3.connect(':memory:')
db.executescript((root / 'lib/core/database/schema.drift').read_text())

add = 'INSERT INTO tasks (title, priority, due_date, created_at, updated_at) VALUES (?,?,?,0,0)'
db.execute(add, ('ok', 1, '2027-01-05'))
db.execute(add, ('no date', 1, None))
for bad in [('  ', 1, None), ('x', 3, None), ('x', 1, '5/1/2027'), (None, 1, None)]:
    try:
        db.execute(add, bad)
        raise SystemExit(f'constraint let through {bad}')
    except sqlite3.IntegrityError:
        pass
print('schema: valid, 4 bad rows rejected')

strings = (root / 'lib/core/l10n/strings.dart').read_text()
blocks = dict(re.findall(r"  '(en|si|ja)': \{\n(.*?)\n  \},", strings, re.S))
keys = {c: set(re.findall(r"^    '(\w+)':", b, re.M)) for c, b in blocks.items()}
assert len(keys) == 3 and keys['en'] == keys['si'] == keys['ja']
source = ''.join(p.read_text() for p in (root / 'lib').rglob('*.dart'))
used = set(re.findall(r"\.tr\('(\w+)'\)", source))
assert used <= keys['en'], used - keys['en']
print(f"strings: {len(keys['en'])} keys in all 3 languages, {len(used)} direct uses resolve")
