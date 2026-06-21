# BUILD_GUIDE — AI Invoice & Receipt Processing Automation

Single source of truth. Build **in order**; each step has an acceptance check. Don't jump ahead
of prerequisites (lesson carried from prior projects: e.g. don't build a step before its
credentials/OAuth exist).

---

## 1. What we're building

An accounts-payable style automation: drop an invoice/receipt PDF in a Google Drive folder and it
gets read, validated, and filed into a Google Sheet — with exceptions routed to a human.

```
Google Drive Trigger (new file in /Invoices Inbox)
   -> Download file (binary)
   -> Extract text (PDF -> text)
   -> Dedup guard (skip if this file id already processed)
   -> Groq llama-3.3-70b -> strict-JSON extraction
        {vendor, invoice_number, invoice_date, due_date, currency,
         subtotal, tax, total, line_items[]}
   -> Validate in code: required fields + arithmetic (sum(line_items)+tax ~= total)
   -> Route:
        valid   -> append row to Google Sheet  (status = ok)
        invalid -> append row to Google Sheet  (status = review) + Telegram alert
```

**Why this shape (for an automation-developer portfolio):** real, high-ROI ops process;
multi-system integration (Drive + AI + Sheets + Telegram); reliability + validation + an
exception queue — the unglamorous-but-critical stuff employers screen for. Different skill from
#1 (RAG) and #2 (generation): this is **extraction + validation + integration**.

---

## 2. Stack (100% free, no card)

| Concern        | Tool                                            |
|----------------|-------------------------------------------------|
| Orchestration  | n8n Cloud (existing workspace)                  |
| Extraction LLM | Groq — `llama-3.3-70b-versatile`                |
| File source    | Google Drive (watch a folder)                   |
| System of record | Google Sheet (append rows)                    |
| Exceptions     | Telegram bot (alert on `review`)                |
| OCR (optional) | Gemini vision (scanned/image receipts) — later  |

**New setup vs #1/#2:** a **Google OAuth2 credential in n8n** (Drive + Sheets). Everything else
(Groq, Gemini, Telegram, GitHub) is reused.

---

## 3. Data model — the Google Sheet

One row per processed document. Suggested columns (header row):

| column | notes |
|---|---|
| processed_at | timestamp the workflow wrote the row |
| file_name | original Drive file name |
| file_id | Drive file id — **dedup key** (idempotency) |
| vendor | extracted |
| invoice_number | extracted |
| invoice_date | extracted (ISO) |
| due_date | extracted (ISO, nullable) |
| currency | extracted (e.g. USD) |
| subtotal | numeric |
| tax | numeric |
| total | numeric |
| line_items | JSON string of `[{description, qty, unit_price, amount}]` |
| status | `ok` or `review` |
| issues | semicolon-separated validation problems (empty when ok) |
| model | model id used |

See `docs/SHEET_TEMPLATE.md` for the exact header row to paste.

---

## 4. Build order (do in sequence)

> ✅ done · ⏳ in progress · ⬜ not started

1. ⬜ **Repo + docs scaffold** — CLAUDE.md, this guide, `.env.example`, `.gitignore`, README,
   sample invoices. *Accept:* repo initialized + pushed, `.env` ignored.
2. ⬜ **Google setup** — create a Drive folder "Invoices Inbox" + a Google Sheet "Invoice Ledger"
   (paste the header row); connect a **Google OAuth2** credential in n8n (Drive + Sheets scopes).
   *Accept:* n8n can list the folder and read/write the sheet.
3. ⬜ **Config / `.env`** — record the Drive folder id + Sheet id; reuse Groq/Gemini/Telegram keys.
   *Accept:* values captured; a manual Sheets append from n8n works.
4. ⏳ **Slice 1 — the extractor (happy path):** Drive Trigger → Download → Extract from File →
   Groq strict-JSON extraction → Validate → append row to Sheet. *Accept:* a real sample invoice
   produces one correct row, `status=ok`, fields + math right.
   **Built** (`workflows/01_invoice_processor.json`, 7 nodes; brain pre-verified live on both
   samples). Slice 1's Parse node already sets `status` ok/review, so the validation logic ships
   here; Slice 2 adds dedup + the Telegram alert. *Awaiting in-n8n import + test.*
5. ⏳ **Slice 2 — validation routing + idempotency + alerts:** math/required-field checks set
   `status=review` + `issues`; Telegram alert on review; dedup on `file_id` so re-processing a
   file doesn't duplicate a row. *Accept:* a tampered invoice (totals don't add up) → `review` +
   alert; a re-run of the same file → no duplicate row.
   **Built (9 nodes):** Sheet step is now **Append or Update** matching on `file_id` (idempotent —
   re-processing updates the row, never duplicates), then **IF Review → Telegram "INVOICE NEEDS
   REVIEW" alert** (exceptions only; clean invoices stay silent).
   **VERIFIED 2026-06-21:** mismatch invoice → `status=review` + Telegram alert; clean re-drop →
   no duplicate row. Full Definition of Done met (happy path, exception, idempotency).
6. ⬜ **Slice 3 (optional) — scanned/image receipts:** branch on mime type; for images/scanned
   PDFs call Gemini vision to OCR+extract. *Accept:* a JPG/PNG receipt extracts correctly.
7. ⬜ **Polish:** README (pitch, architecture diagram, Drive→Sheet demo GIF), exported workflow
   JSON, sample invoices, repo About/topics/pin.

Each slice: smallest working path → add failure handling → test with a real sample → export +
document → report honestly.

---

## 5. Contracts (JSON between nodes)

**Groq extraction output (strict JSON the model must return; null for absent fields):**
```json
{
  "vendor": "string|null",
  "invoice_number": "string|null",
  "invoice_date": "YYYY-MM-DD|null",
  "due_date": "YYYY-MM-DD|null",
  "currency": "string|null",
  "subtotal": "number|null",
  "tax": "number|null",
  "total": "number|null",
  "line_items": [ { "description": "string", "qty": "number|null", "unit_price": "number|null", "amount": "number|null" } ]
}
```

**Validation (code) decides `status`:**
- `review` if: any of vendor/total/invoice_date missing; total not a number; or
  `|sum(line_items.amount) + (tax||0) - total|` exceeds a small tolerance (e.g. 0.02 * total).
- else `ok`. `issues` lists each failed check (human-readable).

**Sheet row:** the columns in §3. `file_id` is the dedup key.

---

## 6. Notes / open decisions

- **OCR scope:** Slice 1–2 target text-based PDFs via "Extract from File". Scanned/image receipts
  (Slice 3) need Gemini vision — kept separate so the core ships first.
- **Dedup:** by Drive `file_id` (stable). Optionally also vendor+invoice_number to catch the same
  invoice uploaded under a new file — note as enhancement.
- **Telegram:** reuse the bot; prefix messages clearly (e.g. "INVOICE REVIEW") so they're
  distinguishable from the other projects' alerts.
- **Sample data:** fabricated invoices live in `/samples` for reproducible testing (no real PII).
