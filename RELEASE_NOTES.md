# Release Notes

## v0.1.0 — personal-use beta (2026-12-29)

**One app. One Life. Complete Control.** 16 modules, Sinhala default,
JPY default, free-only APIs, offline-first.

### Verified in the build environment
- Flutter 3.50.4 / Dart 3.14.4 (official archive, SHA-256 verified).
- `flutter analyze` — **No issues found.**
- `flutter test` — **74 tests, all passed** (finance remaining incl.
  negative, AI fallback order, Nostr NIP-17 roundtrip, games logic,
  dictionary, stroke, PDF, backup, i18n, feed, stickers).
- `dart format lib test` — 52 files, 0 changed.
- **APK not built yet:** sandbox intercepts Java IPv4 loopback, which
  broke the Gradle daemon socket. Workaround found:
  `JAVA_TOOL_OPTIONS="-Djava.net.preferIPv6Addresses=true"` lets the
  daemon run. Build then reached Gradle plugin dependency download
  (plugins.gradle.org / dl.google.com / Maven Central), which needs
  network approval in this environment — approval timed out, so no
  APK was produced. Next step: approve those downloads (or enable
  Muse settings → Permissions → Direct network protocols →
  `other_tcp` = Ask/Allow) and rerun
  `JAVA_TOOL_OPTIONS="-Djava.net.preferIPv6Addresses=true" flutter build apk --debug`,
  or use the included GitHub Actions workflow. No APK is claimed
  until one of those runs.

### What works
- Dashboard: world clock (Tokyo+Colombo), suggestions, smart insights,
  weather (Open-Meteo), summaries, pinned modules, global search, quick-add.
- Planner + Clock: tasks/events/recurrence/reminders (sound+vibration
  options), world clock, alarm clock (repeat, snooze, exact→inexact,
  phone/bundled/custom/voice sound, preview).
- Finance money manager: accounts, transfers, budgets with
  remaining-by-category, bills, debts, salary estimator, reports,
  receipt OCR guess, smart entry, currency converter, CSV, monthly
  PDF report (Sinhala font), reminders.
- Japanese Study: dictionary (JMdict Common/Full pack, Jisho, Tatoeba,
  Sinhala meanings, TTS), kana/vocab/grammar/kanji, SRS flashcards,
  quiz, KanjiAPI lookup, stroke-order writing (KanjiVG), Pomodoro.
- Transport: OSM map, live location, nearby stations (Overpass),
  Nominatim search, ODPT live trains (keyless Toei; free key/challenge
  token for more operators, filter chips), saved routes.
- Food & Shopping: meal plans, recipes, shopping upgrade (qty/unit/
  prices/store, checked→expense, pantry suggestions, price history,
  budget-aware), pantry, purchases/warranty.
- **MyLife Chat on Nostr (real, no account):** in-app keypair (private key only in secure storage), npub + QR, profile kind-0, nsec backup/import with warnings, contacts by npub, relays (damus/nos.lol/primal defaults, editable, reconnect), NIP-17 encrypted DMs send/receive, local cache, unread/requests/block, delivery state, local notifications (background limits documented). Group DM/media upload = next phase (link sharing now).
- Settings → Free Services screen + docs/FREE_SERVICES.md: every free service with key/limits/attribution/privacy + live test buttons. No paid services.
- Phone/Communication: call manager (optional READ_CALL_LOG permission,
  missed/spam-suspected heuristics, callback reminders, dial intent),
  conversation translator + phone phrases (live in-call translation is
  impossible on Android — documented), MyLife Chat local UI + share to
  WhatsApp/Telegram/SMS/email + Telegram Bot alerts.
- AI (free only): Gemini/Groq/OpenRouter free key (optional) →
  Pollinations → LLM7 → on-device fallback chain; speech input;
  personal data stays on-device by default.
- Settings: language/theme/currency, app lock, integrations, reminder
  sound/vibration, backup/restore, attribution.

### Honest shortcomings
1. Needs your free key/account (optional): Gemini/Groq/OpenRouter,
   ODPT key/token, Telegram bot, Firebase/Supabase for real chat.
   Email/Health Connect/bank/cloud sync not connected.
2. Needs device testing: APK install, alarms/notifications, call log
   permission, biometric/TTS/speech/OCR, map/location, AI limits,
   JMdict full pack, PDF shaping.
3. Next phase: docs/ROADMAP.md + docs/CHAT_ARCHITECTURE.md.
4. Store: debug-signed APK = personal sideload, not Play production.

### What you need
Android phone, install-from-unknown-sources permission, internet for
live features, optional free keys/permissions above. No paid accounts.

