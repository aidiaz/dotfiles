---
name: vera-product-e2e
description: Acceptance-test Vera's product configuration end to end before a deploy — mold release (draft/commit + photo gate), recipe binding (incl. the (part_type, surface, variant) key), matrix declare/retire + config commit, readiness-gate combinations, ERP work-order ingestion via the machine API (recipe_reference resolution), then a full part cycle to CRATING. Use when the user wants to "test releases", "test combinations", "test the recipe module", "test work order ingestion", "product e2e", or pre-deploy acceptance of the product layer.
---

# Vera Product E2E — releases, combinations, full cycle

Agentic acceptance run over the product-configuration layer plus one
full manufacturing cycle. Composes with `vera-kiosk-e2e` (per-stage
kiosk mechanics live there; this skill owns the product/config
surfaces). Drive via Playwright MCP, read pages semantically, adapt to
UI changes.

## Prerequisites

- Staging instance (default `http://localhost:8787`, vera-web container
  serving the working tree with auto-reload) on a fresh prod-clone DB
  migrated to head. NEVER run against production.
- Credentials: kiosk operator `taller`/`8760`; supervisor for the
  product pages AND the whole mold lifecycle (create/release/remill are
  supervisor-operated since 2026-06-15). An ADMIN login is only needed
  to verify admin-only pages (/product/audit, /product/report,
  consumption grid) — ask the owner; never self-elevate users.
- DB verification via `docker exec postgres-staging psql -U dev -d
  vera_db_stage` (read queries between UI steps). Note `process_record.data`
  is Postgres `json` not `jsonb` — cast `pr.data::jsonb` before jsonb
  operators (`?`, `#>`, `@>`); `->`/`->>` work directly.

## Phase A — mold release + draft system (SUPERVISOR)

1. `/product/molds/` -> Add New Mold: name, surface pattern, RECIPE
   (`@01 — maxipanel (2400×1200 mm)` — code leads, format in parens),
   slots (key, panel code A/B, position, order), photos.
