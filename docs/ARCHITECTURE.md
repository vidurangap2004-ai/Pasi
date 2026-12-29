# Architecture
- Feature-first: `lib/features/<feature>`, shared code in `lib/core`.
- Data flow: screen -> Riverpod provider -> repository -> Drift -> SQLite.
  A separate domain layer will be added where there are business rules
  (salary estimates, review scheduling).
- Schema: `lib/core/database/schema.drift`, version 1. Only tables in use exist.
  Each new module adds its tables, a `schemaVersion` bump, an `onUpgrade` step
  and a migration test.
- Permissions requested by the app: none.
- External services: none. The AI assistant and Japan transit search will need
  paid or licensed APIs; keys must stay on a server, never inside the APK.

## Next
1. Events and reminders (notification permission, reboot and timezone handling).
2. Release signing, then export and backup.
3. Finance Manager.
