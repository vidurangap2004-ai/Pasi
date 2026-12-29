# MyLife Connect — අපේම backend එක

App එකයි Muse අතර “පාර”: app එක ප්‍රශ්න / error reports මේ backend එකට
යවනවා, Muse නියමිත වෙලාවට check කරලා උත්තර / suggestions දානවා,
app එක sync වෙලා chat එකේ **“Muse”** කියලා පෙන්නනවා. මේක live
connection එකක් නෙවෙයි — උත්තර එන්න පැය කිහිපයක් යන්න පුළුවන්.
ක්ෂණික උත්තර app එකේම AI එකෙන් එනවා.

සම්පූර්ණයෙන්ම free: Cloudflare Workers + D1 free tier එක.
Account එක හදන්න ඕනි Viduranga මයි (ඔහුගේම email එකෙන්).

## Deploy කරන විදිහ (එක පාරයි, විනාඩි ~15)

1. **Cloudflare account එක හදන්න** — https://dash.cloudflare.com/sign-up
   (free, card එකක් ඕනි නැහැ).
2. **D1 database එක හදන්න** — Dashboard → Storage & Databases → D1 →
   Create database → නම: `mylife-connect`. හැදුණාම පෙන්නන
   **database_id** එක copy කරලා `wrangler.toml` එකේ
   `PASTE-DATABASE-ID-HERE` වෙනුවට දාන්න.
3. **Schema එක දාන්න** — D1 database එක open කරලා Console tab එකේ
   `schema.sql` එකේ තියෙන ඔක්කොම paste කරලා Execute කරන්න.
4. **Worker එක හදන්න** — Dashboard → Workers & Pages → Create →
   Worker → නම: `mylife-connect` → Deploy. ඊට පස්සේ Edit code
   එකෙන් default code එක මකලා `src/index.js` එකේ code එක paste
   කරලා Deploy කරන්න.
   (Computer එකෙන් නම්: `npx wrangler deploy` — එතකොට schema එකට
   `npx wrangler d1 execute mylife-connect --remote --file=./schema.sql`.)
5. **D1 binding එක** — Worker එක → Settings → Bindings → Add →
   D1 database → Variable name: `DB`, database: `mylife-connect`.
6. **Secrets දෙක** — Worker එක → Settings → Variables and Secrets →
   Add → Secret විදිහට:
   - `DEVICE_TOKEN` — ඔබ හිතාගන්න දිග random වචනයක් (අකුරු 32+).
     මේක app එකේ Settings → MyLife Connect එකටත් දාන්න ඕනි.
   - `MUSE_API_KEY` — තවත් දිග random වචනයක්. මේක Muse ට
     දෙන්න ඕනි check කරන්න — **chat එකේ එවන්න එපා**, Muse
     කියන ආරක්ෂිත විදිහට දෙන්න.
   ⚠️ මේ දෙක කාටවත්, chat එකෙවත් එවන්න එපා.
7. **Cron එක** (retention cleanup) — Worker එක → Settings →
   Triggers → Cron Triggers → Add: `0 3 * * *`.
8. **App එකට සම්බන්ධ කරන්න** — Worker URL එක
   (`https://mylife-connect.<ඔබේ-subdomain>.workers.dev`) සහ
   `DEVICE_TOKEN` එක app එකේ Settings → MyLife Connect එකට දාන්න.

## Endpoints

App එක (header: `Authorization: Bearer <DEVICE_TOKEN>`):

| Method | Path | වැඩේ |
|---|---|---|
| POST | `/v1/questions` | ප්‍රශ්නයක් queue කරන්න `{id?, question, context?}` |
| GET | `/v1/answers?since=<ISO>` | Muse ගේ උත්තර ගන්න |
| POST | `/v1/reports` | error/problem report එකක් `{id?, kind, app_version, summary, detail?}` |
| POST | `/v1/management` | management සාරාංශය (personal data නැහැ) |
| GET | `/v1/suggestions?since=<ISO>` | suggestion packs ගන්න |

Muse (header: `Authorization: Bearer <MUSE_API_KEY>`, නියමිත වෙලාවට):

| Method | Path | වැඩේ |
|---|---|---|
| GET | `/v1/muse/queue` | pending ප්‍රශ්න + අන්තිම management සාරාංශය |
| POST | `/v1/muse/answers` | උත්තරයක් දාන්න `{question_id, answer}` |
| POST | `/v1/muse/suggestions` | suggestion එකක් දාන්න `{title, body, reason?, expires_at?}` |
| GET | `/v1/muse/reports?since=<ISO>` | error reports බලන්න |

`GET /health` — වැඩ කරනවද කියලා බලන්න (auth නැහැ).

## ආරක්ෂාව සහ data තියාගැනීම (retention)

- HTTPS විතරයි (Cloudflare), token නැත්නම් 401, වැරදි JSON නම් 400,
  ලොකු request නම් 413. හැම field එකකටම දිග සීමාවක් තියෙනවා.
- Personal data (වියදම්/notes/plans ඇතුළාන්තය) backend එකට යවන්නේ
  නැහැ — සාරාංශ විතරයි. ප්‍රශ්නයක් යවන්නේ ඔබ තෝරුවොත් විතරයි.
- Retention: උත්තර දීපු ප්‍රශ්න/උත්තර සහ reports දින 90, management
  දින 30, ඉවර වුණු suggestions — දිනපතා cron එකෙන් auto මැකෙනවා.
- App එකේ Settings වලින් MyLife Connect off කරන්න පුළුවන්; off
  කළාම මොකුත් යවන්නේ නැහැ, app එක offline-first විදිහටම වැඩ.
