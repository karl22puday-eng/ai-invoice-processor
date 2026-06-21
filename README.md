<h1 align="center">AI Invoice &amp; Receipt Processing Automation</h1>

<p align="center">
  <em>Drop an invoice in a Drive folder — it gets read, validated, and filed automatically.</em><br/>
  Accounts-payable automation: Google Drive → AI extraction → arithmetic validation → Google Sheet,
  with exceptions routed to a human.
</p>

<p align="center">
  <img alt="n8n" src="https://img.shields.io/badge/n8n-workflow-EA4B71" />
  <img alt="Groq" src="https://img.shields.io/badge/Groq-llama--3.3--70b-000" />
  <img alt="Google" src="https://img.shields.io/badge/Google-Drive%20%2B%20Sheets-4285F4" />
  <img alt="Telegram" src="https://img.shields.io/badge/Telegram-exception_alerts-2AABEE" />
</p>

<!-- Demo GIF slot — add once recorded: assets/demo.gif (Drive drop -> row appears in Sheet) -->

---

## What it does

A new invoice/receipt PDF lands in a watched **Google Drive** folder. n8n downloads it, extracts
the text, and an LLM returns a strict-JSON set of fields (vendor, number, dates, currency,
subtotal, tax, total, line items). The workflow then **validates in code** — required fields and
the actual **arithmetic** (line items + tax reconcile to the total) — and files a row in a
**Google Sheet**. Clean docs are marked `ok`; anything missing or that doesn't add up is marked
`review` and a **Telegram alert** loops in a human. Idempotent on the Drive file id.

**Why this design:** it's a real, high-ROI ops process (manual AP data entry → automated), built
across integrated systems with the reliability, validation, and exception handling that production
automation actually requires.

## Architecture

```mermaid
flowchart TD
    A["📂 Google Drive Trigger<br/>new file in /Invoices Inbox"] --> B["Download file (binary)"]
    B --> C["Extract text<br/>(PDF → text)"]
    C --> D{"Already<br/>processed?<br/>(file id)"}
    D -- yes --> X["⏭ skip"]
    D -- no --> E["🤖 Groq llama-3.3-70b<br/>strict-JSON extraction"]
    E --> F["Validate in code<br/>fields + arithmetic"]
    F --> G{"Valid?"}
    G -- yes --> H["📊 Append row → Google Sheet<br/>status = ok"]
    G -- no --> I["📊 Append row → Google Sheet<br/>status = review"]
    I --> J["📲 Telegram alert"]

    classDef ai fill:#1b2750,stroke:#6ea8fe,color:#e8edf7;
    classDef sys fill:#11302a,stroke:#34d399,color:#e8edf7;
    classDef human fill:#2a1f0a,stroke:#fbbf24,color:#e8edf7;
    class E ai;
    class H,I sys;
    class J human;
```

## Stack (100% free, no card)

| Concern          | Tool                              |
|------------------|-----------------------------------|
| Orchestration    | n8n Cloud                         |
| Extraction LLM   | Groq · `llama-3.3-70b-versatile`  |
| File source      | Google Drive (folder watch)       |
| System of record | Google Sheets                     |
| Exception alerts | Telegram bot                      |
| OCR (optional)   | Gemini vision (scanned receipts)  |

## Engineering decisions & what I learned

- **Validate in code, don't trust the model.** The LLM only *extracts*; the workflow *decides*.
  A code step reconciles the arithmetic (`sum(line_items) + tax ≈ total`, 2% tolerance) and checks
  required fields. Anything that fails is routed to a `review` queue — bad data never reaches the
  system of record silently.
- **Make the model copy, not compute.** The extraction prompt explicitly says *"do NOT recompute
  or correct any numbers — copy them exactly as printed."* Without this, the model "helpfully"
  fixes a wrong total and the validation can't catch it. With it, a tampered invoice (printed
  total 900, but line items + tax = 866) is faithfully extracted and flagged.
- **Idempotency via append-or-update on the Drive `file_id`.** Re-processing a file (trigger
  replay, manual re-run) updates the existing sheet row instead of duplicating it — the same
  upsert principle as a unique key in a database, applied to a spreadsheet.
- **Strict JSON with null-for-absent.** The schema forces every field present; missing values are
  `null`, never guessed. A parser step coerces numbers and fails closed to `review` on malformed
  output rather than passing junk downstream.
- **Alert on exceptions only.** Clean invoices file silently; only `review` cases ping Telegram —
  so the human is looped in on what actually needs attention, not every document.
- **Binary-data discipline.** Drive download → binary on the item → Extract from File reads it;
  the text never round-trips through a fragile intermediate.

## Status

✅ Working end to end: Drive drop → AI extraction → arithmetic validation → Google Sheet, with an
exception review queue + Telegram alerts. Idempotent on the Drive file id. See
[`docs/BUILD_GUIDE.md`](docs/BUILD_GUIDE.md) for the build order and
[`workflows/`](workflows/) for the exported workflow (reproducible via
[`scripts/build-invoice-workflow.ps1`](scripts/build-invoice-workflow.ps1)).

---

> Part of a 3-project automation portfolio:
> [Lead Qualification &amp; CRM](https://github.com/karl22puday-eng/ai-lead-qualification-system) ·
> [Content Engine](https://github.com/karl22puday-eng/ai-content-engine) ·
> **Invoice Processing** (this repo).
