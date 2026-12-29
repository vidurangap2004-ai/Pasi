# Database

MyLife OS is offline-first. All user data lives in a single SQLite database
on the device, accessed through `sqflite`. The schema is explicit and
versioned in `lib/core/database.dart`; the current schema version is **1**.

> Deviation note: the original plan named Drift. v0.1 uses `sqflite` with a
> hand-written versioned schema and migrations instead. The path to Drift is
> at the end of this document.

## Core tables

These have purpose-built columns for their module:

| Table | Purpose |
|-------|---------|
| `profile` | The user's profile (single row) |
| `tasks` | Planner tasks |
| `reminders` | Planner reminders (linked to local notifications) |
| `transactions` | Finance income/expense transactions |
| `work_shifts` | Work & Career shifts |
| `documents` | Document records, including expiry dates |
| `study_progress` | Japanese Study progress, keyed by content item ID |
| `notifications` | Record of scheduled/fired local notifications |
| `ai_conversations` | AI Assistant conversation history (on-device) |
| `settings` | Key/value app settings (language, currency, preferences) |
| `audit_logs` | Append-only log of significant actions (e.g. restore, AI actions) |

## Generic record tables

Record-style modules share one table shape. The generic tables are:

`budgets`, `savings_goals`, `bills`, `salary_records`, `job_applications`,
`contacts`, `call_records`, `shopping_items`, `recipes`, `meal_plans`,
`pantry_items`, `habits`, `wellness_records`, `travel_plans`, `library_items`,
`communication_items`, `transport_routes`, `travel_history`, `purchases`,
`phone_integrations`.

Every generic table has the same columns:

| Column | Type | Notes |
|--------|------|-------|
| `id` | INTEGER PRIMARY KEY AUTOINCREMENT | |
| `title` | TEXT | Display name |
| `category` | TEXT | Module-specific grouping |
| `status` | TEXT | Module-specific lifecycle state |
| `amount` | REAL | Money/quantity where relevant (JPY by default) |
| `date` | TEXT | ISO-8601 date/datetime where relevant |
| `note` | TEXT | Free text |
| `extra` | TEXT | JSON object for module-specific fields |
| `created_at` | TEXT | ISO-8601 timestamp |
| `updated_at` | TEXT | ISO-8601 timestamp |

The `extra` JSON column lets a module store additional fields without a schema
migration for every new field. Fields that become central to queries or
sorting should be promoted to real columns in a later schema version.

## Indexes

Indexes exist on the columns used for date-ordered lists, status filtering,
and document expiry lookups (dates, status, expiry), so dashboard and planner
queries stay fast as data grows.

## Migrations

- The schema version is a single constant (`schemaVersion` in
  `lib/core/database.dart`), currently **1**.
- `onCreate` builds the v1 schema for fresh installs.
- `onUpgrade` contains ordered, versioned migration steps. v1 is the initial
  schema, so there are no upgrade steps yet.
- Rules for future migrations:
  - Add steps; never edit a released step.
  - Migrations must be **non-destructive**: `ALTER TABLE` / new tables / data
    transforms that preserve user data. Never drop a table containing user
    data as part of an upgrade.
  - Each step must work from every earlier released version (steps run in
    sequence).
  - A migration that cannot complete must leave the previous database intact
    rather than half-migrated.

## Backup and export

- **JSON export** serialises the database (with schema version metadata) to a
  file the user controls.
- **JSON restore** validates the file first (structure, schema version,
  expected tables). Only after validation does it ask for **explicit
  confirmation** to overwrite current data; cancelling leaves data untouched.
  A restore is recorded in `audit_logs`.
- **CSV export** writes tabular data (e.g. transactions) for spreadsheets.
  CSV is export-only; it is not a restore format.

Backup files contain personal data in plain form — there is no backup
encryption in v0.1. See [SECURITY_PRIVACY.md](SECURITY_PRIVACY.md).

## What is not in the database

- **API keys / secrets** are never stored in SQLite. Optional user-supplied
  keys go to `flutter_secure_storage` (Android Keystore-backed).
- **Passwords** for external services are never collected or stored at all
  (see [API_INTEGRATIONS.md](API_INTEGRATIONS.md), especially banking).
- Japanese study **content** ships with the app (`study_data.dart`); only
  **progress** is in the database.

## Migration path to Drift

If/when Drift is adopted:

1. Define Drift tables mirroring the v1 schema exactly (same table and column
   names) so the existing database file can be opened in place.
2. Set Drift's `schemaVersion` to match, and port each `onUpgrade` step to
   Drift's `MigrationStrategy` (`onUpgrade` with the same ordered steps).
3. Generate Drift code (`build_runner`) and replace the `sqflite` calls in
   `lib/core/database.dart` behind the same data-access interface, so feature
   code is unchanged.
4. Keep the generic-record pattern: model generic tables as Drift tables with
   the shared columns, with `extra` as a JSON text column (or a type
   converter).
5. Test upgrade from a real v1 database file (exported via JSON backup as a
   fixture) before shipping, and keep JSON backup/restore working across the
   change so users always have a way back.
