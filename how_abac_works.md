# How RLS, UDF, Policy, and Tags work together

Think of it as four layers, each doing one thing. The customer sees RLS at the top; the other three are the wiring underneath.

```
LAYER 4  RLS (what the user experiences)              ← row filtering at query time
LAYER 3  Policy (the binding)                         ← "for tables tagged X, call UDF Y with these columns"
LAYER 2  UDF (the decision logic)                     ← "given these row values, does current_user() get this row?"
LAYER 1  Tags (the declarative metadata)              ← table-level shape + column-level attribute mapping
```

## Layer 1 — Tags (metadata)

Two governed tags on the schema:

| Tag | Where it's applied | What it says |
|---|---|---|
| `rls_tag` | **Table-level** | "This table follows shape `product_plant_filter`" (i.e., it has src_sys_cd + plant_key + region columns and should be RLS'd by that shape's rules). |
| `rls_attr` | **Column-level** | "This column is the `src_sys_cd` / `plant_key` / `region` / `order_key` attribute." Decouples physical column name from logical attribute name. |

Tags are **declarative**. They don't *do* anything by themselves — they just describe.

```sql
ALTER TABLE product_plant SET TAGS ('rls_tag' = 'product_plant_filter');
ALTER TABLE product_plant ALTER COLUMN region SET TAGS ('rls_attr' = 'region');
```

## Layer 2 — UDF (the decision)

One per shape. Pure function:
- **In:** one row's attribute values (`p_src_sys_cd`, `p_plant_key`, `p_region`)
- **Out:** `BOOLEAN` — is current_user() allowed to see this row?

Inside, it joins `user_group_control_table` (the rules) to `user_group_membership` (the who) and `BOOL_OR`s across all rules → "if any of my groups' rules grants this row, return TRUE."

```sql
CREATE FUNCTION rf_product_plant(p_src_sys_cd, p_plant_key, p_region) RETURNS BOOLEAN
RETURN (
  SELECT BOOL_OR(rule_passes) FROM (
    SELECT (CASE lkp_cd1 ...) AND (CASE lkp_cd2 ...) AND (CASE restrict ...) AS rule_passes
    FROM control_table c JOIN membership m ON c.user_group = m.user_group
    WHERE m.user_email = current_user()
  )
);
```

UDFs are **functions**. They have no idea which table they're filtering — they just answer questions about row values.

## Layer 3 — Policy (the binding)

The policy is the glue. It says: *"For any table in this schema that has the `rls_tag=product_plant_filter` tag, take whichever columns are tagged with `rls_attr=src_sys_cd`/`plant_key`/`region`, and call `rf_product_plant(...)` with those values. Filter the row out if the UDF returns FALSE."*

```sql
CREATE POLICY rls_policy_product_plant ON SCHEMA main.abac_demo
TO `account users`
FOR TABLES
WHEN has_tag_value('rls_tag', 'product_plant_filter')    ← which tables to attach to
MATCH COLUMNS
  has_tag_value('rls_attr', 'src_sys_cd') AS src_sys_cd,       ← name the columns by their logical attribute
  has_tag_value('rls_attr', 'plant_key')  AS plant_key,
  has_tag_value('rls_attr', 'region')     AS region
ROW FILTER rf_product_plant USING COLUMNS (src_sys_cd, plant_key, region);
```

The four parts of the policy answer four questions:

| Clause | Question it answers |
|---|---|
| `ON SCHEMA …` | Where do I live? (schema-scoped — applies broadly inside it) |
| `WHEN has_tag_value('rls_tag', '…')` | Which tables should I attach to? |
| `MATCH COLUMNS … has_tag_value('rls_attr', '…')` | Inside those tables, which physical column maps to which logical attribute? |
| `ROW FILTER … USING COLUMNS (…)` | Which UDF do I call, in what argument order? |

Policies are **the glue**. Without them, tags are inert metadata and UDFs are functions nobody calls.

## Layer 4 — RLS (the behavior)

When the customer runs a query, Unity Catalog enforces the policy transparently. The customer never sees the UDF call — they just see filtered rows.

---

## End-to-end sequence — what happens at query time

User runs: `SELECT * FROM product_plant`

