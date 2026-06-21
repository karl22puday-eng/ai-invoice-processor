# Google Sheet template — "Invoice Ledger"

Create a Google Sheet named **Invoice Ledger**, rename the first tab to **Invoices**, and paste
this as **row 1** (the header). The n8n Google Sheets "Append" step maps to these columns by name.

```
processed_at	file_name	file_id	vendor	invoice_number	invoice_date	due_date	currency	subtotal	tax	total	line_items	status	issues	model
```

(Tab-separated — paste into A1 and it fills A1:O1.)

Notes:
- `file_id` is the **dedup key** — the workflow checks it before appending so the same file isn't
  filed twice.
- `status` is `ok` or `review`. Filter/conditional-format on it to make the exception queue pop.
- `line_items` is a JSON string, e.g. `[{"description":"Design","qty":1,"unit_price":900,"amount":900}]`.
- Suggested: freeze row 1, and add a filter view. Conditional format `status = review` → amber.
