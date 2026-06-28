---
name: vera-samples-e2e
description: Agentic Playwright e2e test of Vera's COMMERCIAL SAMPLE manufacturing line (part type "Commercial Sample"/CS, formerly "Sample"/SM) end to end — front+back full-mold finishing at pressing, the FINISHING_QC gate (with the stars/ratings toggle), and the box-only PACKING terminal — which diverge from the catalogue/maxipanel flow. Use this whenever the user wants to "test samples", "test commercial samples", "test the sample line", "test FINISHING_QC", "test packing / box terminal", "test the stars toggle", "samples e2e", or otherwise exercise the CS pipeline rather than the catalogue cycle. Do not assume vera-kiosk-e2e covers it — that skill walks a catalogue part to CRATING; samples take a different route (FINISHING_QC + PACKING) this skill owns.
---

# Vera Samples E2E — front/back finishing, FINISHING_QC, box PACKING

Drives a **commercial sample** part (part type `Commercial Sample`,
sku_code `CS`) through its own pipeline, which branches from the catalogue flow
after FRAME_PRESSING: catalogue ends `QUALITY_CHECK → PAINTING → CRATING`,
samples end `FINISHING_QC → PAINTING → PACKING` (a box-only terminal). Samples
also press with **front + back** finishing (4 layers, full-mold evaluation)
rather than per-slot. Composes with `vera-kiosk-e2e` for the shared stage
mechanics (scanning, photo upload, the star-rating QC widget) — this skill owns
only the sample-specific divergences. Drive via Playwright MCP, read pages
semantically, adapt to UI changes.

> Naming caution: the part type is **CS / "Commercial Sample"** (it was
> renamed from **SM / "Sample"** — migration #154/#155, live on prod
> 2026-06-25; `part_type.sku_code='CS'`, no `SM` row remains). `SP` is
> "Standard Panel" (a different type), and "SP1–SP8" in project notes are
> increment labels, not a part type. Don't confuse CS with SP.
>
> Legacy data may still carry `SM`/"Sample": ~17 PRESSING records still have
> `data.part_type = "Sample"` (resolves only via the `config.toml`
> `"Sample"="CS"` alias). Treat any `SM`/"Sample" you see in old snapshots as
> a stale alias of CS, not a live part type.

## Prerequisites

- Staging at `http://localhost:8787` (vera-web serving the working tree with
  auto-reload), fresh prod-clone DB at migration head. NEVER production.
- Login: an ADMIN/supervisor (drives `/product/*` and the kiosk). The kiosk
  operator `taller`/`8760` is an OPERATOR — fine for kiosk stations but 403 on
  `/product/*`.
- DB verification: `docker exec postgres-staging psql -U dev -d vera_db_stage`.
- **`process_record.data` is Postgres `json`, not `jsonb`.** Verification
  SQL that uses jsonb operators (`?`, `#>`, `jsonb_set`, `@>`) must cast
  `pr.data::jsonb` first, or it errors `operator does not exist: json ? unknown`.
  Plain `->`/`->>` work on `json` directly. (The read-only prod mirror's `\d+`
  misreports the column as `jsonb` — trust this note.)
- **Resolve stage ids by name — never hardcode them** (they are not
  contiguous: e.g. PRESSING=10, FINISHING_QC=18, PACKING=8 on current
  staging):
  `psql -tA -c "select id,name from process_stage order by name;"`

## S0 — preconditions (the sample line must be configured)

Samples need config the catalogue flow doesn't. Verify (and if missing, the
sample line isn't set up — report it as a blocker, don't fabricate it):

