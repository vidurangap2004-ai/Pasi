// MyLife Connect — Cloudflare Worker + D1 gateway (blueprint §2.2–2.8).
//
// This is OUR OWN backend. It does not connect to Muse directly: Muse
// checks the queue at scheduled times with MUSE_API_KEY and posts answers
// back; the app syncs them into chat labelled "Muse". Instant answers
// still come from the app's own AI. Nothing here is live.
//
// Secrets (set in the Cloudflare dashboard, NEVER in chat or in code):
//   DEVICE_TOKEN  — the app sends it as  Authorization: Bearer <token>
//   MUSE_API_KEY  — Muse sends it as    Authorization: Bearer <key>
// Binding: DB (D1 database "mylife-connect").

const MAX_BODY = 32 * 1024; // 32 KiB request cap
const LIMITS = { question: 4000, context: 2000, answer: 8000, summary: 1000, detail: 8000, title: 200, body: 4000, reason: 500 };

function json(status, data) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}
const err = (status, message) => json(status, { ok: false, error: message });
const nowIso = () => new Date().toISOString();
const uuid = () => crypto.randomUUID();

// Constant-time compare so tokens can't be guessed by timing.
function safeEqual(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
function authorized(request, secret) {
  if (!secret) return false; // fail closed if the secret was never set
  const header = request.headers.get('authorization') || '';
  return header.startsWith('Bearer ') && safeEqual(header.slice(7), secret);
}

async function readJson(request) {
  const text = await request.text();
  if (text.length > MAX_BODY) throw new Error('too_large');
  if (!text) return {};
  const parsed = JSON.parse(text); // throws on invalid JSON
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) throw new Error('bad_json');
  return parsed;
}
function reqString(body, field, max) {
  const v = body[field];
  if (typeof v !== 'string' || v.trim() === '') return null;
  return v.trim().slice(0, max);
}
function optString(body, field, max) {
  const v = body[field];
  return typeof v === 'string' && v.trim() !== '' ? v.trim().slice(0, max) : null;
}
function optId(body) {
  const v = body.id;
  return typeof v === 'string' && /^[A-Za-z0-9-]{8,64}$/.test(v) ? v : uuid();
}
function sinceParam(url) {
  const s = url.searchParams.get('since');
  return s && !Number.isNaN(Date.parse(s)) ? new Date(s).toISOString() : '1970-01-01T00:00:00.000Z';
}
const limitParam = (url) => Math.min(Math.max(parseInt(url.searchParams.get('limit') || '50', 10) || 50, 1), 200);

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, '') || '/';
    const method = request.method;

    if (path === '/' || path === '/health') return json(200, { ok: true, service: 'mylife-connect' });

    const isMuse = path.startsWith('/v1/muse/');
    const isApp = path.startsWith('/v1/') && !isMuse;
    if (!isApp && !isMuse) return err(404, 'not found');
    if (!authorized(request, isMuse ? env.MUSE_API_KEY : env.DEVICE_TOKEN)) return err(401, 'unauthorized');

    try {
      // ---- App (device token) ----
      if (isApp && method === 'POST' && path === '/v1/questions') {
        const body = await readJson(request);
        const question = reqString(body, 'question', LIMITS.question);
        if (!question) return err(400, 'question is required');
        const id = optId(body);
        await env.DB.prepare(
          'INSERT OR IGNORE INTO questions (id, question, context, status, created_at) VALUES (?, ?, ?, ?, ?)',
        ).bind(id, question, optString(body, 'context', LIMITS.context), 'pending', nowIso()).run();
        return json(201, { ok: true, id, status: 'pending' });
      }
      if (isApp && method === 'GET' && path === '/v1/answers') {
        const { results } = await env.DB.prepare(
          `SELECT a.id, a.question_id, a.answer, a.created_at, q.question
             FROM answers a JOIN questions q ON q.id = a.question_id
            WHERE a.created_at > ? ORDER BY a.created_at ASC LIMIT ?`,
        ).bind(sinceParam(url), limitParam(url)).all();
        return json(200, { ok: true, answers: results, server_time: nowIso() });
      }
      if (isApp && method === 'POST' && path === '/v1/reports') {
        const body = await readJson(request);
        const summary = reqString(body, 'summary', LIMITS.summary);
        if (!summary) return err(400, 'summary is required');
        const kind = ['problem', 'error', 'crash', 'network'].includes(body.kind) ? body.kind : 'problem';
        const id = optId(body);
        await env.DB.prepare(
          'INSERT OR IGNORE INTO reports (id, kind, app_version, summary, detail, created_at) VALUES (?, ?, ?, ?, ?, ?)',
        ).bind(id, kind, optString(body, 'app_version', 40), summary, optString(body, 'detail', LIMITS.detail), nowIso()).run();
        return json(201, { ok: true, id });
      }
      if (isApp && method === 'POST' && path === '/v1/management') {
        const body = await readJson(request);
        // Summaries only — never personal record contents (blueprint §2.7).
        const id = optId(body);
        await env.DB.prepare(
          `INSERT OR IGNORE INTO management
             (id, app_version, blueprint_version, modules_json, ai_status_json, error_summary, last_sync_at, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
        ).bind(
          id,
          optString(body, 'app_version', 40),
          optString(body, 'blueprint_version', 40),
          optString(body, 'modules_json', LIMITS.detail),
          optString(body, 'ai_status_json', LIMITS.detail),
          optString(body, 'error_summary', LIMITS.summary),
          optString(body, 'last_sync_at', 40),
          nowIso(),
        ).run();
        return json(201, { ok: true, id });
      }
      if (isApp && method === 'GET' && path === '/v1/suggestions') {
        const { results } = await env.DB.prepare(
          `SELECT id, title, body, reason, created_at, expires_at FROM suggestions
            WHERE created_at > ? AND (expires_at IS NULL OR expires_at > ?)
            ORDER BY created_at ASC LIMIT ?`,
        ).bind(sinceParam(url), nowIso(), limitParam(url)).all();
        return json(200, { ok: true, suggestions: results, server_time: nowIso() });
      }

      // ---- Muse (API key, scheduled checks — not live) ----
      if (isMuse && method === 'GET' && path === '/v1/muse/queue') {
        const questions = (await env.DB.prepare(
          "SELECT id, question, context, created_at FROM questions WHERE status = 'pending' ORDER BY created_at ASC LIMIT ?",
        ).bind(limitParam(url)).all()).results;
        const management = (await env.DB.prepare(
          'SELECT * FROM management ORDER BY created_at DESC LIMIT 1',
        ).all()).results[0] || null;
        return json(200, { ok: true, questions, management, server_time: nowIso() });
      }
      if (isMuse && method === 'POST' && path === '/v1/muse/answers') {
        const body = await readJson(request);
        const questionId = reqString(body, 'question_id', 64);
        const answer = reqString(body, 'answer', LIMITS.answer);
        if (!questionId || !answer) return err(400, 'question_id and answer are required');
        const q = await env.DB.prepare('SELECT id FROM questions WHERE id = ?').bind(questionId).first();
        if (!q) return err(404, 'question not found');
        const id = uuid();
        const at = nowIso();
        await env.DB.batch([
          env.DB.prepare('INSERT INTO answers (id, question_id, answer, created_at) VALUES (?, ?, ?, ?)').bind(id, questionId, answer, at),
          env.DB.prepare("UPDATE questions SET status = 'answered', answered_at = ? WHERE id = ?").bind(at, questionId),
        ]);
        return json(201, { ok: true, id, question_id: questionId });
      }
      if (isMuse && method === 'POST' && path === '/v1/muse/suggestions') {
        const body = await readJson(request);
        const title = reqString(body, 'title', LIMITS.title);
        const text = reqString(body, 'body', LIMITS.body);
        if (!title || !text) return err(400, 'title and body are required');
        const id = optId(body);
        const expires = typeof body.expires_at === 'string' && !Number.isNaN(Date.parse(body.expires_at))
          ? new Date(body.expires_at).toISOString() : null;
        await env.DB.prepare(
          'INSERT OR IGNORE INTO suggestions (id, title, body, reason, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?)',
        ).bind(id, title, text, optString(body, 'reason', LIMITS.reason), nowIso(), expires).run();
        return json(201, { ok: true, id });
      }
      if (isMuse && method === 'GET' && path === '/v1/muse/reports') {
        const { results } = await env.DB.prepare(
          'SELECT id, kind, app_version, summary, detail, created_at FROM reports WHERE created_at > ? ORDER BY created_at ASC LIMIT ?',
        ).bind(sinceParam(url), limitParam(url)).all();
        return json(200, { ok: true, reports: results, server_time: nowIso() });
      }

      return err(404, 'not found');
    } catch (e) {
      if (e && e.message === 'too_large') return err(413, 'request too large');
      if (e instanceof SyntaxError || (e && e.message === 'bad_json')) return err(400, 'invalid JSON');
      return err(500, 'internal error');
    }
  },

  // Retention cleanup (daily cron in wrangler.toml).
  async scheduled(_event, env) {
    const day = 24 * 60 * 60 * 1000;
    const cut90 = new Date(Date.now() - 90 * day).toISOString();
    const cut30 = new Date(Date.now() - 30 * day).toISOString();
    await env.DB.batch([
      env.DB.prepare('DELETE FROM answers WHERE created_at < ?').bind(cut90),
      env.DB.prepare("DELETE FROM questions WHERE status = 'answered' AND answered_at < ?").bind(cut90),
      env.DB.prepare('DELETE FROM reports WHERE created_at < ?').bind(cut90),
      env.DB.prepare('DELETE FROM management WHERE created_at < ?').bind(cut30),
      env.DB.prepare('DELETE FROM suggestions WHERE expires_at IS NOT NULL AND expires_at < ?').bind(nowIso()),
    ]);
  },
};