```
1. Query planner sees table product_plant.
   |
2. Look up policies in this schema. Found: rls_policy_product_plant.
   |
3. Policy WHEN clause: does product_plant have tag rls_tag=product_plant_filter?
   ├── Read table tags. YES → policy attaches.
   └── (If no, policy is skipped — no RLS for this table.)
   |
4. Policy MATCH COLUMNS: for each logical attribute, find the column with the matching rls_attr tag.
   ├── src_sys_cd tag → column src_sys_cd
   ├── plant_key  tag → column plant_key
   └── region     tag → column region
   |
5. Query is rewritten to:
       SELECT * FROM product_plant
       WHERE rf_product_plant(src_sys_cd, plant_key, region) = TRUE
   |
6. For each row, the UDF runs:
   ├── SELECT rules FROM control_table JOIN membership ON user_group
   │   WHERE user_email = current_user()
   ├── For each rule: evaluate predicate1 AND predicate2 AND NOT-restricted
   └── BOOL_OR → TRUE if any rule grants, FALSE otherwise
   |
7. Engine emits only the TRUE rows.
```

---

## Concrete walkthrough — Scenario A

**Setup:** current user is in group `group_sys_a_only`. Control table row for that group:

| user_group | lkp_cd1 | lkp_value1 | lkp_cd2 | lkp_value2 | restrict_flg |
|---|---|---|---|---|---|
| `group_sys_a_only` | `src_sys_cd` | `sys_a` | NULL | NULL | NULL |

**Query:** `SELECT * FROM product_plant`

Row-by-row evaluation:

| src_sys_cd | plant_key | region | UDF returns | Visible? |
|---|---|---|---|---|
| sys_a | 111 | USA | rule passes: `'sys_a' in ['sys_a']` → TRUE | ✅ |
| sys_a | 444 | USA | TRUE | ✅ |
| sys_a | 888 | germany | TRUE | ✅ |
| sys_b | 222 | china | `'sys_b' in ['sys_a']` → FALSE | ❌ |
| sys_b | 555 | india | FALSE | ❌ |
| sys_b | 777 | china | FALSE | ❌ |
| sys_b | 999 | china | FALSE | ❌ |
| sys_c | 333 | mexico | FALSE | ❌ |
| sys_c | 333 | mexico | FALSE | ❌ |
| sys_c | 666 | brazil | FALSE | ❌ |

User sees 3 rows. Matches what 04_run_tests proved (`expected=3 actual=3 PASS`).

---

## Why this design — the punchline

The whole architecture pays off when you onboard a new table. Add `product_plant_v3`:

| Step | What you do | How much code |
|---|---|---|
| Create the table | Customer's normal DDL | — |
| Tag the table | `ALTER TABLE … SET TAGS ('rls_tag'='product_plant_filter')` | 1 line |
| Tag the columns | `ALTER TABLE … ALTER COLUMN … SET TAGS ('rls_attr'=…)` | 3 lines |
| Update the UDF? | **No.** | 0 lines |
| Update the policy? | **No.** | 0 lines |
| Update the control table? | **No** (existing groups apply via their existing rules) | 0 lines |

Scenario G in 04_run_tests proved this end-to-end on `product_plant_v2` (PASS).

Same payoff in the other direction — onboarding a new business group:

| Step | What you do | How much code |
|---|---|---|
| Insert one row into `user_group_control_table` | `INSERT INTO control VALUES ('new_group', …)` | 1 INSERT |
| Map users to the group (prod) | Add them to the AD group `is_account_group_member()` keys on | Outside Databricks |
| Update the UDF? | **No.** | 0 lines |
| Update the policy? | **No.** | 0 lines |
| Update any table tags? | **No.** | 0 lines |

This is the customer's actual "platform team scale problem" disappearing — adding new groups is a data write, not a DDL change, not a code review.

---

## What gives this its safety property — "Mode B"

Each UDF case statement ends with `ELSE FALSE`:

```sql
CASE
  WHEN c.lkp_cd1 = 'src_sys_cd' THEN array_contains(…, p_src_sys_cd)
  WHEN c.lkp_cd1 = 'plant_key'  THEN array_contains(…, cast(p_plant_key AS STRING))
  WHEN c.lkp_cd1 = 'region'     THEN array_contains(…, p_region)
  ELSE FALSE   -- rule references a column this UDF doesn't have → deny
END
```

If group `group_apac_regions` (filters on `region`) is evaluated against `sales_order` (no `region` column), the UDF can't match `c.lkp_cd1='region'` to any known parameter and falls into `ELSE FALSE`. That rule grants nothing on the wrong-shape table — even though the user is "in the group." Scenario SO-E proved this (`sales_order=0` for that user, `product_plant=4`).

That's the load-bearing safety property: a misconfigured rule denies access rather than leaking it.
