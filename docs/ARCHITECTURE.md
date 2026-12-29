# Architecture

MyLife OS v0.1 is a single Flutter app (Android-first, Material 3) with 16
modules sharing one local database. It is offline-first: no feature in v0.1
requires a network connection, an account, or a server.

## Principles

1. **One app, one database.** Modules are views over shared local data, not
   separate apps or separate stores.
2. **Offline-first.** SQLite on the device is the source of truth. External
   services (transport, email, banking, health, cloud, LLM) are future,
   optional integrations — see [API_INTEGRATIONS.md](API_INTEGRATIONS.md).
3. **Sinhala first.** Sinhala is the default UI language; English and Japanese
   are selectable. JPY is the default currency.
4. **Honest capability claims.** The UI only claims something happened (e.g. a
   notification was scheduled) when the underlying plugin confirms it.
5. **No hardcoded secrets.** Optional user-supplied API keys go in secure
   storage, never in source code (see
   [SECURITY_PRIVACY.md](SECURITY_PRIVACY.md)).

## Tech stack

| Concern | Choice |
|---------|--------|
| UI | Flutter, Material 3 |
| State management | Riverpod |
| Local database | SQLite via `sqflite`, explicit versioned schema + migrations (schema v1) |
| Notifications | `flutter_local_notifications` + `timezone`, inexact scheduling |
| Secure storage | `flutter_secure_storage` (Android Keystore-backed) for optional API keys |
| Backup | JSON export/restore (validated, confirmed overwrite), CSV export |

### Deviation: sqflite instead of Drift

The original plan named Drift. v0.1 deliberately uses `sqflite` with an
explicit, hand-written, versioned schema and migration steps in
`lib/core/database.dart`. This keeps the first release free of code-generation
setup while preserving the properties that matter: a versioned schema,
non-destructive migrations, and a single data-access layer.

The migration path to Drift is documented in
[DATABASE.md](DATABASE.md#migration-path-to-drift). Because all SQL lives
behind the data layer in `lib/core/database.dart`, swapping the engine later
does not require rewriting feature code.

## Code layout

```
lib/
  main.dart                 App entry point, theme, navigation shell
  core/
    app_state.dart          Riverpod providers / app-level state
    database.dart           SQLite schema v1, migrations, data access, backup
    l10n.dart               Sinhala (default) / English / Japanese strings
    logic.dart              Pure business logic (kept unit-testable)
    notifications.dart      Local notification scheduling wrapper
  features/
    dashboard.dart          Dashboard + analytics summaries
    planner.dart            Planner (tasks, reminders)
    finance.dart            Finance (transactions, budgets, salary estimator)
    study.dart              Japanese Study UI
    study_data.dart         Original starter dataset (see below)
    generic_module.dart     Shared list/detail UI for record-style modules
    modules.dart            Module definitions wiring the 16 modules together
    ai_settings.dart        AI Assistant + Settings UI
test/
  logic_test.dart           Unit tests for pure logic
  widget_test.dart          Widget smoke test
```

## The 16 modules

Dashboard, Planner, Finance, Japanese Study, Documents, Work & Career,
Transport, Food & Shopping, Wellness, Phone Manager, Communication, Personal
Library, Travel, Analytics, AI Assistant, Settings.

Modules with bespoke behaviour (Dashboard, Planner, Finance, Japanese Study,
AI Assistant, Settings) have dedicated screens. Record-style modules (e.g.
library items, shopping items, travel plans) share the generic module UI over
generic record tables — see [DATABASE.md](DATABASE.md). This keeps behaviour
consistent and makes adding a record type a data definition, not a new screen.

## State management

Riverpod providers in `lib/core/app_state.dart` expose app state (profile,
settings, language, currency) and database-backed data to the UI. Feature
screens read/write through the data layer; they do not open the database
directly. Pure calculations (totals, estimates, date logic) live in
`lib/core/logic.dart` so they can be unit-tested without Flutter bindings.

## Localisation

UI strings live in `lib/core/l10n.dart` for Sinhala (default), English, and
Japanese. The selected language is stored in the `settings` table and applied
app-wide. Japanese Study content additionally carries Sinhala and English
support text for learners.

## Notifications

- Implemented with `flutter_local_notifications` and `timezone` so reminders
  fire at the correct local time.
- Scheduling is **inexact** (no exact-alarm permission). Reminders may be
  delivered slightly late by Android's battery management; this is an
  accepted v0.1 trade-off to avoid a sensitive permission.
- The notification permission is requested **just-in-time** — when the user
  first creates something that needs a notification, not at first launch.
- The app only reports a reminder as scheduled after the plugin confirms
  scheduling. If permission is denied or scheduling fails, the UI says so
  instead of pretending.

## Japanese study data and import format

v0.1 ships an **original starter dataset** in `lib/features/study_data.dart`:
a kana chart, ~32 vocabulary items, 11 grammar points, and 20 kanji, organised
under an N5–N1 level structure. It is a starting point for the study UI and
progress tracking — it is **not** a complete JLPT curriculum, and it contains
**no stroke-order data**.

Progress is stored per item in the `study_progress` table, independent of the
content dataset, so content can be replaced or extended without losing
progress for items that keep their IDs.

### Importing licensed data

When licensed JLPT data is available, it should be imported in this JSON
format (one file per level, or one file with all levels):

```json
{
  "format": "mylife-os-japanese",
  "version": 1,
  "level": "N5",
  "source": "Name of the licensed dataset and licence reference",
  "vocabulary": [
    {
      "id": "n5-vocab-0001",
      "word": "水",
      "reading": "みず",
      "romaji": "mizu",
      "meaning_en": "water",
      "meaning_si": "වතුර",
      "example_jp": "水をください。",
      "example_en": "Water, please.",
      "example_si": "වතුර දෙන්න."
    }
  ],
  "grammar": [
    {
      "id": "n5-grammar-0001",
      "pattern": "〜は〜です",
      "meaning_en": "A is B",
      "meaning_si": "A යනු B ය",
      "example_jp": "私は学生です。",
      "example_en": "I am a student.",
      "example_si": "මම ශිෂ්‍යයෙකි."
    }
  ],
  "kanji": [
    {
      "id": "n5-kanji-0001",
      "character": "水",
      "on_readings": ["スイ"],
      "kun_readings": ["みず"],
      "meaning_en": "water",
      "meaning_si": "වතුර",
      "stroke_count": 4,
      "stroke_order": null
    }
  ]
}
```

Rules:

- `id` values must be stable and unique; `study_progress` keys off them.
- `source` must name the dataset and its licence. Only import data the user
  is licensed to use.
- `stroke_order` is reserved for future stroke-order data (e.g. an ordered
  list of stroke paths); it is `null`/absent in v0.1.
- Import must validate the file (`format`, `version`, required fields) before
  writing anything, and must not delete existing progress.

## Backup and restore

JSON export serialises the database tables; restore validates the structure
and schema version, then requires explicit user confirmation before
overwriting current data. CSV export is provided for tabular data. Details in
[DATABASE.md](DATABASE.md#backup-and-export).

## Future directions (not in v0.1)

Live transport, Gmail, banking, Health Connect, cloud sync, and a cloud LLM
are designed-for but **not connected**. Each needs user-supplied credentials
or decisions; see [API_INTEGRATIONS.md](API_INTEGRATIONS.md) and
[AI_ARCHITECTURE.md](AI_ARCHITECTURE.md). Document encryption and biometric
lock are also future work — see
[SECURITY_PRIVACY.md](SECURITY_PRIVACY.md#known-gaps-in-v01).
