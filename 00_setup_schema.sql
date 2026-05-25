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
-- MAGIC > Governed tags require Unity Catalog ABAC preview enrollment. If your workspace doesn't have governed tags yet, the `CREATE TAG` and `ALTER TAG` statements will fail — the underlying ABAC policies still work with plain (non-governed) tags. You'll just lose the value-validation safety net.

-- COMMAND ----------

CREATE TAG IF NOT EXISTS ${c.catalog}.${c.schema}.rls_tag
  COMMENT 'Table-level tag identifying which row-filter shape applies to this table.';

ALTER TAG ${c.catalog}.${c.schema}.rls_tag
  SET VALUES (
    'product_plant_filter',  -- shape: src_sys_cd + plant_key + region
    'sales_order_filter'       -- shape: src_sys_cd + order_key
  );

-- COMMAND ----------

CREATE TAG IF NOT EXISTS ${c.catalog}.${c.schema}.rls_attr
  COMMENT 'Column-level tag mapping a column to a logical RLS attribute name the row-filter UDF understands.';

ALTER TAG ${c.catalog}.${c.schema}.rls_attr
  SET VALUES (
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

-- COMMAND ----------

-- Expected: 2 tags created, with the allowed values above
SELECT tag_name FROM ${c.catalog}.information_schema.schema_tags
WHERE schema_name = '${c.schema}'
ORDER BY tag_name;
