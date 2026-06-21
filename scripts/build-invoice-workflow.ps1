# Generates workflows/01_invoice_processor.json  (Slice 1: Drive -> extract -> Groq -> validate -> Sheet).
# Re-run after edits:  powershell -File scripts/build-invoice-workflow.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$out  = Join-Path $root 'workflows\01_invoice_processor.json'
New-Item -ItemType Directory -Force -Path (Join-Path $root 'workflows') | Out-Null

$FOLDER = '1EO713lhE3-oKzpItLe68tymeKudj00EY'
$SHEET  = '1Jno1JLlyaj1BrIsbv09Tc8U35kyLNJl5dKZjn3vOZiQ'

# ---------- Code: Prep Extract (build the extraction prompt, carry file metadata) ----------
$jsPrep = @'
// Input = Extract from File output ($json.text). Build the strict-JSON extraction prompt.
const s = v => (v == null ? '' : String(v)).trim();
const text = s($json.text).slice(0, 12000);   // cap grounding size
const meta = $('Google Drive Trigger').item.json;
const systemPrompt =
  'You are an invoice/receipt data extraction engine. Extract ONLY fields present in the ' +
  'document; if a field is absent return null, never guess. Do NOT recompute or correct any ' +
  'numbers -- copy every amount exactly as printed (this lets downstream validation catch errors). ' +
  'Return STRICT JSON only (no prose, no markdown) with exactly these keys: ' +
  '{"vendor":string|null,"invoice_number":string|null,"invoice_date":"YYYY-MM-DD"|null,' +
  '"due_date":"YYYY-MM-DD"|null,"currency":string|null,"subtotal":number|null,"tax":number|null,' +
  '"total":number|null,"line_items":[{"description":string,"qty":number|null,' +
  '"unit_price":number|null,"amount":number|null}]}.';
const userPrompt = 'INVOICE TEXT:\n' + text;
return { systemPrompt, userPrompt, file_name: s(meta.name), file_id: s(meta.id) };
'@

# ---------- Code: Parse and Validate (parse model JSON, reconcile math, set status) ----------
$jsParse = @'
const prep = $('Prep Extract').item.json;
const s = v => (v == null ? '' : String(v)).trim();
const num = v => { const n = parseFloat(String(v == null ? '' : v).replace(/[^0-9.\-]/g, '')); return isFinite(n) ? n : null; };
let ai = null;
try { ai = JSON.parse($json.choices[0].message.content); } catch (e) { ai = null; }
const issues = [];
if (!ai) { issues.push('extraction JSON parse failed'); ai = {}; }
const vendor = s(ai.vendor);
const total = num(ai.total), subtotal = num(ai.subtotal), tax = num(ai.tax);
const items = Array.isArray(ai.line_items) ? ai.line_items : [];
const sumLines = items.reduce((a, li) => a + (num(li && li.amount) || 0), 0);
if (!vendor) issues.push('missing vendor');
if (total == null) issues.push('missing or invalid total');
if (!s(ai.invoice_date)) issues.push('missing invoice_date');
if (total != null) {
  const calc = sumLines + (tax || 0);
  if (Math.abs(calc - total) > 0.02 * Math.abs(total))
    issues.push('total mismatch: lines+tax=' + calc.toFixed(2) + ' vs total=' + total.toFixed(2));
}
const status = issues.length ? 'review' : 'ok';
return {
  processed_at: new Date().toISOString(),
  file_name: prep.file_name,
  file_id: prep.file_id,
  vendor: vendor,
  invoice_number: s(ai.invoice_number),
  invoice_date: s(ai.invoice_date),
  due_date: s(ai.due_date),
  currency: s(ai.currency),
  subtotal: subtotal,
  tax: tax,
  total: total,
  line_items: JSON.stringify(items),
  status: status,
  issues: issues.join('; '),
  model: 'llama-3.3-70b-versatile'
};
'@

# ---------- expression bodies ----------
$groqBody = '={{ JSON.stringify({ model: "llama-3.3-70b-versatile", temperature: 0, response_format: { type: "json_object" }, messages: [ { role: "system", content: $json.systemPrompt }, { role: "user", content: $json.userPrompt } ] }) }}'

# Telegram review alert (plain text; pulls from Parse and Validate via paired item)
$tgText = @'
=INVOICE NEEDS REVIEW
File: {{ $('Parse and Validate').item.json.file_name }}
Vendor: {{ $('Parse and Validate').item.json.vendor || 'n/a' }}
Total: {{ $('Parse and Validate').item.json.currency }} {{ $('Parse and Validate').item.json.total }}
Issues: {{ $('Parse and Validate').item.json.issues }}
'@