```sql
-- Commercial Sample part type: full-mold eval, 4 finishing layers
select id, sku_code, name, per_slot_evaluation, finishing_layer_count
  from part_type where sku_code='CS';            -- expect per_slot_evaluation=f, count=4
-- A sample mold (tagged to the CS part type) with its slots
select m.id, m.name, count(ms.id) slots from mold m
  join mold_slot ms on ms.mold_id=m.id
  where m.part_type_id=(select id from part_type where sku_code='CS')
  group by m.id, m.name;                          -- expect a multi-slot sample mold
-- A sample recipe whose route ends FINISHING_QC -> PAINTING -> PACKING
select rr.position, rr.stage_name, rr.use_ratings
  from recipe_route rr
  join recipe r on r.id=rr.recipe_id
  where r.part_type_id=(select id from part_type where sku_code='CS')
  order by r.id, rr.position;                      -- the sample route
-- FINISHING_QC + PACKING stages active, and a BOX- container with capacity
select id,name,is_active from process_stage where name in ('FINISHING_QC','PACKING');
```

PASS/FAIL: sample part type, sample mold (loaded on a press), sample recipe +
route, FINISHING_QC/PACKING active, and at least one `BOX-` container exist.

## S1 — PRESSING a sample (front + back finishing)

1. Load the sample mold on a press (`/product/pressing-resources/press/`).
2. Sample parts MUST enter via the recipe/WO-driven GENERATION, not a
   manual press. A manual press has no variant input, defaults variant
   to `000`, and binds the STALE/inactive recipe (CS+Dune variant 000,
   no route) so the part wrongly terminates at CRATING. Fire GENERATION
   first via the machine API so pressing binds the ACTIVE sample recipe
   (variant `001` = the FINISHING_QC -> PAINTING -> PACKING route;
   resolve the actual recipe id from `recipe_route` in S0, don't
   hardcode):
   - `POST /api/machine/process/generation/start` (header
     `X-Machine-Token` — read it with
     `docker exec vera-web sh -lc 'printf %s "$MACHINE_API_TOKEN"'`) body
     `{machine_id, part_id:"<uuid>", work_order_ref:"WO-...",
     recipe_reference:{part_type:"CS", variant:"001", surf:"DN"}}`.
     **`machine_id` is REQUIRED** (422 without it). Then
     `POST /api/machine/process/generation/complete?process_uid=<uid>&machine_id=<id>`
     with body **`{"data":{"success":true}}`** — the body MUST carry a top-level
     `data` object or the endpoint 500s (`generation_data.data` AttributeError;
     `GenerationCompleteData` defines no fields). The old
     `scripts/test_machine_generation_wo.py` driver is **gone** — POST directly.
   - Sanity: `GET /api/machine/recipe/manufacturing-file?part_type=CS&
     variant=001&surf=DN` returns the recipe id.
     (`part_type` here is the **sku_code** `CS`, resolved via
     `PartType.sku_code` — not the display name "Commercial Sample".)
   Then open the press form
   `/process-records/web/add/{PRESSING_ID}?part_id={uuid}&kiosk=true` —
   it derives **Part Type + Surface "From recipe"** (no manual select).
   After press start, verify `part.recipe_id` = the active recipe.
3. Select the press + **Part Type = Commercial Sample** (derived from the
   recipe when WO-driven). The press form renders **N numbered
   finishing-layer inputs** `slot_1..slot_N_finishing_layer`, where N = the
   CS part type's `finishing_layer_count` (4), **independent of the mold's
   slot count**
   (observed: a 16-slot Dune mold still shows 4 finishing inputs). Enter known
   ERP item codes (e.g. `A02002`, `A02001`, `A02003`, `A02005`); type slowly +
   Tab to validate. (Note: it is NOT "front/back finishing inputs" — that was a
   prior misread; front/back is the *defect* eval at completion, below.)
4. Submit + complete the press. Because `per_slot_evaluation` is false for CS,
   the COMPLETION form's defect eval renders as **front / back** faces
   (`slot_front_*` / `slot_back_*`, "Per-Panel Evaluation"), not per mold-slot.
   Set all defects = no, continuation = approved, upload a photo.
5. DB: the PRESSING `process_record.data` carries `slot_front`/`slot_back`
   defect dicts. The part's `product_sku` begins `CS…` (parent grammar
   `{PT}{SURF}{VER}`, e.g. `CSDN001`; the middle segment falls back to `01`
   when the surface `sku_code` is empty, giving `CS01001`).

PASS/FAIL: CS press = N(=4) finishing inputs at start + front/back defect eval
at completion; CS-prefixed SKU.

