# Security & Privacy

MyLife OS v0.1 is local-first: your data stays on your device unless you
explicitly export it. This document states plainly what is protected, how,
and — just as important — what is **not** protected yet.

## Data handling in v0.1

- All module data (planner, finance, documents, study progress, etc.) is
  stored in a local SQLite database on the device. See
  [DATABASE.md](DATABASE.md).
- **No cloud sync, no account, no server.** v0.1 connects to no external
  service: no live transport, no email, no banking, no Health Connect, no
  cloud LLM. Nothing is uploaded anywhere by the app.
- Data leaves the device only when **you** export it (JSON backup or CSV
  export) and choose where the file goes.

## Secrets and API keys

- **No hardcoded secrets.** No API keys, tokens, or passwords are embedded in
  the source code.
- Optional user-supplied API keys (for future integrations, e.g. an LLM
  provider) are stored with `flutter_secure_storage`, which on Android is
  backed by the **Android Keystore**. Keys are never stored in SQLite, never
  included in JSON backups, and never written to logs.
- The app never asks for or stores passwords for external services. In
  particular, banking integration — if it ever happens — will only use
  legitimate bank/aggregator APIs with their own authorisation flow, never
  credential collection. See [API_INTEGRATIONS.md](API_INTEGRATIONS.md).

## Permissions

- Permissions are requested **just-in-time**, when a feature first needs them,
  not bundled at first launch.
- Notifications: the notification permission is requested when you first
  create a reminder. Scheduling is **inexact**, so the app does not request
  the exact-alarm permission. If permission is denied, the app says the
  reminder is not scheduled rather than claiming otherwise; a reminder is
  only reported as scheduled after the notification plugin confirms it.
- v0.1 requests no location, contacts, SMS, call-log, health, or storage-wide
  permissions. Modules like Phone Manager and Communication hold manual
  records only. Any future permission (e.g. Health Connect) will be opt-in
  and explained before it is requested.

## Backup and export safety

- JSON restore **validates** the file (structure and schema version) before
  touching current data, and requires **explicit confirmation** before
  overwriting. Cancelling leaves your data untouched.
- Restores and other significant actions are recorded in the `audit_logs`
  table.
- ⚠️ **Backup files are not encrypted in v0.1.** A JSON backup contains your
  personal data in plain, readable form. Anyone with the file can read it.
  Store backups in a private location and treat them like the data itself.
  The same applies to CSV exports.

## AI assistant privacy

- The v0.1 assistant runs **on-device** with rule-based logic over your local
  database. Conversations are stored locally in `ai_conversations` and are
  not sent anywhere.
- Creating data through the assistant (e.g. a task) passes a **confirmation
  gate**: you see and approve the action before it is written.
- If a cloud LLM is connected later with your own API key, only the data
  needed for a request should be sent, and actions such as sending, paying,
  deleting, sharing, or changing security settings will always require your
  explicit confirmation. See [AI_ARCHITECTURE.md](AI_ARCHITECTURE.md).

## Known gaps in v0.1

These are real limitations, stated so you can judge what to store in the app:

1. **No document encryption.** Document records (and the database generally)
   rely on Android's app sandbox and device encryption. There is no
   app-level encryption of documents or database contents yet.
2. **No biometric lock / app PIN.** Anyone who can unlock your phone can open
   the app and read its data.
3. **No encrypted backup.** See above — backup files are plain JSON.
4. **No remote wipe or account recovery**, because there is no account. If
   you lose the device and have no backup file, the data is gone. Export
   backups regularly and keep them somewhere safe.
5. **Device security is assumed.** A rooted or compromised device can read
   app data regardless of the measures above.

## Planned hardening (future, not in v0.1)

- Biometric/PIN app lock.
- Optional encrypted backup (password-derived key) and document encryption.
- Per-integration consent screens before any external service is connected,
  with the data shared shown explicitly.

## Reporting issues

This is a personal project at v0.1. If you find a security or privacy issue,
raise it with the project owner directly rather than sharing data samples
publicly.
