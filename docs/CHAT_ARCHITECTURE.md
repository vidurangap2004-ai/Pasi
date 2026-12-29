# MyLife Chat — backend architecture (next phase)

v0.1 chat is **local only** (notes/drafts on device) + share deep links to
WhatsApp/Telegram/SMS/email + Telegram Bot alerts to yourself. Real
multi-user chat needs a backend; do not claim it works until configured
and tested with two devices.

## Option A: Firebase (free Spark tier)
- Firebase Auth (phone/email/Google login), Firestore (conversations,
  messages), Cloud Storage (media/voice notes), FCM push notifications.
- Free limits: Firestore 1 GiB, 50k reads/20k writes per day; FCM free.
- Client config: google-services.json from user's own Firebase project.

## Option B: Supabase (free tier)
- Postgres + Auth + Realtime + Storage; 500 MB DB, 1 GB storage free.
- Row-level security per user; realtime channels for messages/presence.

## Design
- Users, contacts (phone/email lookup with consent), 1:1 + group chats,
  media/voice notes, read receipts, typing/presence, block/report.
- Push: FCM (Android) with notification permission just-in-time.
- E2E encryption plan: Signal protocol (libsignal) or MLS; keys on
  device, server stores ciphertext only. Until then, transport TLS +
  at-rest encryption, clearly labelled NOT end-to-end.
- Moderation/abuse: block/report, rate limits, spam heuristics,
  account deletion, data export.
- Costs: free tiers cover personal/small-group use; scale costs are
  per-read/write (Firebase) or compute/storage (Supabase).