## S2 — TRIMMING → children

Scan the macropanel at `/kiosk/web/TRIMMING`, complete (photo + macropanel eval
+ per-slot child quality). Children are created; confirm in the server log
(`docker logs vera-web | grep "Created child Part"`) and DB. Children inherit
the sample identity and (if WO-driven) `recipe_id` + `work_order_ref`. Pick the
first child for the rest.

## S3 — walk the route (shared mechanics) until the QC stage

The sample route is whatever the recipe defines — read it from `recipe_route`
in S0 and follow it; **don't assume the catalogue order**. A real sample route
often **omits FRAME_PRESSING** and goes SANDING → (QC-family stage) directly.
Walk each route stage with `vera-kiosk-e2e` mechanics (scan → complete with
photo), and after each, assert the next PENDING record is the **route's** next
stage, not the registry default:

```sql
select pr.id, ps.name, pr.status from process_record pr
  join process_stage ps on ps.id=pr.process_stage_id
  where pr.part_id='{child_uuid}' order by pr.id;   -- must match recipe_route order
```
The headline divergence to assert: the route terminates at **PACKING**, never
CRATING. On current staging the active CS route (recipe 9, Dune variant 001) is
`GENERATION → PRESSING → TRIMMING → SANDING → QUALITY_CHECK → PAINTING →
FINISHING_QC → PACKING` — i.e. it runs **both** QC-family stages
(`QUALITY_CHECK` *before* PAINTING and `FINISHING_QC` *after*) and **omits
FRAME_PRESSING**. Read `recipe_route` and follow it exactly; don't assume a
single QC or the catalogue order. (Observed 2026-06-28; CS trims into 16
children on the 16-slot Dune mold.)

## S4 — the QC-family stage (FINISHING_QC or QUALITY_CHECK) + stars toggle

1. Scan the child at the route's QC stage (`/kiosk/web/FINISHING_QC` or
   `/kiosk/web/QUALITY_CHECK`). Either opens the QC-family form
   (`/kiosk/web/quality-check/{record_id}`) — same 5 outcomes as catalogue QC,
   but **no container assignment** here (containers come at PAINTING/PACKING).
2. **Stars toggle (the headline sample feature).** The form's detail depends
   on that route row's `use_ratings` — and the toggle applies to whichever
   QC-family stage the route uses:
   - `use_ratings = TRUE` (default): the 11-dimension 1–5 star matrix renders;
     rate all 5★, then the outcome unlocks.
   - `use_ratings = FALSE`: the form shows **outcome-only** (no star matrix).
   Verify the rendered form matches the route's `use_ratings` for the
   FINISHING_QC row. If you can author/flip a stars-off recipe variant, test
   both renderings — that the toggle actually changes the UI.
3. Pick **Approved**, upload a photo, complete.
4. DB: a `FINISHING_QC` record COMPLETED with the chosen `quality_outcome`; NO
   package/crate assignment in its data; PENDING PAINTING created.

PASS/FAIL: FINISHING_QC gates the sample (not QUALITY_CHECK); stars toggle
renders per `use_ratings`; approved → PAINTING.

## S5 — PAINTING (assign to a BOX, bulk-complete)

Scan at `/kiosk/web/PAINTING` → assign the part to a **`BOX-`** package (the
samples container; the dropdown should offer box packages). Then bulk-complete
by scanning the package barcode and confirming. Verify PAINTING COMPLETED and
PENDING PACKING created.

## S6 — PACKING (product-first box terminal — NEW form)

PACKING is now its own purpose-built station, NOT the shared crating
form. It is product-first: scan parts INTO a box, validate same SKU,
then it auto-completes + prints one box label when the box fills. You
need **two same-SKU** packing-eligible children to fill the pair-box.

1. Go to `/kiosk/web/PACKING` directly (no per-part scan into a crating
   form). Empty state reads "Scan first part to open a box".
