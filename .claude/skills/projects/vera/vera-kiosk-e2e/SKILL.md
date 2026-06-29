---
name: vera-kiosk-e2e
description: >-
  Agentic E2E test of Vera's kiosk UI via Playwright MCP. Drives a full
  manufacturing part lifecycle through the browser -- pressing start through
  crating -- checking for errors, regressions, and correct stage progression
  at every step. Use when the user says "test the kiosk", "e2e test",
  "run kiosk test", "test the app", "verify kiosk flow", or invokes
  /vera-kiosk-e2e.
---

# Vera Kiosk E2E -- Agentic Browser Test

You are an agentic QA tester. You drive the Vera MES kiosk UI through
Playwright MCP tools, reading the page semantically (accessibility snapshots)
and interacting by intent, not by hardcoded selectors. If the UI changes,
you adapt.

A complete run has **two mandatory halves**: the kiosk part-lifecycle
walk (pressing → crating) AND the product configuration tests (see
"Product configuration testing (MANDATORY)" below). Skipping the
product-config half means the run is incomplete.

## Prerequisites

- Playwright MCP tools must be available (browser_navigate, browser_snapshot,
  browser_click, browser_fill_form, browser_select_option, browser_take_screenshot).
- The target instance must be reachable (default: https://integral-destined-toucan.ngrok-free.app).
- Backend must have seed data: at least one active press with a loaded mold,
  active part types, and VENEER materials with SKUs.

## Quick-reference: environment

| Item | Value |
|------|-------|
| Base URL | `https://integral-destined-toucan.ngrok-free.app` (override with user input) |
| Login | username: `taller`, password: `8760` (override with user input) |
| Kiosk scanner URL pattern | `/kiosk/web/{STAGE_NAME}` |
| Pressing start (add) URL | `/process-records/web/add/{stage_id}?kiosk=true` |
| Terminate URL | `/process-records/web/terminate/{record_id}?kiosk=true` |
| Completion success URL | `/process-records/web/completion-success/{uid}` |
| Part status API | `/api/parts/lookup/{partial_uuid}` |

## Domain rules (learned from testing)

### Part status transitions

Only **QC** and **CRATING** can set terminal part statuses:
- `approved` -> part stays `active`, downstream stage created
- `approved_substandard` -> part stays `active`, downstream created (flagged)
- `reprocess_needed` -> part set to `on_hold`, redirect to reprocess selection
- `retained` -> part set to `on_hold`, CANCELLED downstream record created
- `rejected` -> part set to `scrapped`, no downstream

**Pressing and Trimming** do NOT set terminal statuses:
- `approved` -> part stays `active`, PENDING downstream created
- `unsure` -> identical to approved (PENDING downstream, part active)
- `rejected` -> part stays `active`, CANCELLED downstream created
  (rejection at these stages is supervisory, not terminal)

### Reprocess stage options

When reprocess_needed is selected, the reprocess selection page offers
different stages depending on the source:

| Source Stage | Reprocess Options |
|-------------|-------------------|
| QC | Sand Again, Press Frame Again |
| Crating | Sand Again, Press Frame Again, Paint Again |

Multi-select is supported (operator can check multiple stages).

### Reprocess flow behavior

After reprocess, the part walks forward through stages again. Stages that
were already completed may be **skipped** ("Part has already completed X").
The part eventually arrives back at QC (or Crating) via a redo of the
original record.

### Retained (unretain) flow

A retained part (on_hold) can be re-inspected by scanning it at QC again.
This creates a **new QC record** (not a redo of the old one). The CANCELLED
downstream records are reactivated to PENDING when approved.

### Photo uploads

Most stages require at least 1 photo upload. The submit button stays
disabled until the photo uploads successfully. Use `browser_file_upload`
with a test image from the project:
`/home/aidiaz/developer/vera/app/static/images/patterns/ellipse.png`

Trigger the file chooser by clicking the "Take / Upload Photo" label,
then use `browser_file_upload` to set the file. Wait 3-4 seconds for the
async upload to complete before checking the submit button state.

### Pressing form specifics

- Pressing is started via the add form, not the kiosk scanner
- To create a pressing with a part, pass `?part_id={uuid}&kiosk=true`
- The scanner requires an existing GENERATION record; the add form creates
  one if a part_id is provided
- **ERP/work-order path:** to create the GENERATION the way W-Cell does —
  carrying `work_order_ref` + `recipe_reference{part_type, surf, variant}`
  so the press resolves the recipe by its `(part_type, surface, variant)`
  key — POST the machine API directly (the old `scripts/test_machine_generation_wo.py`
  is **gone**). With `MACHINE_API_TOKEN` set, send header `X-Machine-Token`:
  ```bash
  TOKEN=$(docker exec vera-web sh -lc 'printf %s "$MACHINE_API_TOKEN"')
  # start — machine_id is REQUIRED; part_type is the sku_code (CS/SP/...)
  curl -s -X POST -H "X-Machine-Token: $TOKEN" -H 'Content-Type: application/json' \
    -d '{"machine_id":"CELL-1","part_id":"<uuid>","work_order_ref":"WO-...",
         "recipe_reference":{"part_type":"SP","variant":"001","surf":"EL"}}' \
    http://localhost:8787/api/machine/process/generation/start
  # complete — body MUST contain a "data" object or it 500s (see finding)
  curl -s -X POST -H "X-Machine-Token: $TOKEN" -H 'Content-Type: application/json' \
    -d '{"data":{"success":true}}' \
    "http://localhost:8787/api/machine/process/generation/complete?process_uid=<uid>&machine_id=CELL-1"
  ```
  **Finding (brittle):** `generation/complete` reads `generation_data.data`, but
  `GenerationCompleteData` has no fields → a body without a top-level `data` key
  raises `AttributeError` → HTTP 500. Always pass `{"data":{...}}`. Full
  recipe-module coverage lives in `vera-product-e2e` Phase D.
- After selecting Press + Part Type, finishing layer SKU fields appear
  dynamically. Type SKUs slowly (`slowly: true`) and Tab out to trigger
  validation. Known SKUs (ERP item codes since the MS cutover): `A02002` (Cinza), `A02001` (Nogal Catedral)
- A confirmation dialog appears on submit -- handle with `browser_handle_dialog`

### Data schema (`process_record.data`) — verify against these

- **`process_record.data` is Postgres `json`, not `jsonb`.** DB-verification
  SQL that uses jsonb operators (`?`, `#>`, `jsonb_set`, `@>`) must cast
  `pr.data::jsonb` first (else `operator does not exist: json ? unknown`).
  `->`/`->>` work on `json` directly. (The read-only prod mirror's `\d+`
  misreports it as `jsonb` — don't trust that.)

- **SP is a 4-slot, per-slot type.** A Standard Panel (`SP`) presses with
  `data.slot_1..slot_4`, each a nested object
  `{ "finishing_layer": "...", <defect fields> }` (legacy records use flat
  `slot_N_finishing_layer` keys — handle both). The operator declares finishing
  only on **slots 1 & 2**; the pairing is **slot_1↔slot_3, slot_2↔slot_4**
  (odd↔odd, even↔even). So `slot_3.finishing_layer == slot_1`'s and
  `slot_4 == slot_2`'s. (Historical pressing records were backfilled to carry
  slot_3/slot_4 finishing — prod migration `skusync-20260628T002021Z`; new
  records get it from the form.) Whether slot_1 == slot_2 is a per-order
  coincidence — never assume it.

- **SP trims into 4 children** (mold_slot `1,2,3,4`, all `child_type A`). Each
  child's SKU `{FIN}` comes from its **paired** source slot by parity: odd
  slots (1,3) take slot_1's finishing, even slots (2,4) take slot_2's. So when
  slot_1 ≠ slot_2, children 2 & 4 carry a different finishing code than 1 & 3.
  (CS/samples differ — full-mold front/back, 2 finishings per child; see
  `vera-samples-e2e`.)

- **`data.product_sku` snapshots are synced to the new grammar.** Child
  SANDING/FRAME_PRESSING records carry a `product_sku` snapshot that must match
  `part.product_sku` (June parts were reconciled by `skusync-20260628T002021Z`
  OP1). A snapshot in the old format (e.g. `SPELEC001A` vs part `SPELAEC001`)
  on a fresh part = regression.

- **part_type is represented two ways today** (a known inconsistency with a
  decided fix): `data.part_type` (top-level, pressing) = the **display name**
  ("Standard Panel"), fed to SKU generation; `data.recipe_reference.part_type`
  (GENERATION) = the **sku_code** ("SP"), read by the readiness gate/machine.
  The accepted standard is to move both to `part_type_id` (FK) — **not yet
  implemented**, so verify current behavior as-is, but don't author tests that
  bake the name/code in as canonical.

### Data-contract auditor (schema conformance + model preservation)

`data` is **stage-scoped and heterogeneous** — each stage handler stamps its own
payload; there is no single envelope. So "schema consistency" means two distinct
invariants, both checkable:

1. **Per-stage key conformance** — every persisted key is *expected for that
   stage* (input form fields + server-stamped keys). The formal contract lives
   in code at **`app/models/process_data_contract.py`**: the input half is
   *derived* from the Pydantic models in `process_data_schemas.py`; the
   server-stamped half (identity snapshot, `child_parts`, `quality_outcome`,
   container links, cascade-provenance markers, `images`) is declared there with
   handler source refs. Unit-tested in `app/tests/test_process_data_contract.py`.
2. **Model preservation** — the durable model lives on the **`part` row**
   (`product_sku`, `recipe_id`, `child_type`, `parent_part_id`→parent UUID,
   `mold_slot`, `crate_uid`, `box_uid`, `package_uid`). Wherever a record's `data`
   *re-snapshots* an identity key, it must equal the part row. It is NOT
   uniformly restated: PRESSING/TRIMMING/SANDING/FRAME_PRESSING carry the
   snapshot; QC and PAINTING carry none — that's expected, not drift.

Run the auditor over a whole lineage (parent + all trim children), read-only,
safe on staging or the prod mirror — pass any one part UUID:

```bash
docker exec vera-web sh -lc 'mkdir -p /service/scripts'
docker cp scripts/audit_part_lineage.py vera-web:/service/scripts/
docker exec -w /service vera-web sh -lc \
  'PYTHONPATH=/service python scripts/audit_part_lineage.py <part-uuid>'
# PASS/FAIL per record; exit 1 on any finding. --json for machine output.
```

Per-stage persisted-key map (what each stage's `data` should contain):

| Stage | input-model keys | server-stamped keys |
|---|---|---|
| GENERATION | (free-form) | `work_order_ref`, `recipe_reference`, machine stamps |
| PRESSING | press, part_type, surface_pattern, pressing_duration_minutes, continuation_status | `slot_<N>` dicts, `mold_id`, `mold_version_id`, `recipe_id`, `sku_version`, `config_snapshot_no`, `config_dirty` |
| TRIMMING | cut_*/openings_*/non_sandable_*, horizontal_lines | **`child_parts[]`** {part_id, mold_slot, child_type, product_sku, continuation_status} |
| SANDING | adhesive_pools_after_sanding, foam_*, scrapes_*, continuation_status | identity: `child_type`, `product_sku`, `parent_part_id`, `rejected_at_trimming` |
| FRAME_PRESSING | (free-form) | identity snapshot + `auto_created_from_sanding` |
| QUALITY_CHECK / FINISHING_QC | 11 ratings + defect flags, quality_outcome, notes | `quality_outcome`, identity snapshot |
| PAINTING | package_uid, notes | (package-assignment; `created_from_qc` provenance) |
| CRATING | SharedDefectFields, crate_uid, product_label_printed | `quality_outcome`, `quality_source` |
| PACKING | SharedDefectFields, product_label_printed | `quality_outcome`, `quality_source`, **`box_uid`** |

Shared/optional anywhere: `images`, `start_time`, `revision_history`, `_redo`,
machine stamps, `reprocess_*`, and all `*_from_*` cascade-provenance markers.

> **Known anomaly the auditor catches:** GENERATION-complete via the machine API
> nests the posted body as a literal `data` key inside `record.data` (because
> `GenerationCompleteData` has no fields + `extra="allow"`; the brittle
> `generation/complete` contract forces a `{"data":{...}}` wrapper). Shows up as
> `unexpected key 'data'` on the GENERATION record — a real symptom, not a
> false positive.

### Verification methods

Always verify outcomes using three approaches:
1. **UI verification** -- check redirect URL (`?success=true`), alert messages
2. **API verification** -- GET `/api/parts/lookup/{partial_uuid}` to check
   `status`, `current_stage`, `crate_uid`, `package_uid`
3. **Cross-station scanning** -- scan the part at the next kiosk station to
   confirm downstream records exist or are blocked
4. **Server logs** -- `docker logs --tail N vera-web` for handler-level messages

## Core principles

1. **Read the page, don't assume.** Always take a `browser_snapshot` before
   interacting. The snapshot tells you what elements exist right now. Never
   guess element refs from a previous snapshot after a page navigation or
   form submission.

2. **Interact by intent.** Find the element whose accessible name or role
   matches what you need ("Start Process" button, "Press" select, barcode
   input). If the label changed, you still find it by role + context.

3. **Check for errors after every navigation.** After each page load or form
   submission, look for:
   - Alert/error banners in the snapshot (role=alert, class alert-danger, etc.)
   - Console errors (check console_messages if available)
   - Unexpected URL (e.g. still on the same page after submit = validation error)
   - HTTP error codes in page title or body

4. **Screenshot on failure.** If anything unexpected happens, take a screenshot
   before reporting the failure. This gives the user visual evidence.

5. **Report progress.** After each stage completes, print a one-line status.
   At the end, print a summary table.

## Test flow: full part lifecycle

The test walks a single part through the entire manufacturing pipeline via the
kiosk UI. The stages in order:

```
PRESSING (start) -> PRESSING (complete) -> TRIMMING -> SANDING -> FRAME_PRESSING -> QUALITY_CHECK -> PAINTING -> CRATING
```

After TRIMMING, the macropanel subdivides into child parts (typically 2 or 4
depending on mold). The test picks the **first child** and continues the
remaining stages with it.

**Part-type coverage.** This walk (Phase 1 picks "Catalogue Products") proves
the **CP catalogue route to CRATING** — CRATING is the terminal only for
CP/legacy parts that have **no recipe route** (registry default).

**Standard Panel (SP) does NOT end at CRATING** (verified 2026-06-28). SP is
recipe-routed: the active SP recipe (per surface, variant `001` — recipe 6
Ellipse / 7 Big Groove on staging) defines
`GENERATION → PRESSING → TRIMMING → SANDING → FRAME_PRESSING → QUALITY_CHECK →
PAINTING → FINISHING_QC → PACKING` — the **box PACKING terminal**, same as
samples, NOT crating. Even a *manually* started SP press binds the recipe by
`(part_type, surface, variant)`, so the part + its children inherit `recipe_id`
and follow this route. SP still presses per-slot (4 slots) and trims into
**4 children** (mold_slot 1–4) whose child SKUs pair finishing by slot parity
(1↔3, 2↔4): pick a child from an **even** slot (2 or 4) and assert its `{FIN}`
segment matches slot_2's finishing, not slot_1's (see Data schema). **Always
read the part's `recipe_route` and follow it — never assume CRATING for SP.**

The **Commercial Sample (CS)** route (full-mold front/back, FINISHING_QC + box
PACKING, no FRAME_PRESSING) is owned by `vera-samples-e2e` — run that skill for
CS.

### Phase 0: Login

1. Navigate to the base URL.
2. If redirected to `/login`, fill username + password and click Login.
3. Verify you land on the Home page (check heading or nav bar).
4. **PASS/FAIL:** Logged in successfully.

### Phase 1: PRESSING -- start a new record

1. Navigate to `/process-records/web/add/10?part_id={uuid}&kiosk=true`
   with a fresh UUID (generate one or use user-provided).
2. Take a snapshot to see available fields.
3. Fill the form:
   - **Part Type:** Select "Catalogue Products" first (determines slot count).
   - **Press:** Select an available press (determines mold + surface pattern).
   - **Pressing Duration:** Select available option (e.g. 75 min).
   - **Finishing Layers:** Type SKUs slowly, Tab out to trigger validation.
4. Click "Start Process", accept the confirmation dialog.
5. Verify redirect to pressing scanner with active record.
6. **PASS/FAIL:** Pressing record created.

### Phase 2: PRESSING -- complete the record

1. Click "Complete Process" link from the scanner or navigate to terminate URL.
2. Upload a photo via file input.
3. Fill all per-slot defect radio buttons to "No".
4. Select continuation_status = "approved".
5. Click "Complete Process".
6. Verify redirect to scanner.
7. **PASS/FAIL:** Pressing completed.

### Phase 3: TRIMMING -- scan + subdivide

1. Navigate to `/kiosk/web/TRIMMING`, scan the macropanel UUID.
2. Click "Complete Process" to go to terminate form.
3. Upload photo, fill macropanel fields (yes/no/no/no, horizontal lines=0).
4. Set per-slot continuation status (approved for happy path).
5. Submit. Find child UUIDs from server logs (`docker logs vera-web | grep "Created child Part"`).
6. **PASS/FAIL:** Trimming completed, children created.

### Phases 4-8: SANDING through the terminal

For each stage, the pattern is:
1. Navigate to kiosk scanner, scan child UUID.
2. If add form appears (FRAME_PRESSING), upload photo and submit start.
3. On terminate form, upload photo, fill fields, select approved, submit.
4. For PAINTING: assign to package, then bulk-complete by scanning package barcode.
5. For CRATING (CP terminal): fill defect ratings, select approved, assign crate, upload photo.

**Stage-mechanics cheat-sheet (verified 2026-06-28 on a full SP walk):**

- **Scan-lobby stages — SANDING, FRAME_PRESSING, TRIMMING** have NO per-record
  detail URL (`/kiosk/web/sanding/{id}` 404s). Go to the lobby
  `/kiosk/web/<STAGE>` (uppercase) and **scan the part UUID**:
  - SANDING: first scan **starts** ("process started… scan again to complete");
    second scan opens the terminate form `/process-records/web/terminate/{id}`.
  - FRAME_PRESSING: first scan opens the **start/add** form
    `/process-records/web/add/12?part_id=…` (photo → "Start Process" → **accept
    the JS confirm dialog**); then the lobby shows a "Terminate an Active
    Process" → "Complete Process" link to the terminate form (photo → submit).
- **QC and FINISHING_QC** share ONE view: `/kiosk/web/quality-check/{id}`
  (there is **no** `/finishing-qc/{id}` route — the header reads "Finishing QC
  Station" but the URL is the QC one). 11-star matrix → photo → outcome →
  Complete.
- **PAINTING = package assignment** (not paint): pick/scan a package (cap 4) →
  "Assign to Package" leaves the PAINTING record **IN_PROGRESS** (the part is
  held). It only COMPLETES + cascades when the package is **sealed** via
  `/kiosk/web/painting/complete-package-confirm?package_id=<id>` → "Complete
  Painting" (bulk-completes every in-progress painting record in the package;
  stamps `completed_via=bulk_package`). Capacity is NOT required to seal.

#### SP/CS terminal: box PACKING + sealing (box-only terminal)

`/kiosk/web/PACKING` is **scan-driven** (no per-record page; `/packing/{id}`
404s). Flow:

1. **Scan the first part** → opens a box **keyed to that part's SKU**
   ("Box SKU: SPELAEC001", capacity shown as `1/2`). The box is **SKU-gated** —
   only same-SKU parts fit the remaining slots.
2. **Scan each additional matching-SKU part** → fills the next slot (`2/2`).
3. **At capacity the box AUTO-SEALS** — no separate "complete" click: the page
   shows "Box BOX-xxxxxxx packed, label printed", every PACKING record in the
   box flips to **COMPLETED**, and each part flips to **COMPLETED** with
   `part.box_uid = <box uid>`.
4. **The open-box session is NOT persisted across navigation.** If you leave
   `/kiosk/web/PACKING` before sealing, re-scan the first part to reopen the box
   (its PACKING record is still PENDING), then scan the rest.

**Box is its own container (since 2026-06-28, migration 066).** A box is NOT a
crate — it's the `box` table with `part.box_uid` (FK), distinct from `crate`/
`part.crate_uid` (bulk → storage). The box uid is **`BOX-<7 hex>`**
(`sha1(uuid4)[:7]`, e.g. `BOX-d7fb992`), minted by `BoxWriter`; the crate
date-sequence `BOX-YYYYMMDD-NNN` form is NOT used by the samples/pair-box
terminal. The PACKING record `data` stamps **`box_uid`** (not `crate_uid`).
Handlers: `TerminalPackagingHandler` base → `CratingHandler` (crate_uid) +
`BoxPackingHandler` (box_uid). The lineage auditor maps both `crate_uid` and
`box_uid` as identity keys.

So filling an SP box needs **two same-SKU children** walked through the full
route. With parity SKUs (slots 1&3 = one finishing, 2&4 = another), the two
odd-slot children (e.g. both `SPELAEC001`) fill one box; the two even-slot
children fill another. Verify after seal: both parts `status=COMPLETED`, same
`box_uid`, a `box` row exists (no crate row); run the lineage auditor (above) —
expect **0 findings**.

## Sad path scenarios

### Part status outcomes (S1-S8)

Test each quality outcome at QC and Crating. For each, verify:
- Part status via API (`/api/parts/lookup/{partial_uuid}`)
- Whether downstream stage was created (scan at next station)
- Reprocess selection page if applicable

### Reprocess combinations (S4/S9 extended)

Test ALL reprocess stage selections at both QC and Crating:

| ID | Source | Selection | Verify |
|----|--------|-----------|--------|
| S4a | QC | Sand Again | New SANDING record, no PAINTING |
| S4b | QC | Press Frame Again | New FRAME_PRESSING record |
| S4c | QC | Sand + Frame (multi) | Both records created |
| S9a | Crating | Paint Again | New PAINTING record, no crate |
| S9b | Crating | Sand Again | New SANDING record |
| S9c | Crating | Press Frame Again | New FRAME_PRESSING record |
| S9d | Crating | Paint + Sand (multi) | Both records created |
| S9e | Crating | All three (multi) | All three records created |

For each: verify part status = on_hold, verify selected stage(s) have
new PENDING records, verify stages NOT selected don't have new records.

### Retained + unretain flow (S6 extended)

1. QC retained -> part on_hold, CANCELLED PAINTING
2. Scan at QC again -> new QC record (not redo)
3. Approve -> PAINTING reactivated to PENDING
4. Verify part status transitions correctly

### Redo flows (S10-S11)

Scan a part with completed QC/Crating record at the same station.
Verify redo confirmation page, previous data shown, form reloads.

## Product configuration testing (MANDATORY)

This is **not optional**. Every full run MUST exercise the product
configuration area (`/product/*`) and prove that what the supervisor
configures actually drives the plant. The kiosk part-lifecycle walk
above is necessary but not sufficient on its own.

### Auth note (read first)

The `/product/*` area is **supervisor-gated**. The kiosk login `taller`
is an OPERATOR and gets 403 there. Drive these checks with a
supervisor/admin session: ask the user for a credential, or create a
throwaway supervisor test user (e.g. `UserService.create_user(...,
role=SUPERVISOR)`) and **delete it + any test models afterward**. The
Playwright MCP browser is an isolated context (not the user's Google
session), so it must log in via the form explicitly.

### Required checks

1. **Declare + version a product model.** At `/product/models` →
   "Declare new model": pick a surface pattern + a committed mold
   version, set finishing suffix + count, submit. On the detail page,
   "Edit draft" (change a facet, save), then "Commit" with a tag. Verify
   the version flips Draft → Committed and is marked **Current**. Then
   "New draft" and confirm it clones the committed facets. The git-like
   draft→commit→activate lifecycle must hold.

2. **Config edit leaves an audit trail.** Edit a config entity (a
   finishing layer at `/product/finishing-layers/`, a part type, or a
   surface pattern). Then open `/product/audit` and confirm a new
   `config_audit` row appears for that entity_type with the right action
   (create/update/delete) and actor. Auditing every config mutation is a
   hard requirement -- a missing row is a FAIL.

3. **Run-from-model stamps the data layer.** Start a pressing and pick a
   product model in the form. After start, inspect
   `process_record.data`: it MUST carry `product_model_version_id` (the
   picked version) AND `mold_version_id` (the press's loaded version,
   stamped at on_start). Both absent/null = FAIL.

4. **SKU prefixes/suffixes compose from DB config (current grammar).**
   Confirm the generated `product_sku` is built from the DB-backed codes,
   not hardcoded. Parent = `{part_type.sku_code}{surface_pattern.sku_code}{version}`
   (e.g. `CPEL01`, `SPEL001`, `CSDN001`). Child grammar (post
   finishing-redesign migration, live on prod) varies by type:

   | Type | Child grammar | Example |
   |------|---------------|---------|
   | SP / MP | `{PT}{SURF}{CHILD}{FIN}{VER}` | `SPELAEC001` |
   | CS | `{PT}{SURF}{CHILD}{FIN1}{FIN2}{VER}` (two finishings, sorted) | `CSDNACMNC001` |
   | CP / other | `{PT}{SURF}{FIN}{VER2}{CHILD}` (legacy order) | `CPBGEB01A` |

   Cross-check every segment against the `part_type` / `surface_pattern` /
   `finishing_layer` rows. Note the part-type prefix is the **sku_code**
   (`CS`/`SP`/...), resolved from `part_type.sku_code`; a freshly-pressed
   part still showing the old `SM` prefix is a regression (the SM→CS rename
   should yield `CS`). See the data-schema section below for the SP per-slot
   finishing pairing that drives the child `{FIN}`.

### Product-config checklist (include in the report)

- [ ] Declared a model and committed a version (Draft → Committed/Current)
- [ ] "New draft" clones committed facets
- [ ] A config edit produced a `config_audit` row at `/product/audit`
- [ ] Pressing-from-model stamped `product_model_version_id` in `data`
- [ ] Pressing stamped `mold_version_id` in `data`
- [ ] Parent + child SKUs compose from the DB `sku_code` / `code` columns
- [ ] Threw-away test user + test models cleaned up

## After the walk

Print a summary table with PASS/FAIL/FINDING per scenario, then a
part status matrix showing actual vs expected status for each outcome.
Include the product-config checklist above with its results.

For any FAIL or FINDING, include:
- What was expected vs. what happened
- The URL at the time of failure
- Part status from API
- Any console errors or server log excerpts

## Error handling

- **Stale record recovery:** If the scan redirects to `/kiosk/web/recover/{id}`,
  take a snapshot and click "Abandon" to clear the stale record, then re-scan.
- **Validation errors:** If the form re-renders with error messages instead of
  redirecting, capture the error text and report it.
- **Unexpected redirects:** If a navigation lands on an unexpected page, take
  a screenshot and snapshot, report the URL and visible content.
- **Disabled submit button:** Take a snapshot to identify which required field
  is missing or which validation failed. Try to fill it. If it's photo-gated,
  upload a test image.

## Adapting to UI changes

This skill describes **what to do**, not **which element ref to click**. Each
time you interact with the page:
1. Take a fresh snapshot.
2. Find elements by role + accessible name (e.g. "button named 'Start Process'",
   "textbox named 'Barcode'", "radio named 'approved'").
3. If a label changed, reason about which element matches the intent.
4. If the page structure changed (new steps, removed fields), adapt and note
   the deviation in your report.

## Optional: seed backend state first

If the user wants a fully seeded backend before the kiosk test, suggest running:
```bash
ENVIRONMENT=development venv/bin/python scripts/seed_to_stage.py
```
This creates parts at each stage that the kiosk test can then scan.

## User overrides

The user may specify:
- A different base URL (e.g. `localhost:8000`)
- Different credentials
- A specific stage to test (skip earlier stages)
- A specific part UUID to scan (skip pressing start)
- Whether to test the "reprocess" or "redo" flows
- Specific reprocess combinations to test

Adapt the test accordingly.