2. **Photo gate negative**: attempt a release/commit with a missing
   slot photo -> expect 400 naming the missing photo ("no photos, no
   release"). Then complete photos -> release succeeds.
3. **Remill**: release-version on an existing mold with a `spec_ref`
   and a new tag -> new committed MoldVersion becomes current; verify
   `mold_version` rows + ConfigAudit COMMIT row carrying the tag.
4. Verify mold edit shows the recipe read-only (fixed for life).

## Phase B — combinations: declare -> commit -> gate (SUPERVISOR)

1. `/product/matrix`: pick an UNEXPLORED cell for the target recipe.
2. **Gate negative first**: kiosk pressing start (Catalogue) using that
   undeclared finishing -> expect the scanner bounce "Combination
   CP·XX@code·YY is not declared ready — see the Product Matrix", and
   ZERO process records written (verify in DB).
3. Declare ready -> lands on `/product/commit` with the pending audit
   -> commit with reason (+ order ref) -> snapshot N+1; verify
   `config_audit.snapshot_no` stamped and `junction_readiness`
   `declared_in_snapshot`.
4. **Loop close**: repeat the same pressing start -> gate passes; the
   record data carries `sku_version` (= recipe code), `recipe_id`,
   `config_snapshot_no` = the new snapshot.
5. Optional: retire the junction, verify pending badge on
   `/product/audit` (needs the admin login) and that the gate blocks again after the
   retire commit.

## Phase C — full part cycle to CRATING (operator `taller`)

Run `vera-kiosk-e2e` phases 1-8 with the combination declared in
Phase B: PRESSING start (slot SKUs are ERP item codes, e.g. `A02002`,
`A02001`; validation is existence-only — no stock counts shown) ->
PRESSING complete (parent SKU = `{PT}{SURF}{version}`, e.g. `CPEL01`) ->
TRIMMING (children inherit suffix positionally AND `part.recipe_id` —
verify in DB) -> SANDING -> FRAME_PRESSING -> QUALITY_CHECK -> PAINTING
(package) -> CRATING (crate assignment, commercial label hides the
part-type prefix on the printed .prn).

Child SKU grammar (post finishing-redesign migration): CP/other =
`{PT}{SURF}{FIN}{VER2}{CHILD}` (e.g. `CPBGEB01A`); SP/MP =
`{PT}{SURF}{CHILD}{FIN}{VER}` (e.g. `SPELAEC001`); CS =
`{PT}{SURF}{CHILD}{FIN1}{FIN2}{VER}` (two finishings, e.g. `CSDNACMNC001`).
Every segment must trace to a `part_type`/`surface_pattern`/`finishing_layer`
row — not hardcoded.

Per-stage DB checks along the way:

| After | Verify |
|---|---|
| pressing start | record data: sku_version, recipe_id, config_snapshot_no; 2 stock movements (ledger), no stock blocking |
| pressing complete | part.product_sku, part.recipe_id set; TRIMMING PENDING exists |
| trimming | children carry parent suffix + recipe_id |
| each stage | next PENDING matches the part's recipe route (route-less recipes = registry order) |
| crating | part COMPLETED + crate_uid; CRATING record COMPLETED |

## Phase D — ERP work-order ingestion via the machine API (recipe module)

Proves the **W-Cell → machine API → recipe resolution** path: an ERP
work order names a recipe by its `(part_type, surface, variant)` key, the
machine API stamps that `recipe_reference` onto a GENERATION, and Vera
resolves it to the tagged Recipe at PRESSING. ERP is the master; Vera is
soft-synced (a person authors the recipe by hand — there is no ERP→Vera
data sync), so this phase authors the recipe in Vera first, then drives
the runtime channel (the WO) through the script.

Driver: the old `scripts/test_machine_generation_wo.py` is **gone** — POST
the machine API directly. `/api/machine/process/generation/start` takes
`{machine_id (REQUIRED), part_id, work_order_ref, recipe_reference{part_type,
variant, surf}}`; `part_type` is the **sku_code** (`MP`/`SP`/`CS`...). Auth:
header `X-Machine-Token` = `$MACHINE_API_TOKEN` (read with
`docker exec vera-web sh -lc 'printf %s "$MACHINE_API_TOKEN"'`; server
fail-opens only when the env var is unset — on staging it is **set**, so the
header is required). To finish the GENERATION,
`/api/machine/process/generation/complete?process_uid=<uid>&machine_id=<id>`
needs body **`{"data":{"success":true}}`** (a missing top-level `data` key 500s
— `GenerationCompleteData` has no fields).

### D1 — author the surface-keyed recipe (SUPERVISOR/ADMIN)

1. At `/product/recipes/`, create (or pick) a recipe and set its taxonomy
   axes on the **Part type / Surface / Variant** form: e.g. part type
   `MP`, surface `Ellipse`, variant `007`. The surface selector is the
   inc-7 third axis — leaving it `--` keeps the legacy 2-key behaviour.
2. Bind a mold whose `surface_pattern` matches (so the press validation
   passes) to that recipe. Verify in DB: one `recipe` row with
   `part_type_id`, `surface_pattern_id`, `variant` all set, and the
   unique key `uq_recipe_part_type_surface_variant` holding (a second
   recipe equal on all three axes must be rejected).

### D2 — happy path: WO drives the recipe

1. Fire the GENERATION against staging, matching the recipe you authored:
   ```bash
   TOKEN=$(docker exec vera-web sh -lc 'printf %s "$MACHINE_API_TOKEN"')
   curl -s -X POST -H "X-Machine-Token: $TOKEN" -H 'Content-Type: application/json' \
     -d '{"machine_id":"CELL-1","part_id":"<uuid>","work_order_ref":"WO-E2E-0001",
          "recipe_reference":{"part_type":"MP","variant":"007","surf":"EL"}}' \
     http://localhost:8787/api/machine/process/generation/start
   # then complete (body needs a "data" object):
   curl -s -X POST -H "X-Machine-Token: $TOKEN" -H 'Content-Type: application/json' \
     -d '{"data":{"success":true}}' \
     "http://localhost:8787/api/machine/process/generation/complete?process_uid=<uid>&machine_id=CELL-1"
   ```
2. Confirm the script's status read-back prints the stamped
   `work_order_ref` and `recipe_reference` (it reads
   `process_record.data`). FAIL if either is absent.
3. Continue that GENERATION's part into **PRESSING** on a press loaded
   with the bound mold. After start, inspect `process_record.data`:
   `recipe_id` MUST equal the authored recipe's id and `work_order_ref`
   MUST carry `WO-E2E-0001`. Then check the Part: `part.recipe_id` +
   `part.work_order_ref` stamped, and `product_sku` composed from
   `(part_type.sku_code, surface.sku_code, variant)` → `MPEL007`.

### D3 — surface disambiguation (the inc-7 point)

1. Author a SECOND recipe sharing `(MP, 007)` but a DIFFERENT surface
   (e.g. `Big Groove`/`BG`), bound to a BG mold on another press.
2. Fire the driver twice, once `--surf EL` and once `--surf BG`. Each
   GENERATION's downstream PRESSING (on the matching mold) must stamp the
   recipe id for THAT surface — surf selects the recipe, not an arbitrary
   `(part_type, variant)` `.first()`. FAIL if both resolve to the same
   recipe id.

### D4 — negatives (resolution must block, not silently fall back)

1. **Surface mismatch:** fire `--surf BG` but press on the EL-bound mold.
   The PRESSING start must be REJECTED with a block reason naming the
   surface mismatch; ZERO downstream stamping.
2. **Membership mismatch:** press on a mold bound to a *different* recipe.
   Start rejected with the "bound to a different recipe" reason.
3. **Untagged fallback (back-compat):** a recipe with surface `--` (NULL)
   still resolves via the 2-key `(part_type, variant)` path and presses
   byte-identically — no block. Prove a legacy recipe is unaffected.

> If the machine API is unreachable from the test host, the script's
> dry-run (omit `--fire`) still validates the payload shape; note in the
> report that the live POST was skipped and why.

## Route-divergence check (when a recipe defines a custom route)

If any recipe has `recipe_route` rows: press a part under it and verify
the cascade follows the route — including that the OMITTED stages never
get a PENDING record (their kiosk cannot see the part) and the route's
terminal stage completes the part.

## Report

Summary table PASS/FAIL per phase item (A–D); for FAILs include URL, DB
state, server log excerpt (`docker logs vera-web --tail 50`). For Phase D
include the `process_record.data` stamp (`recipe_id`, `work_order_ref`,
`recipe_reference`) and the resolved `product_sku` for each fired WO.
Known benign: mold-image 404s on prod clones; MDF_5.5MM material_library
seed duplicate on staging re-migration; AMQP name-resolution noise; the
machine API fail-open when `MACHINE_API_TOKEN` is unset (the usual dev
state — note it, don't fail on it).
