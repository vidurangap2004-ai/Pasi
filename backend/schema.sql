-- MyLife Connect — Cloudflare D1 schema.
-- Apply once:  wrangler d1 execute mylife-connect --remote --file=./schema.sql
-- Retention: answered questions/answers and reports older than 90 days,
-- management rows older than 30 days, expired suggestions — deleted by the
-- Worker's scheduled (cron) handler. See README.md.

CREATE TABLE IF NOT EXISTS questions (
  id          TEXT PRIMARY KEY,          -- client-generated UUID (idempotency)
  question    TEXT NOT NULL,
  context     TEXT,                      -- optional short summary the user chose to send
  status      TEXT NOT NULL DEFAULT 'pending',  -- pending | answered
  created_at  TEXT NOT NULL,             -- ISO-8601 UTC
  answered_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_questions_status ON questions(status, created_at);

CREATE TABLE IF NOT EXISTS answers (
  id          TEXT PRIMARY KEY,
  question_id TEXT NOT NULL REFERENCES questions(id),
  answer      TEXT NOT NULL,
  created_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_answers_created ON answers(created_at);

CREATE TABLE IF NOT EXISTS reports (
  id          TEXT PRIMARY KEY,          -- client-generated UUID (idempotency)
  kind        TEXT NOT NULL DEFAULT 'problem',  -- problem | error | crash | network
  app_version TEXT,
  summary     TEXT NOT NULL,             -- no personal data
  detail      TEXT,                      -- sanitized error log summary
  created_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_reports_created ON reports(created_at);

CREATE TABLE IF NOT EXISTS management (
  id               TEXT PRIMARY KEY,
  app_version      TEXT,
  blueprint_version TEXT,
  modules_json     TEXT,                 -- module status summary only
  ai_status_json   TEXT,                 -- provider status summary only
  error_summary    TEXT,
  last_sync_at     TEXT,
  created_at       TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_management_created ON management(created_at);

CREATE TABLE IF NOT EXISTS suggestions (
  id          TEXT PRIMARY KEY,
  title       TEXT NOT NULL,
  body        TEXT NOT NULL,
  reason      TEXT,
  created_at  TEXT NOT NULL,
  expires_at  TEXT
);
CREATE INDEX IF NOT EXISTS idx_suggestions_created ON suggestions(created_at);
