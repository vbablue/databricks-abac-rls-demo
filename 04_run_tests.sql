-- Databricks notebook source
-- MAGIC %md
-- MAGIC # ABAC + RLS Demo — Step 4: Walkthrough Tests
-- MAGIC
-- MAGIC Each scenario flips the current user's group membership in `user_group_membership`, then queries the demo tables. The expected row count for each is in the markdown right above the query.
-- MAGIC
-- MAGIC **Why a control table for group membership?** In production this entire `user_group_membership` table goes away — the row-filter UDFs call `is_account_group_member(<group_name>)` directly. The control table makes the demo runnable by a single user without account-admin help.
-- MAGIC
-- MAGIC ## Scenarios in this notebook
-- MAGIC
-- MAGIC | # | Group | Filter | Expect on `product_plant` | Expect on `sales_order` |
-- MAGIC |---|---|---|---|---|
-- MAGIC | A | `group_sys_a_only` | `src_sys_cd='sys_a'` | 3 rows | 3 rows |
-- MAGIC | B | `group_sys_a_and_c` | `src_sys_cd IN ('sys_a','sys_c')` | 6 rows | 6 rows |
-- MAGIC | C | `group_us_admin` | `src_sys_cd=ALL AND region='USA'` | 2 rows | 0 rows (Mode B) |
-- MAGIC | D | `group_demo_exclude_b` (created here) | exclude sys_b | 6 rows | 7 rows |
-- MAGIC | E | `group_demo_carveout` (created here) | allow sys_a,sys_b,sys_c, carve out sys_a | 7 rows | 7 rows |
-- MAGIC | F | three groups on different columns | union | varies — see below | varies |
-- MAGIC | G | scale via tag — new table inherits the policy | 1 row | n/a |
-- MAGIC | SO-A | `group_orders_explicit` | `order_key IN (O100,O200,O300)` | 0 (Mode B) | 3 rows |
-- MAGIC | SO-B | `group_sys_a_orders` | `src_sys_cd=sys_a AND order_key IN (O100,O101)` | 0 | 2 rows |
-- MAGIC | SO-C | `group_orders_no_o300` | exclude O300/O301/O302 | 0 | 7 rows |
-- MAGIC | SO-D | `group_sys_a_only` cross-shape reuse | 3 rows | 3 rows |
-- MAGIC | SO-E | `group_apac_regions` Mode B safety | 4 rows | 0 rows |
-- MAGIC | SO-F | multi-group union across shapes | 3 rows | 5 rows |

-- COMMAND ----------

-- MAGIC %run ./_config

-- COMMAND ----------

USE CATALOG ${c.catalog};
USE SCHEMA  ${c.schema};

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Setup baseline — what the data looks like

-- COMMAND ----------

SELECT * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

SELECT user_group, business_group_name, lkp_cd1, lkp_value1, lkp_cd2, lkp_value2, restrict_flg, restrict_value
FROM user_group_control_table ORDER BY user_group;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario A — Inclusion, single column, single value
-- MAGIC Group `group_sys_a_only` → `src_sys_cd='sys_a'`. **Expect 3 rows.**

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_sys_a_only');
SELECT * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario B — Inclusion, CSV multi-value
-- MAGIC Group `group_sys_a_and_c` → `src_sys_cd IN ('sys_a','sys_c')`. **Expect 6 rows.**

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_sys_a_and_c');
SELECT * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario C — Two-column AND with the `ALL` wildcard
-- MAGIC Group `group_us_admin` → `src_sys_cd=ALL AND region='USA'`. **Expect 2 rows.**

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_us_admin');
SELECT * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario D — Exclusion with `restrict_flg='yes'`
-- MAGIC Add a temp rule that allows all `src_sys_cd` but excludes `sys_b`. **Expect 6 rows.**

-- COMMAND ----------

INSERT INTO user_group_control_table VALUES
  ('group_demo_exclude_b','DemoExcl',
   'src_sys_cd','ALL', NULL, NULL,
   'yes','sys_b',
   current_timestamp(), current_user());

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_demo_exclude_b');

SELECT * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario E — Allow-list + carve-out in the same rule
-- MAGIC Allow sys_a,sys_b,sys_c; carve out sys_a. **Expect 7 rows** (4 sys_b + 3 sys_c).

-- COMMAND ----------

INSERT INTO user_group_control_table VALUES
  ('group_demo_carveout','DemoCarveout',
   'src_sys_cd','sys_a,sys_b,sys_c', NULL, NULL,
   'yes','sys_a',
   current_timestamp(), current_user());

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_demo_carveout');

SELECT * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC # Scenario F — same table, three groups, three *different* filter columns
-- MAGIC The punchline. Same table, same UDF, same ABAC policy, three users each scoped on a different column.
-- MAGIC
-- MAGIC | Group | Filter column | Filter value | Expect |
-- MAGIC |---|---|---|---|
-- MAGIC | `group_sys_a_only`   | `src_sys_cd` | `sys_a`          | 3 rows |
-- MAGIC | `group_apac_regions` | `region`     | `china,india`  | 4 rows |
-- MAGIC | `group_plant_333`  | `plant_key`  | `333`          | 2 rows |

-- COMMAND ----------