### Resilience — "එකක් නැවතුණොත් ඊළඟ එකෙන්"
- AI chain: own free-key provider → Pollinations → LLM7 → on-device,
  auto-fallback on 402/429/5xx/timeout/network, Retry-After + per-provider
  cooldown (circuit breaker), provider chip shows who answered, manual
  priority order in Settings. Unit-tested with fake failing clients
  (429→Pollinations, cooldown skip, 402→timeout→LLM7, all-fail→on-device).
- Every online feature: timeouts, safe GET retry-once with backoff,
  cached last-good data with timestamp (e.g. weather), offline fallback
  to local/manual mode, Sinhala status messages, never blocks/crashes UI.
- Core modules are fully offline-first; network is enhancement only.
- Global error handling: FlutterError.onError + runZonedGuarded +
  friendly error screen; uncaught async errors do not crash the app.

### Final additions (scope frozen after this)
- Language switcher at the top (සිංහල | English | 日本語) in the app
  bar, Settings, onboarding and tour — instant switch, persisted.
- First-launch guided tour with **Mira**, the original anime mascot
  (assets/images/mascot_mira.webp): floating/bounce + fade/slide
  animations, speech bubbles in SI/EN/JA, 8 steps, Next/Back/Skip,
  progress dots, optional TTS voice, replay from Settings.
- Mira also appears in the drawer and as the AI assistant avatar.
- Mira realistic/glamorous style is now the default tour mascot
  (assets/images/mascot_mira_realistic.webp, adult, tasteful); cute
  style selectable in Settings → Mascot style (Realistic/Cute/Off).
  Lifelike pure-Flutter animation: breathing scale, float/sway,
  Ken Burns pan-zoom, parallax sparkles, soft shadow, typewriter
  speech bubble; reduce-motion respected. No video plugin.

### QA + essentials + Feed/Reels (final)
- QA: 67 tests (finance remaining incl. negative, AI fallback order,
  Nostr roundtrip, dictionary, stroke, PDF, backup validation,
  i18n SI/EN/JA completeness, suggestions, spam heuristics, feed
  ranking, NIP-71/PeerTube parsing). Controller dispose fixes.
- Live checks 2026-12-29: Open-Meteo 200, KanjiAPI 200, ODPT public
  200, ExchangeRate-API 200, Frankfurter 301 (redirect), Pollinations
  POST 200, LLM7 429 (quota), SepiaSearch 200, peer.tube 200.
  Nostr relay websocket from build sandbox timed out (network
  restriction); not live-verified here.
- Essentials: trash/recycle bin 30 days + undo, weekly backup banner
  + one-tap export, app lock PIN/biometric + background timeout,
  alarm reliability wizard (permissions/battery/test alarm),
  large font, reduce motion, data saver, DB copy before migration,
  global error handler.
- MyLife Feed: transparent local ranking (interest+recency+
  usefulness−diversity−dismissed), why-am-I-seeing-this, topics,
  smart/chronological, profile reset, Nostr followed-contacts posts,
  optional discovery, like/save/dismiss, publish/react with confirm.
- Reels: Nostr NIP-71 (kind 22/34236) + PeerTube/SepiaSearch
  (nsfw=false), vertical PageView player (video_player), mute,
  like/save/share/follow/block/not-interested, safety filters,
  data-saver gate. No Instagram/TikTok/Facebook embedding (ToS);
  YouTube skipped (link-out only in future if desired).
- Social section consolidated: Profile (Mira/name/npub QR), Feed,
  Reels, Chat, Alerts tabs; post composer (text/image link, kind 1,
  Sinhala public-post warning before first publish), following via
  kind-3 contact list, reactions kind 7, replies kind 1, search/follow
  by npub, notifications (reactions/replies/mentions), block/mute,
  moderation filters default ON. All on user's own Nostr key.
- NO public social media (user decision): Social/Reels/public posts
  removed from UI; private Nostr chat + personal MyLife Feed tips only.
- Games module (original, offline): 2048, Snake, Memory Match (kana),
  Sudoku, Minesweeper, Tic-Tac-Toe vs AI, Kanji Quiz, Kana Typing,
  Number Mastermind; high scores, daily challenge, streaks,
  vibration toggle, pause; learning games feed study progress.
- Mira sticker pack: 12 stickers cropped from sheet, picker with
  SI/EN/JA search, smart suggestions while typing, recent/favorites,
  custom photo stickers, sent in Nostr chat as [sticker:id] rendered
  locally on both sides, sticker notes in Planner.

CI rebuild trigger 2026-12-29.
