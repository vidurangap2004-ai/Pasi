# AI Architecture

## What ships in v0.1

The AI Assistant in v0.1 is an **on-device, rule-based assistant**. It works
entirely offline over the local SQLite database:

- It interprets a defined set of requests/intents (e.g. asking about tasks,
  spending, upcoming reminders/expiries, study progress) and answers from
  local data.
- It can propose creating records (e.g. a task), but writing passes a
  **confirmation gate**: the user sees exactly what will be created and
  approves it before anything is saved.
- Conversation history is stored locally in the `ai_conversations` table.
- **No cloud LLM is connected.** No prompts or personal data are sent to any
  AI provider, and no API key is required to use the assistant.

This is deliberate: the assistant is useful and private from day one, and a
cloud model can be added later as an opt-in enhancement rather than a
dependency.

## Design: assistant over tools, not over raw data

Whether the "brain" is rules (today) or an LLM (future), it never touches the
database directly. It goes through a **tool gateway**:

```
User ──► Assistant (rule-based now / LLM later)
              │  proposes a tool call (name + arguments)
              ▼
         Tool gateway
           • allowlist of tools (read tasks, create task, summarise finance…)
           • argument validation
           • confirmation gate for state-changing tools
           • audit log entry
              │
              ▼
         Local database / app features
```

- **Allowlisted tools only.** The assistant can only invoke named tools with
  validated arguments. There is no free-form SQL, no arbitrary file or
  network access.
- **Read tools** (summaries, lookups) run directly and answer from local data.
- **Write tools** (create/update records) require user confirmation showing
  the exact change, as the task-creation gate does today.
- **Every action is auditable.** Assistant-initiated changes are recorded in
  `audit_logs`.

## Confirmation policy (non-negotiable)

The following always require explicit, in-the-moment user confirmation,
regardless of whether the request came from rules or a future LLM:

- **Sending** anything (email, message) on the user's behalf
- **Paying** or any financial transaction
- **Deleting** data
- **Sharing** data outside the app
- **Changing security settings** (permissions, keys, locks, sync)

Confirmation must show the concrete action (recipient, amount, item) — a
generic "OK?" is not sufficient. The assistant must never silently retry a
declined action or bundle a sensitive action into a larger approved one.

## How a user-supplied LLM key would plug in (future)

Not connected in v0.1. When the user chooses to enable it:

1. **User supplies the key.** The user creates an account with a provider
   (e.g. Google Gemini, Groq, OpenRouter — free tiers only), generates an API key, and pastes
   it into Settings. Billing is between the user and the provider; verify
   current provider pricing before enabling.
2. **Key storage.** The key is stored only in `flutter_secure_storage`
   (Android Keystore-backed) — never in SQLite, backups, logs, or source.
   Removing the key instantly reverts to the on-device assistant.
3. **Request flow.** The app sends the user's message plus the minimum
   necessary context to the provider, with the allowlisted tool definitions.
   The model may reply with text or propose a tool call.
4. **Tool gateway enforcement.** Proposed tool calls pass the same allowlist,
   validation, confirmation gate, and audit logging as the rule-based
   assistant. The model cannot bypass confirmation, and its output is treated
   as untrusted input until validated.
5. **Data minimisation.** Only data relevant to the request is included as
   context; the user should be able to see which modules the assistant may
   draw context from, and to disable cloud mode per conversation. The user
   must accept the provider's data/privacy terms — the app cannot make a
   cloud provider private.
6. **Failure mode.** No network, invalid key, or provider error falls back to
   the on-device rule-based assistant with a clear message, never a silent
   failure.

## Privacy summary

| | v0.1 (rule-based) | Future cloud LLM (opt-in) |
|---|---|---|
| Where processing happens | On device | Provider's servers |
| Data leaving device | None | Message + minimal context per request |
| API key needed | No | Yes, user-supplied, secure storage |
| Confirmation for sensitive actions | Yes | Yes (same gateway) |
| Works offline | Yes | No (falls back to rule-based) |

## Limitations to be honest about

- The rule-based assistant understands only its defined intents; it will say
  so rather than guessing when a request is outside them.
- A future LLM can misunderstand or hallucinate. That is exactly why tool
  calls are validated and state-changing actions are confirmed by the user,
  and why financial figures shown by the assistant must come from database
  queries (tools), not from the model's own arithmetic.