-- sys_a: filter on src_sys_cd
DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_sys_a_only');
SELECT 'sys_a: filter on src_sys_cd' AS scenario, * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- sys_b: filter on REGION (different column!)
DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_apac_regions');
SELECT 'sys_b: filter on region' AS scenario, * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- sys_c: filter on PLANT_KEY (yet another column!)
DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_plant_333');
SELECT 'sys_c: filter on plant_key' AS scenario, * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ### F.2 — multi-group union
-- MAGIC User in all three groups. Each group's grants OR together.
-- MAGIC **Expect 9 rows** — `sys_a ∪ china/india ∪ plant_key=333`. The one excluded row: sys_c/666/brazil (it's sys_c but plant_key isn't 333; sys_a and sys_b rules don't grant it either).

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES
  (current_user(),'group_sys_a_only'),
  (current_user(),'group_apac_regions'),
  (current_user(),'group_plant_333');

SELECT * FROM product_plant ORDER BY plant_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario G — Scale via ABAC tags
-- MAGIC Create a brand-new table. Tag it. Confirm the same policy applies — no new DDL.

-- COMMAND ----------

CREATE OR REPLACE TABLE product_plant_v2 (
  src_sys_cd STRING, plant_key INT, prod_code STRING, region STRING
) USING DELTA;

INSERT INTO product_plant_v2 VALUES
  ('sys_a', 1001, 'a', 'USA'),
  ('sys_b', 1002, 'b', 'china'),
  ('sys_c', 1003, 'c', 'mexico');

-- The four ALTER statements are the *only* per-table cost
ALTER TABLE product_plant_v2 SET TAGS ('rls_tag' = 'product_plant_filter');
ALTER TABLE product_plant_v2 ALTER COLUMN src_sys_cd SET TAGS ('rls_attr' = 'src_sys_cd');
ALTER TABLE product_plant_v2 ALTER COLUMN plant_key  SET TAGS ('rls_attr' = 'plant_key');
ALTER TABLE product_plant_v2 ALTER COLUMN region     SET TAGS ('rls_attr' = 'region');

-- COMMAND ----------

-- Switch to sys_a-only; new table should already be filtered
DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_sys_a_only');

SELECT * FROM product_plant_v2;
-- Expect 1 row: sys_a/1001/a/USA

-- COMMAND ----------

-- MAGIC %md
-- MAGIC # sales_order shape — same patterns, different shape

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario SO-A — Inclusion on `order_key` (a column unique to this shape)
-- MAGIC Group `group_orders_explicit` → `order_key IN ('O100','O200','O300')`. **Expect 3 rows.**

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_orders_explicit');
SELECT * FROM sales_order ORDER BY order_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario SO-B — Two-column AND on `(src_sys_cd, order_key)`
-- MAGIC Group `group_sys_a_orders` → `src_sys_cd='sys_a' AND order_key IN ('O100','O101')`. **Expect 2 rows.**

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_sys_a_orders');
SELECT * FROM sales_order ORDER BY order_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario SO-C — Exclusion on `order_key`
-- MAGIC Group `group_orders_no_o300` → allow all, exclude O300/O301/O302. **Expect 7 rows.**

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_orders_no_o300');
SELECT * FROM sales_order ORDER BY order_key;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario SO-D — Cross-shape reuse
-- MAGIC `group_sys_a_only` was defined for `product_plant`, but because it filters on `src_sys_cd` (a column both shapes have), it works on `sales_order` automatically. No new rule needed.
-- MAGIC **Expect:** sales_order=3, product_plant=3.

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_sys_a_only');

SELECT 'sales_order' AS tbl, count(*) AS visible FROM sales_order
UNION ALL
SELECT 'product_plant', count(*) FROM product_plant;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario SO-E — Mode B safety net
-- MAGIC `group_apac_regions` filters on `region`, which `sales_order` doesn't have.
-- MAGIC On `product_plant` → 4 rows (china + india). On `sales_order` → 0 rows (Mode B denies).

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_apac_regions');

SELECT 'sales_order' AS tbl, count(*) AS visible FROM sales_order
UNION ALL
SELECT 'product_plant', count(*) FROM product_plant;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Scenario SO-F — Multi-group union across shapes
-- MAGIC User in `group_sys_a_only` AND `group_orders_explicit`.
-- MAGIC **Expect:** sales_order=5 (`sys_a ∪ {O100,O200,O300}` = `{O100,O101,O102,O200,O300}`), product_plant=3 (only sys_a group applies; Mode B denies the order_key rule there).

-- COMMAND ----------

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES
  (current_user(), 'group_sys_a_only'),
  (current_user(), 'group_orders_explicit');

SELECT 'sales_order' AS tbl, count(*) AS visible FROM sales_order
UNION ALL
SELECT 'product_plant', count(*) FROM product_plant;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Cleanup — restore demo state

-- COMMAND ----------

DELETE FROM user_group_control_table
  WHERE user_group IN ('group_demo_exclude_b','group_demo_carveout');

DROP TABLE IF EXISTS product_plant_v2;

DELETE FROM user_group_membership WHERE user_email = current_user();
INSERT INTO user_group_membership VALUES (current_user(), 'group_see_all');

SELECT 'reset' AS status, user_group FROM user_group_membership WHERE user_email = current_user();
