-- Databricks notebook source
-- MAGIC %md
-- MAGIC # ABAC + RLS Demo — Step 0: Schema and Tag Taxonomy
-- MAGIC
-- MAGIC **What this notebook does:**
-- MAGIC 1. Creates the catalog (if not exists) and schema for the demo
-- MAGIC 2. Creates the two governed tags used by the row-filter policies:
-- MAGIC    - `rls_tag` — table-level tag identifying which row-filter shape applies
-- MAGIC    - `rls_attr` — column-level tag mapping a column to a logical "filter attribute"
-- MAGIC
-- MAGIC **Run order:** `00_setup_schema → 01_create_tables_and_data → 02_apply_tags → 03_create_udfs_and_policies → 04_run_tests`
-- MAGIC
-- MAGIC **Customize:** edit `_config` (one file) to point at your catalog/schema. All five notebooks `%run` it.

-- COMMAND ----------

-- MAGIC %run ./_config

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Catalog and Schema

-- COMMAND ----------

CREATE CATALOG IF NOT EXISTS ${c.catalog};
CREATE SCHEMA  IF NOT EXISTS ${c.catalog}.${c.schema}
  COMMENT 'ABAC + RLS demo schema. Single ABAC policy per table shape, governed tags drive policy attachment, control table drives per-group filter values.';

USE CATALOG ${c.catalog};
USE SCHEMA  ${c.schema};

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Governed tags
-- MAGIC
-- MAGIC **`rls_tag`** (table-level)
-- MAGIC - Applied to a table to declare which row-filter "shape" it belongs to.
-- MAGIC - Allowed values are added below as new shapes are introduced.
-- MAGIC
-- MAGIC **`rls_attr`** (column-level)
-- MAGIC - Applied to columns to tell the row-filter UDF what logical attribute the column represents.
-- MAGIC - Allowed values are the attribute names the row-filter UDF understands (e.g. `src_sys_cd`, `plant_key`, `region`, `order_key`).
-- MAGIC
-- MAGIC > **Governed tags are account-level resources.** Requires Unity Catalog ABAC enrollment + account-level `CREATE` privilege. If the `CREATE GOVERNED TAG` statements fail with permission errors, ask an account admin to run them once — they only need to exist account-wide, not per schema. If a tag already exists (e.g. because a different demo created it), the `ALREADY_EXISTS` error is safe to ignore.

-- COMMAND ----------

-- Governed tags live at the account level (no catalog/schema qualifier).
-- Run once per account; safe to ignore ALREADY_EXISTS on re-run.
CREATE GOVERNED TAG rls_tag
  DESCRIPTION 'Table-level: which row-filter shape this table follows'
  VALUES (
    'product_plant_filter',  -- shape: src_sys_cd + plant_key + region
    'sales_order_filter'     -- shape: src_sys_cd + order_key
  );

-- COMMAND ----------

CREATE GOVERNED TAG rls_attr
  DESCRIPTION 'Column-level: logical attribute name the row-filter UDF understands'
  VALUES (
    'src_sys_cd',
    'plant_key',
    'region',
    'order_key'
  );

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Verify

-- COMMAND ----------

SHOW SCHEMAS IN ${c.catalog} LIKE '${c.schema}';
