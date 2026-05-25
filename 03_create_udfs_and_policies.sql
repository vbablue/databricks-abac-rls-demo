-- Databricks notebook source
-- MAGIC %md
-- MAGIC # ABAC + RLS Demo — Step 3: UDFs and ABAC Row-Filter Policies
-- MAGIC
-- MAGIC **One UDF per table shape.** A "shape" is a set of filterable columns. Two shapes here:
-- MAGIC - `product_plant` shape: `(src_sys_cd, plant_key, region)`
-- MAGIC - `sales_order` shape: `(src_sys_cd, order_key)`
-- MAGIC
-- MAGIC **One ABAC policy per shape.** The policy uses `has_tag_value()` to auto-attach to any table tagged with the right `rls_tag` value, and uses column tags to pass the right columns into the UDF.
-- MAGIC
-- MAGIC **Why this design:** new tables in a known shape need zero new UDFs and zero new policies. Only `ALTER TABLE ... SET TAGS` (step 2).
-- MAGIC
-- MAGIC ## UDF logic — what each rule check does
-- MAGIC
-- MAGIC For each rule in the user's groups:
-- MAGIC 1. **`lkp_cd1` predicate** — does the row pass the 1st column-attribute / value-list check? `ALL` or NULL = no restriction.
-- MAGIC 2. **`lkp_cd2` predicate** — AND'd with #1 (used for two-column policies).
-- MAGIC 3. **`restrict_flg='yes'` carve-out** — deny rows whose `lkp_cd1` value is in `restrict_value`.
-- MAGIC
-- MAGIC Multiple rules across multiple groups are OR'd via `BOOL_OR()` → user sees the union of allowed rows.
-- MAGIC
-- MAGIC **Mode B safety net:** if a rule references an attribute the current table doesn't have (e.g. group `group_apac_regions` filters on `region`, but `sales_order` has no `region` column), the UDF returns FALSE for that rule. Net effect: that group grants no access on tables outside its shape.

-- COMMAND ----------

-- MAGIC %run ./_config

-- COMMAND ----------

USE CATALOG ${c.catalog};
USE SCHEMA  ${c.schema};

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## UDF 1 — `rf_product_plant`
-- MAGIC
-- MAGIC Inputs are the values of the three filterable columns for one row. Returns TRUE if the user's groups (collectively) grant access to this row.

-- COMMAND ----------

CREATE OR REPLACE FUNCTION rf_product_plant(
  p_src_sys_cd STRING,
  p_plant_key  INT,
  p_region     STRING
)
RETURNS BOOLEAN
READS SQL DATA
DETERMINISTIC
COMMENT 'Row-filter for the product_plant shape: (src_sys_cd, plant_key, region). Uses BOOL_OR across the user''s groups for the union grant.'
RETURN (
  SELECT COALESCE(BOOL_OR(rule_passes), FALSE)
  FROM (
    SELECT
      ( CASE
          WHEN c.lkp_cd1 IS NULL OR c.lkp_value1 = 'ALL' THEN TRUE
          WHEN c.lkp_cd1 = 'src_sys_cd' THEN array_contains(split(c.lkp_value1, ','), p_src_sys_cd)
          WHEN c.lkp_cd1 = 'plant_key'  THEN array_contains(split(c.lkp_value1, ','), cast(p_plant_key AS STRING))
          WHEN c.lkp_cd1 = 'region'     THEN array_contains(split(c.lkp_value1, ','), p_region)
          ELSE FALSE   -- Mode B: rule targets a column not in this table → deny
        END
        AND
        CASE
          WHEN c.lkp_cd2 IS NULL OR c.lkp_value2 = 'ALL' THEN TRUE
          WHEN c.lkp_cd2 = 'src_sys_cd' THEN array_contains(split(c.lkp_value2, ','), p_src_sys_cd)
          WHEN c.lkp_cd2 = 'plant_key'  THEN array_contains(split(c.lkp_value2, ','), cast(p_plant_key AS STRING))
          WHEN c.lkp_cd2 = 'region'     THEN array_contains(split(c.lkp_value2, ','), p_region)
          ELSE FALSE
        END
        AND
        CASE
          WHEN c.restrict_flg IS NULL OR c.restrict_flg <> 'yes' THEN TRUE
          WHEN c.lkp_cd1 = 'src_sys_cd' THEN NOT array_contains(split(c.restrict_value, ','), p_src_sys_cd)
          WHEN c.lkp_cd1 = 'plant_key'  THEN NOT array_contains(split(c.restrict_value, ','), cast(p_plant_key AS STRING))
          WHEN c.lkp_cd1 = 'region'     THEN NOT array_contains(split(c.restrict_value, ','), p_region)
          ELSE FALSE
        END
      ) AS rule_passes
    FROM user_group_control_table c
    JOIN user_group_membership   m ON c.user_group = m.user_group
    WHERE m.user_email = current_user()
  ) per_rule
);

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## UDF 2 — `rf_sales_order`

