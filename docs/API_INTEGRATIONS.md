# API Integrations

**Status in v0.1: none of these integrations are connected.** Transport,
banking, email, health, cloud sync, and cloud AI all run on manual/local data
only. This document describes, for each candidate integration, what it would
provide, its cost model, permissions, limits, and exactly what the user must
supply to activate it — so each can be switched on deliberately, one at a
time, with informed consent.

> Pricing note: API pricing changes often. Where this document says "verify
> current pricing", check the provider's official pricing page before
> committing — no exact prices are quoted here, on purpose.

General rules for every integration:

- **Opt-in only.** Nothing connects without explicit user action and consent.
- **No passwords, ever.** The app never collects or stores credentials for
  external services. Authorisation happens through the provider's own
  OAuth/flow, or with a user-supplied API key stored in
  `flutter_secure_storage` (Android Keystore-backed) — never in SQLite,
  backups, logs, or source code.
- **Least data.** Request the narrowest scopes/permissions that do the job.
- **Local data remains the fallback.** If an integration is off, revoked, or
  offline, the module keeps working with manual/local records.

---

## 1. Transport (live routes & timetables, Japan)

Today: manual `transport_routes` and `travel_history` records only. No live
departures, delays, or route search.

### ODPT (Open Data Platform for Public Transportation, Japan)

- **Provides:** Public-transport data for participating Japanese operators
  (timetables, station/route data; real-time feeds where operators publish
  them).
- **Cost model:** Registration-based developer access; some data/feeds may
  have usage conditions. Verify current terms and any fees with ODPT.
- **Permissions:** Developer account and API access token; comply with ODPT
  and operator data licences/attribution.
- **Limits:** Rate limits and per-operator coverage vary; not every operator
  or real-time feed is included.
- **User must supply:** An ODPT developer account/token (stored in secure
  storage), and acceptance of the data terms.

### Google Directions / Routes API (Google Maps Platform)

- **Provides:** Route planning including transit directions, travel times.
- **Cost model:** Pay-as-you-go per request after any free tier/credit;
  **verify current pricing** in Google Maps Platform pricing.
- **Permissions:** Google Cloud project with billing enabled and an API key
  restricted to the app; location permission only if "from current location"
  is used (just-in-time).
- **Limits:** Per-request quotas and billing caps; transit coverage depends
  on Google's data for the area.
- **User must supply:** Google Cloud project, billing account, and a
  restricted API key.

### NAVITIME API

- **Provides:** Japan-focused route search (trains, buses, walking, fares),
  a common choice for Japanese transit apps.
- **Cost model:** Commercial API plans; **verify current pricing** and plan
  tiers with NAVITIME.
- **Permissions:** NAVITIME API contract/account and API key; attribution per
  contract.
- **Limits:** Plan-based request quotas; features vary by plan.
- **User must supply:** NAVITIME API account/contract and API key.

**Recommendation order:** start with ODPT (Japan public data) for timetables;
add a directions provider only if door-to-door routing is needed.

---

## 2. Banking / finance aggregation

Today: manual `transactions`, `budgets`, `bills`, `salary_records`. The salary
estimator is an **estimate only** using user-configured deduction rates — not
payroll or tax advice.

- **Provides (future):** Read-only balance/transaction import from banks via a
  legitimate aggregator or bank API (e.g. an account-aggregation provider
  operating under Japanese banking/open-API rules).
- **Hard rule:** **No bank passwords, ever.** The app will never ask for,
  store, or transmit bank credentials, and will not scrape bank websites.
  Only legitimate APIs with the bank's/aggregator's own authorisation flow.
- **Cost model:** Aggregator contracts are typically commercial (per-account
  or per-request fees); **verify current pricing** with the provider. Direct
  bank APIs may require a business contract.
- **Permissions:** User authorisation at the bank/aggregator (OAuth-style),
  read-only scopes; regulatory requirements may apply to the operator.
- **Limits:** Supported banks, refresh frequency, and history depth vary by
  provider; some banks may not be available at all.
- **User must supply:** An account/contract with the chosen aggregator (or
  bank API access), completion of the bank authorisation flow, and a decision
  on which accounts to link. Until then, CSV import/manual entry is the way
  in.

---

## 3. Email (Gmail API)

