# MyLife OS

**One App. One Life. Complete Control.**

MyLife OS is a single, unified, Android-first Flutter app for personal life
management in Japan. It is **offline-first**: your data lives in a local SQLite
database on your device, and the app is fully usable without an account, a
server, or a network connection.

- **Version:** 0.1.0 (see [RELEASE_NOTES.md](RELEASE_NOTES.md))
- **Default UI language:** Sinhala (සිංහල). English and Japanese are selectable
  in Settings.
- **Default currency:** Japanese yen (JPY).
- **Platform:** Android (Flutter, Material 3). Other platforms are not a
  v0.1 target.

## The 16 modules

All modules live in one app and share one database, one settings store, and
one notification system:

| # | Module | What it covers in v0.1 |
|---|--------|------------------------|
| 1 | Dashboard | At-a-glance summary pulled from the local database |
| 2 | Planner | Tasks and reminders, with local notifications |
| 3 | Finance | Transactions, budgets, savings goals, bills, salary records and a salary estimator (estimate only, see below) |
| 4 | Japanese Study | Kana chart, starter vocabulary/grammar/kanji, N5–N1 structure, study progress |
| 5 | Documents | Document records with expiry tracking |
| 6 | Work & Career | Work shifts, salary records, job applications |
| 7 | Transport | Manual transport routes and travel history (no live data in v0.1) |
| 8 | Food & Shopping | Shopping items, recipes, meal plans, pantry items, purchases |
| 9 | Wellness | Habits and wellness records (manual entry; no Health Connect yet) |
| 10 | Phone Manager | Phone-integration records, contacts, call records (manual) |
| 11 | Communication | Communication items (manual records; no email/messaging sync yet) |
| 12 | Personal Library | Library items |
| 13 | Travel | Travel plans and travel history |
| 14 | Analytics | Summaries computed from local data |
| 15 | AI Assistant | On-device, rule-based assistant over your local data (no cloud LLM connected) |
| 16 | Settings | Language, currency, profile, backup/restore, optional API keys |

## Honest scope of v0.1

What v0.1 **is**: a working local-first foundation — one app, 16 modules, a
versioned SQLite schema, local notifications, JSON backup/restore, CSV export,
and a starter Japanese dataset.

What v0.1 **is not** (yet):

- No live transport data, no bank connection, no email sync, no Health
  Connect, no cloud sync, and no cloud AI. Each of these needs credentials,
  accounts, or decisions from the user first — see
  [docs/API_INTEGRATIONS.md](docs/API_INTEGRATIONS.md).
- The Japanese content is an **original starter dataset** (kana chart, ~32
  vocabulary items, 11 grammar points, 20 kanji, N5–N1 structure). It is
  **not** a complete JLPT curriculum, and there is no stroke-order data yet.
  Licensed data can be imported later using the format in
  [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#japanese-study-data-and-import-format).
- The finance salary estimator produces an **estimate only**, based on
  deduction rates you configure. It is not payroll, tax, or financial advice.
- Documents are stored as records; there is **no document encryption and no
  biometric lock yet**. See
  [docs/SECURITY_PRIVACY.md](docs/SECURITY_PRIVACY.md).

## Backup and export

- **JSON export/restore** of the local database. Restore validates the file
  first and requires explicit confirmation before overwriting existing data.
- **CSV export** for tabular data (e.g. transactions) for use in spreadsheets.

Treat backup files as sensitive: they contain your personal data in plain
form. Store them somewhere private.

## Getting started

Prerequisites and full instructions are in
[docs/BUILDING.md](docs/BUILDING.md). In short:

```sh
flutter pub get
flutter analyze
flutter test
flutter run            # or: flutter build apk --debug
```

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — app structure, state
  management, notifications, Japanese data import format
- [docs/DATABASE.md](docs/DATABASE.md) — SQLite schema, migrations, backup
  format, and the path to Drift
- [docs/SECURITY_PRIVACY.md](docs/SECURITY_PRIVACY.md) — data handling,
  secrets, permissions, and known gaps
- [docs/API_INTEGRATIONS.md](docs/API_INTEGRATIONS.md) — external services:
  what each needs, costs, permissions, and limits
- [docs/AI_ARCHITECTURE.md](docs/AI_ARCHITECTURE.md) — the on-device
  assistant today, and how a user-supplied LLM key would plug in later
- [docs/BUILDING.md](docs/BUILDING.md) — toolchain, build, signing, CI
- [RELEASE_NOTES.md](RELEASE_NOTES.md) — what v0.1.0 does and does not do

## Project status

v0.1.0 is the first release. Test and build verification results for this
release are tracked in the release notes; nothing here should be read as a
claim that a particular build has passed until those results are recorded.