2. Scan the FIRST eligible child (has a PENDING/IN_PROGRESS PACKING
   record, QC-approved, `crate_uid` empty). The box opens and PINS that
   part's `product_sku`; progress shows `1/N` (N = box capacity from
   `container_default('box')`, 2 today).
3. Scan the next part(s). Each is validated live via
   `GET /kiosk/web/packing/part-lookup?barcode=`: a different SKU, an
   ineligible / unknown / already-scanned part is rejected (no slot
   added). Exercise the gate: scan a child with a different
   `product_sku` and confirm the "different SKU" rejection.
4. The scan that FILLS the box AUTO-submits `POST
   /kiosk/web/packing/complete-box` (no separate tap). It auto-creates a
   `BOX-<7hex sha>` crate, assigns every part, completes their PACKING
   records, and prints ONE box label (best-effort; placeholder printer
   => `label_printed:false`). Success: "Box BOX-xxxxxxx packed", with
   Reprint / Start-new-box.
5. DB — terminal verification:

```sql
-- the auto-created box (sha id, NOT date-sequence)
select uid, capacity, current_count, status from crate
  where uid ~ '^BOX-[0-9a-f]{7}$' order by id desc limit 1;
-- both packed children
select uuid, product_sku, crate_uid, status from part
  where crate_uid = '{box_uid}';
-- expect: COMPLETED, same product_sku, crate_uid = the BOX-<sha>
```

PASS/FAIL: scan-first pins SKU; the same-SKU gate rejects mismatches;
filling the box auto-creates `BOX-<sha7>`, boxes all parts (records
COMPLETED), and prints one label. The box `crate_uid` is distinct from
PAINTING's `package_uid` (`PKG-`).

Watch — current child SKU grammar (post finishing-redesign migration,
live on prod). CS/SP/MP put the **child/panel code between surface and
finishing** and carry the finishing layer(s); CP keeps the legacy order:

| Type | Grammar | Example | Notes |
|------|---------|---------|-------|
| CS | `{PT}{SURF}{CHILD}{FIN1}{FIN2}{VER}` | `CSDNACMNC001` (12-char) | TWO finishing codes (front+back), sorted alphabetically |
| SP | `{PT}{SURF}{CHILD}{FIN}{VER}` | `SPELAEC001` (10-char) | ONE finishing — the child's paired slot (see below) |
| MP | `{PT}{SURF}{CHILD}{FIN}{VER}` | same order as SP | |
| CP | `{PT}{SURF}{FIN}{VER2}{CHILD}` | `CPBGEB01A` | legacy order; 2-char version |

Parent grammar is `{PT}{SURF}{VER}` (e.g. `CSDN001`, `SPEL001`; 3-char
recipe version, or 2-char `01` legacy for CP).

A CS child showing a **single** finishing code, or a `01`/empty finishing
segment, means the SKU mapping regressed. Note the part-type prefix here is
the **sku_code** (`CS`/`SP`/...), resolved from `part_type.sku_code` — a `SM`
prefix on a freshly-pressed part is a regression (the rename should yield
`CS`).

## Negatives / variants (run at least one)

- **Stars-off route:** with a FINISHING_QC route row `use_ratings=false`,
  confirm the QC form renders outcome-only (no star matrix) and still
  completes. The toggle is the sample line's distinguishing config.
- **Reject at FINISHING_QC:** an outcome of `rejected` must scrap the part
  (no PAINTING/PACKING); `reprocess_needed` sets `on_hold`. (Shared with
  `vera-kiosk-e2e` sad paths — verify the sample route honors them too.)

## Report

PASS/FAIL per step S0–S6 plus the variant. For each completed stage include
the `process_record` id + status and the key `data` fields proving the
divergence (front/back finishing at PRESSING, FINISHING_QC not QUALITY_CHECK,
`BOX-` terminal at PACKING, propagated outcome). For any FAIL: the URL, the
page snapshot, the relevant `process_record.data`/`part` row, and
`docker logs vera-web --tail 50`. If S0 fails (the sample line isn't
configured on this clone), report that as the blocker — the sample line is a
configured pipeline, not a default.

Known-benign: mold-image 404s on prod clones; AMQP name-resolution noise.