-- COMMAND ----------

CREATE OR REPLACE FUNCTION rf_sales_order(
  p_src_sys_cd STRING,
  p_order_key  STRING
)
RETURNS BOOLEAN
READS SQL DATA
DETERMINISTIC
COMMENT 'Row-filter for the sales_order shape: (src_sys_cd, order_key). Mode B: rules referencing other columns deny.'
RETURN (
  SELECT COALESCE(BOOL_OR(rule_passes), FALSE)
  FROM (
    SELECT
      ( CASE
          WHEN c.lkp_cd1 IS NULL OR c.lkp_value1 = 'ALL' THEN TRUE
          WHEN c.lkp_cd1 = 'src_sys_cd' THEN array_contains(split(c.lkp_value1, ','), p_src_sys_cd)
          WHEN c.lkp_cd1 = 'order_key'  THEN array_contains(split(c.lkp_value1, ','), p_order_key)
          ELSE FALSE   -- Mode B
        END
        AND
        CASE
          WHEN c.lkp_cd2 IS NULL OR c.lkp_value2 = 'ALL' THEN TRUE
          WHEN c.lkp_cd2 = 'src_sys_cd' THEN array_contains(split(c.lkp_value2, ','), p_src_sys_cd)
          WHEN c.lkp_cd2 = 'order_key'  THEN array_contains(split(c.lkp_value2, ','), p_order_key)
          ELSE FALSE
        END
        AND
        CASE
          WHEN c.restrict_flg IS NULL OR c.restrict_flg <> 'yes' THEN TRUE
          WHEN c.lkp_cd1 = 'src_sys_cd' THEN NOT array_contains(split(c.restrict_value, ','), p_src_sys_cd)
          WHEN c.lkp_cd1 = 'order_key'  THEN NOT array_contains(split(c.restrict_value, ','), p_order_key)
          ELSE FALSE
        END
      ) AS rule_passes
    FROM user_group_control_table c
    JOIN user_group_membership   m ON c.user_group = m.user_group
    WHERE m.user_email = current_user()
  ) per_rule
);

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## ABAC Policies
-- MAGIC
-- MAGIC `has_tag_value('rls_tag', '<shape>')` matches any table in the schema with that tag.
-- MAGIC `has_tag_value('rls_attr', '<attr>')` picks the column with that attribute role.
-- MAGIC The `MATCH COLUMNS` clause produces a column-by-attribute mapping that the policy's `USING COLUMNS` clause then feeds to the UDF in the right argument order.

-- COMMAND ----------

-- Official CREATE POLICY clause order:
--   ON SCHEMA → COMMENT → ROW FILTER fn → TO principal → FOR TABLES
--   → WHEN → MATCH COLUMNS → USING COLUMNS
CREATE OR REPLACE POLICY rls_policy_product_plant
ON SCHEMA ${c.catalog}.${c.schema}
COMMENT 'product_plant shape — RLS for tables with (src_sys_cd, plant_key, region)'
ROW FILTER ${c.catalog}.${c.schema}.rf_product_plant
TO `account users`
FOR TABLES
WHEN has_tag_value('rls_tag', 'product_plant_filter')
MATCH COLUMNS
  has_tag_value('rls_attr', 'src_sys_cd') AS src_sys_cd,
  has_tag_value('rls_attr', 'plant_key')  AS plant_key,
  has_tag_value('rls_attr', 'region')     AS region
USING COLUMNS (src_sys_cd, plant_key, region);

-- COMMAND ----------

CREATE OR REPLACE POLICY rls_policy_sales_order
ON SCHEMA ${c.catalog}.${c.schema}
COMMENT 'sales_order shape — RLS for tables with (src_sys_cd, order_key)'
ROW FILTER ${c.catalog}.${c.schema}.rf_sales_order
TO `account users`
FOR TABLES
WHEN has_tag_value('rls_tag', 'sales_order_filter')
MATCH COLUMNS
  has_tag_value('rls_attr', 'src_sys_cd') AS src_sys_cd,
  has_tag_value('rls_attr', 'order_key')  AS order_key
USING COLUMNS (src_sys_cd, order_key);

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Verify

-- COMMAND ----------

SHOW POLICIES ON SCHEMA ${c.catalog}.${c.schema};

-- COMMAND ----------

DESCRIBE POLICY rls_policy_product_plant ON SCHEMA ${c.catalog}.${c.schema};

-- COMMAND ----------

DESCRIBE POLICY rls_policy_sales_order ON SCHEMA ${c.catalog}.${c.schema};