Today: Communication module holds manual records; no mailbox access.

- **Provides (future):** Read/search mail, surface bills/deadlines, draft or
  send with confirmation.
- **Cost model:** Gmail API itself is generally quota-based rather than
  per-request billed, but Google Cloud project terms apply; **verify current
  terms/pricing**.
- **Permissions:** Google OAuth 2.0 with the narrowest scopes possible
  (read-only first; send scope only if sending is wanted). Sensitive scopes
  may require Google app verification, which can be a significant process for
  a personal app.
- **Limits:** API quotas (per-user/per-project), OAuth consent and
  verification requirements.
- **User must supply:** A Google Cloud project with OAuth consent configured,
  the OAuth client credentials, and sign-in/consent for the mailbox. Tokens
  would be stored in secure storage only.

---

## 4. Health (Android Health Connect)

Today: Wellness module is manual entry (`habits`, `wellness_records`).

- **Provides (future):** Read steps, sleep, heart rate, workouts, etc. from
  Health Connect, populated by the user's other health apps/devices.
- **Cost model:** No API fee; Health Connect is an on-device Android platform
  API. Verify current platform requirements.
- **Permissions:** Per-data-type Health Connect permissions, requested
  just-in-time with a clear explanation; user can revoke per type at any
  time in system settings.
- **Limits:** Data availability depends on which apps/devices write to Health
  Connect; historical access is limited by platform policy; Play Store
  health-data declarations apply if distributed via Play.
- **User must supply:** A device with Health Connect, health apps/devices
  feeding it, and per-type permission grants. No account or key needed.

---

## 5. Cloud sync / backup

Today: local database + user-managed JSON export/restore and CSV export. No
server, no account.

Options when sync is wanted, in increasing complexity:

| Option | Provides | Cost model | User must supply |
|--------|----------|------------|------------------|
| User's own cloud drive (e.g. Google Drive API) | Backup file sync to the user's Drive | Drive storage under the user's Google plan; API quota-based — verify current terms | Google Cloud project + OAuth consent (same as Gmail section), Drive scope limited to app folder |
| Managed backend (e.g. Firebase/Supabase) | Multi-device sync, auth | Free tiers exist; paid tiers scale with usage — **verify current pricing** | Project/account with the provider, config keys, decision on auth method and data residency |
| Self-hosted server | Full control | Server hosting cost | A server, domain/TLS, and ongoing maintenance |

- **Permissions:** OAuth/account sign-in per option; sync must be opt-in with
  the data being uploaded shown explicitly.
- **Limits:** Quotas, conflict resolution (last-write-wins vs. merge) must be
  designed before enabling; encrypted sync would need key management the
  user understands (lost key = lost data).
- **Decision needed from user:** Which option, and whether sync data must be
  end-to-end encrypted. Until decided, JSON export to a location the user
  controls is the backup story.

---

## 6. LLM APIs (cloud AI assistant)

Today: on-device rule-based assistant only; **no cloud LLM is connected**.
See [AI_ARCHITECTURE.md](AI_ARCHITECTURE.md).

- **Provides (future):** Natural-language understanding and generation via a
  free provider such as Google Gemini, Groq, or OpenRouter — provider choice is
  the user's.
- **Cost model:** Typically pay-per-token usage billed to the user's own API
  account; **verify current pricing** with the chosen provider. The app
  itself adds no markup.
- **Permissions:** User-supplied API key (secure storage only). No other
  device permissions. Only the data needed for a request is sent, and the
  user should be able to see/control what context is included.
- **Limits:** Provider rate limits and context windows; responses are
  non-deterministic, so all state-changing actions go through the tool
  gateway with confirmation (see AI_ARCHITECTURE.md).
- **User must supply:** An account and API key from the chosen provider, and
  acceptance of that provider's data/privacy terms. The key can be removed
  at any time, reverting to the on-device assistant.

---

## Activation checklist (any integration)

1. User decision: which provider, and acceptance of its terms/costs.
2. User supplies the account/key/consent listed above.
3. Key/token stored only in secure storage; scopes kept minimal.
4. Module degrades gracefully to manual/local mode when disconnected.
5. Actions that send, pay, delete, share, or change security settings always
   require explicit in-app confirmation, integration or not.
