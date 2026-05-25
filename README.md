# Databricks Unity Catalog — ABAC + RLS Demo

A working, end-to-end demonstration of a **scale-friendly row-level-security pattern** built on Unity Catalog's ABAC (attribute-based access control) primitives.

The pattern in one sentence: **one ABAC policy per table shape, governed tags drive policy attachment to tables, a single control table drives per-group filter logic.** Add a new table = 4 ALTER lines. Add a new group = 1 INSERT. Never touch the UDF or the policy.

See [`how_abac_works.md`](how_abac_works.md) for the architectural explainer with diagrams and a concrete walkthrough.

---

## What's in this repo

| File | Purpose |
|---|---|
| `_config.py` | **Edit this first.** Single source of truth for catalog + schema. All notebooks `%run` it. |
| `00_setup_schema.sql` | Catalog + schema + two governed tags (`rls_tag`, `rls_attr`) and their allowed values |
| `01_create_tables_and_data.sql` | 4 tables (control, membership, two demo data tables) + seed rows |
| `02_apply_tags.sql` | Tag the demo tables (table-level shape tag + column-level attribute tags) |
| `03_create_udfs_and_policies.sql` | 2 row-filter UDFs (one per shape) + 2 ABAC `ROW_FILTER` policies |
| `04_run_tests.sql` | 13 scenarios — inclusion, exclusion, AND, cross-shape reuse, Mode B safety, scale-via-tag |
| `how_abac_works.md` | Architectural explainer — four layers, query-time flow, the safety property |

---

## Prerequisites

- A Databricks workspace on AWS, Azure, or GCP with **Unity Catalog** enabled
- **Governed tags + ABAC policies preview** enrolled (file via your Databricks AE if not already on)
- **DBR 15.4+** on the SQL warehouse or compute that runs the notebooks
- A user with `CREATE CATALOG` (or use an existing catalog and skip step 0), plus `CREATE TAG / CREATE FUNCTION / MANAGE POLICY` on the target schema

---

## Quick start

1. **Import** all seven files into a single workspace folder
2. **Edit `_config.py`** — set `CATALOG` and `SCHEMA` to where you want the demo to live

   ```python
   CATALOG = "main"        # <-- change to your catalog
   SCHEMA  = "abac_demo"   # <-- change to your schema
   ```

   The defaults assume your workspace has a writeable `main` catalog. If it doesn't (some enterprise tenants restrict it), change `CATALOG` to one you can create a schema under. You need `CREATE SCHEMA` on the catalog and the ABAC preview enabled.

3. **Run notebooks in order** — `00`, `01`, `02`, `03`, `04`
4. **Watch `04_run_tests.sql`** walk through 13 scenarios with expected row counts in the markdown right above each query

Every notebook starts with `%run ./_config` — no per-notebook edits needed. Re-pointing the demo at a different catalog/schema is a one-file change.

---

## The four-layer pattern (at a glance)

```
LAYER 4  RLS (what the user experiences)              ← row filtering at query time
LAYER 3  Policy (the binding)                         ← "for tables tagged X, call UDF Y with these columns"
LAYER 2  UDF (the decision logic)                     ← "given these row values, does current_user() get this row?"
LAYER 1  Tags (the declarative metadata)              ← table-level shape + column-level attribute mapping
```

- **One UDF per *table shape*** (set of filterable columns), not per table. New tables of the same shape don't need a new UDF.
- **One ABAC policy per shape**. Uses `has_tag_value()` to auto-attach to tables by tag. New tables don't need policy edits.
- **One control table** holds per-group rules. New groups are an `INSERT`, not DDL.

---

## The two demo shapes

| Shape | Filterable columns | Demo table |
|---|---|---|
| `product_plant_filter` | `(src_sys_cd, plant_key, region)` | `product_plant` |
| `sales_order_filter` | `(src_sys_cd, order_key)` | `sales_order` |

Both shapes share the same control table. A single group rule can apply to one shape, both shapes, or neither — depending on which attributes it references. The Mode B safety net (see explainer) ensures that a rule referencing an attribute the current table doesn't have denies access rather than leaking it.

---

## Test scenarios (13 in total)

Covered in `04_run_tests.sql`, each with expected row count in the markdown:

**`product_plant` shape**
- A — single value inclusion
- B — multi-value CSV inclusion
- C — two-column AND with `ALL` wildcard
- D — deny-list exclusion
- E — allow-list + carve-out in the same rule
- F — three groups filtering the same table on three *different* columns; F.2 multi-group union
- G — scale: create a new table, tag it, policy applies automatically

**`sales_order` shape**
- SO-A — single-column inclusion on `order_key`
- SO-B — two-column AND on `(src_sys_cd, order_key)`
- SO-C — exclusion on `order_key`
- SO-D — cross-shape reuse (a group defined for `product_plant` works on `sales_order` because they share `src_sys_cd`)
- SO-E — Mode B safety (a rule referencing missing column denies)
- SO-F — multi-group union across shapes

---

## Production swap-in

Replace the `user_group_membership` join inside each row-filter UDF with `is_account_group_member(c.user_group)`. Drop the `user_group_membership` table. Account-level identity (your IdP) now drives access.

The control table stays as data — operations adds/edits group rules without DDL or PR review.

---

## Mental model

Three orthogonal axes to think about:

1. **Table shape** — the set of filterable columns. Small constant (handful of shapes across hundreds of tables).
2. **Groups** — business roles, AD groups, etc. Grows over time, lives as data in the control table.
3. **Specific tables** — instances of a shape. Grows fastest. Onboarding cost = 4 ALTER lines.

The pattern works because *shape* is the smallest dimension. Policy investment is amortized across every table of the same shape.

---

## Caveats

- **Governed tags are a Unity Catalog ABAC preview feature.** The `CREATE TAG … SET VALUES` syntax with allowed-values constraints needs the preview enrolled. The same pattern works on plain tags (drop the `SET VALUES`) — you just lose the value-validation safety net.
- **Performance.** The UDF runs once per row and joins two small tables (the user's groups). For very high-frequency point lookups, materialize the user's effective rule set into a session-scoped temp view.
- **Demo membership table is scaffolding.** In production, `is_account_group_member()` replaces it. Don't ship the `user_group_membership` table.

---

## License

[MIT](LICENSE) — fork, adapt, ship.
