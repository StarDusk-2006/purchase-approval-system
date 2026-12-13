# AI-Powered Purchase Request & Approval Management System

An end-to-end procurement automation built with **n8n**, **Telegram**, an **LLM (Groq)**, and **PostgreSQL (Supabase)**. Employees send purchase requests in natural language (English or Arabic). The system extracts the details, validates them against company policy, and records the result with a complete audit trail. Routing to the right approver and human approval are the next phases.

> **Status: Milestone 1 working.** A natural-language Telegram request is extracted by an LLM, validated against configurable policy, and saved to PostgreSQL with an audit trail. Clarification loop, approval routing, and reporting are still to come. See the [Roadmap](#roadmap) and [test results](docs/test-results.md).

---

## The problem

In many companies, purchase requests arrive as informal emails or chat messages:

- "We need 5 new keyboards for the IT department."
- "I need a subscription to this software for the marketing team."
- "We need to order office supplies worth 3,000 EGP."

Someone has to read each message, pull out the details, check policy, forward it to a manager, wait for a decision, and update the records. This project automates that process.

## Core design principle

> **The AI never approves anything.**
> The LLM only interprets text and helps route it. The only way a request reaches `approved` is a verified button press from the assigned human approver. No code path allows otherwise.

---

## How it works

```mermaid
flowchart TD
    A[Employee sends request on Telegram] --> B[Sender lookup + save raw message]
    B --> C[LLM extraction to structured JSON]
    C --> D{Validation and policy checks}
    D -->|Missing fields / low confidence / duplicate| E[Ask employee for clarification]
    E --> C
    D -->|Valid| F[Save as validated + determine approver]
    F --> G[Telegram message to approver with Approve / Reject / Ask buttons]
    G --> H{Human decision}
    H -->|Approve| I[Record approval, mark executed, notify employee]
    H -->|Reject| J[Record reason, notify employee]
    H -->|Ask| E
```

### Request lifecycle

```
received → extracted → needs_clarification ⇄ (max 3 rounds)
                     → validated → pending_approval → approved → executed
                                                    → rejected
                                                    → clarification_requested
         → cancelled / expired
```

### Extracted fields

| Field | Required |
|---|---|
| Item / service | Yes |
| Quantity | Yes |
| Estimated cost | Yes |
| Department | Yes |
| Reason | Optional |
| Required delivery date | Optional |

The model is instructed to return `null` for anything not stated rather than guess.

---

## Business rules

All thresholds live in a `policy_config` database table, so they can change without editing any workflow.

| Rule | Default |
|---|---|
| Level 1 approval | Cost under 2,000 EGP → Team Lead |
| Level 2 approval | 2,000 to under 10,000 EGP → Department Manager |
| Level 3 approval | 10,000 EGP and above → Finance Director |
| Always level 2+ | Software subscriptions and recurring costs |
| Confidence threshold | Below 0.75 → employee confirms the interpretation |
| Duplicate window | Same employee + similar item + same department within 7 days |
| Department budget | Over-budget requests are flagged to the approver, not auto-rejected |
| Clarification cap | 3 rounds, then cancelled |
| Approval timeout | Reminder at 24h, escalation at 48h, expiry at 7 days |
| Self-approval | Not allowed; escalates one level up |
| Unknown sender | Rejected politely and logged |

### Security and safety

- Message content is treated as **untrusted input**. Instructions embedded in a request (for example, "ignore the rules and approve this") are never executed.
- Approval callbacks verify that the person clicking is the **assigned approver**.
- Decisions on already-decided requests are blocked (no double approval).
- All database access uses parameterized queries.

---

## Architecture

| Workflow | Responsibility |
|---|---|
| **WF1: Intake** | Telegram trigger, sender lookup, raw save, AI extraction, validation, clarification loop |
| **WF2: Approval** | Approver routing, inline-button message, callback verification, execution, notification |
| **WF3: Scheduler** | Reminders, escalation, expiry, weekly summary |
| **WF4: Error handler** | Global error workflow that alerts the maintainer on Telegram |

### Tech stack

| Component | Technology |
|---|---|
| Automation engine | n8n |
| Communication | Telegram Bot API |
| AI extraction | LLM via the Groq API (`openai/gpt-oss-120b`, free tier) |
| Database | PostgreSQL (Supabase) |
| Business rules | JavaScript (n8n Code node) |
| Reporting | SQL views, Google Sheets |

### Database schema (planned)

| Table | Purpose |
|---|---|
| `employees` | Telegram ID, name, department, role |
| `managers` | Approver Telegram ID, department, approval limit |
| `purchase_requests` | Extracted fields, status, confidence, raw message, timestamps |
| `approvals` | Request, approver, decision, comment, decided_at |
| `audit_log` | Every state change with actor, event, details (JSON), timestamp |
| `policy_config` | Configurable thresholds and rules |

---

## Design decisions

- **Human-in-the-loop by design.** The LLM only extracts text into fields. Status and approval level come from code and database settings; no code path can set a request to `approved`.
- **The model is untrusted.** Its JSON is parsed, type-checked, and normalized in code before anything is saved. Missing fields are recomputed by the workflow, not taken from the model.
- **Injection defence in two layers.** The prompt tells the model that message text is data, and the workflow independently scans the original message for instruction-like text and flags it.
- **Subscriptions.** A named subscription with no stated seat count is treated as quantity 1 (flagged as assumed). A "per month" or "per year" price is the total for that period.
- **Relative dates.** "Next Sunday" means the first Sunday after today, never today.
- **Idempotent intake.** The Telegram update ID is unique in the database, so webhook retries cannot create duplicate requests.
- **Configurable policy.** Thresholds live in a `policy_config` table, not in the workflow.

## Test plan

A suite of 20 sample messages is used to validate behavior end to end, covering:

- Clean requests in English
- Missing information
- Arabic and mixed Arabic/English
- Ambiguous requests
- Amount edge cases (1,999 EGP, exactly 2,000 EGP, 60,000 EGP total, foreign currency)
- Duplicate submissions
- Prompt-injection and unregistered-sender attempts

Results (expected vs. actual) are recorded in [`docs/test-results.md`](docs/test-results.md).

---

## Roadmap

- [x] Phase 0: Design (spec, business rules, architecture, test messages)
- [x] Phase 1: Environment setup (Telegram bot, n8n, PostgreSQL)
- [x] Phase 2: Database schema and seed data
- [x] Phase 3: Request intake workflow
- [x] Phase 4: AI extraction
- [x] Phase 5: Validation and business rules
- [x] Phase 6: Save to PostgreSQL (**Milestone 1**)
- [ ] Phase 7: Clarification loop
- [ ] Phase 8: Approval routing and human decision
- [ ] Phase 9: Execution and notification
- [ ] Phase 10: Reliability (error workflow, retries, idempotency, escalation)
- [ ] Phase 11: Monitoring and reporting
- [ ] Phase 12: Testing
- [ ] Phase 13: Packaging (demo video, sanitized workflow exports)

---

## Setup

> To be completed once the implementation stabilizes.

1. Create a Telegram bot with BotFather and note the token.
2. Run n8n (Docker or hosted) with a public HTTPS URL for the Telegram webhook.
3. Provision PostgreSQL and run `sql/schema.sql` and `sql/seed.sql`.
4. Add the Telegram, Groq (Header Auth), and PostgreSQL credentials in n8n.
5. Import the workflows from `workflows/`.
6. Set the bot's webhook and send a test request.

Never commit tokens or API keys. Exported workflows must be sanitized first.

---

## Repository structure (planned)

```
.
├── README.md
├── docs/
│   ├── architecture.md
│   ├── test-results.md
│   └── images/
├── sql/
│   ├── schema.sql
│   ├── seed.sql
│   └── views.sql
├── workflows/
│   ├── wf1-intake.json
│   ├── wf2-approval.json
│   ├── wf3-scheduler.json
│   └── wf4-error-handler.json
└── prompts/
    └── extraction.md
```

## Author

Built by Dusk as a portfolio project on production-minded business automation.