# ---------- nodes ----------
$nodes = @(
  [ordered]@{ parameters=[ordered]@{
        pollTimes=[ordered]@{ item=@( [ordered]@{ mode='everyMinute' } ) };
        triggerOn='specificFolder';
        folderToWatch=[ordered]@{ __rl=$true; value=$FOLDER; mode='id' };
        event='fileCreated'; options=@{} };
    id='n-trigger'; name='Google Drive Trigger'; type='n8n-nodes-base.googleDriveTrigger'; typeVersion=1; position=@(240,300) },

  [ordered]@{ parameters=[ordered]@{ operation='download';
        fileId=[ordered]@{ __rl=$true; value='={{ $json.id }}'; mode='id' };
        options=@{} };
    id='n-download'; name='Download File'; type='n8n-nodes-base.googleDrive'; typeVersion=3; position=@(460,300);
    retryOnFail=$true; maxTries=3; waitBetweenTries=2000 },

  [ordered]@{ parameters=[ordered]@{ operation='pdf'; binaryPropertyName='data'; options=@{} };
    id='n-extract'; name='Extract from File'; type='n8n-nodes-base.extractFromFile'; typeVersion=1; position=@(680,300) },

  [ordered]@{ parameters=[ordered]@{ mode='runOnceForEachItem'; jsCode=$jsPrep };
    id='n-prep'; name='Prep Extract'; type='n8n-nodes-base.code'; typeVersion=2; position=@(900,300) },

  [ordered]@{ parameters=[ordered]@{ method='POST'; url='https://api.groq.com/openai/v1/chat/completions';
        authentication='genericCredentialType'; genericAuthType='httpHeaderAuth';
        sendBody=$true; specifyBody='json'; jsonBody=$groqBody; options=@{} };
    id='n-groq'; name='Groq Extract'; type='n8n-nodes-base.httpRequest'; typeVersion=4.2; position=@(1120,300);
    retryOnFail=$true; maxTries=3; waitBetweenTries=2000 },

  [ordered]@{ parameters=[ordered]@{ mode='runOnceForEachItem'; jsCode=$jsParse };
    id='n-parse'; name='Parse and Validate'; type='n8n-nodes-base.code'; typeVersion=2; position=@(1340,300) },

  [ordered]@{ parameters=[ordered]@{ operation='appendOrUpdate';
        documentId=[ordered]@{ __rl=$true; value=$SHEET; mode='id' };
        sheetName=[ordered]@{ __rl=$true; value='gid=0'; mode='list'; cachedResultName='Invoices' };
        columns=[ordered]@{ mappingMode='autoMapInputData'; value=@{}; matchingColumns=@('file_id'); schema=@() };
        options=@{} };
    id='n-sheet'; name='Append or Update Sheet'; type='n8n-nodes-base.googleSheets'; typeVersion=4.5; position=@(1560,300);
    retryOnFail=$true; maxTries=3; waitBetweenTries=2000 },

  # ----- Slice 2: exception alert on review -----
  [ordered]@{ parameters=[ordered]@{ conditions=[ordered]@{
        options=[ordered]@{ caseSensitive=$true; leftValue=''; typeValidation='loose' };
        conditions=@( [ordered]@{ id='cond-review'; leftValue='={{ $(''Parse and Validate'').item.json.status }}'; rightValue='review';
          operator=[ordered]@{ type='string'; operation='equals' } } );
        combinator='and' } };
    id='n-ifreview'; name='IF Review'; type='n8n-nodes-base.if'; typeVersion=2; position=@(1780,300) },

  [ordered]@{ parameters=[ordered]@{ resource='message'; operation='sendMessage'; chatId='7237369464'; text=$tgText; additionalFields=@{} };
    id='n-telegram'; name='Review Alert'; type='n8n-nodes-base.telegram'; typeVersion=1.2; position=@(2000,200);
    retryOnFail=$true; maxTries=2; waitBetweenTries=1500 }
)

# ---------- connections ----------
function One($to) { return @{ main = ,(,([ordered]@{ node=$to; type='main'; index=0 })) } }
$connections = [ordered]@{
  'Google Drive Trigger' = One 'Download File'
  'Download File'        = One 'Extract from File'
  'Extract from File'    = One 'Prep Extract'
  'Prep Extract'         = One 'Groq Extract'
  'Groq Extract'         = One 'Parse and Validate'
  'Parse and Validate'   = One 'Append or Update Sheet'
  # Slice 2: file the row (idempotent upsert on file_id), then alert only if it needs review.
  'Append or Update Sheet' = One 'IF Review'
  'IF Review'            = @{ main = @(
                              (,([ordered]@{ node='Review Alert'; type='main'; index=0 })),
                              @()
                            ) }
}

$workflow = [ordered]@{
  name='01 Invoice Processor'; nodes=$nodes; connections=$connections;
  active=$false; settings=@{ executionOrder='v1' }
}

$json = $workflow | ConvertTo-Json -Depth 40
[System.IO.File]::WriteAllText($out, $json)
Write-Output "Wrote $out"
$null = Get-Content $out -Raw | ConvertFrom-Json
Write-Output "Valid JSON. Nodes: $($nodes.Count)"
