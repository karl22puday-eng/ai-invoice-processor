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

<!-- filled in as we build: dedup on Drive file id, code-side arithmetic validation +
     review queue, strict-JSON extraction with null-for-absent, Google OAuth scopes,
     binary-data handling (download -> extract), Telegram alerts on exceptions only. -->

## Status

🚧 In progress — see [`docs/BUILD_GUIDE.md`](docs/BUILD_GUIDE.md) for the build order.

---

> Part of a 3-project automation portfolio:
> [Lead Qualification &amp; CRM](https://github.com/karl22puday-eng/ai-lead-qualification-system) ·
> [Content Engine](https://github.com/karl22puday-eng/ai-content-engine) ·
> **Invoice Processing** (this repo).
