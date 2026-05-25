-- Databricks notebook source
-- MAGIC %md
-- MAGIC # ABAC + RLS Demo — Step 2: Tag Assignments
-- MAGIC
-- MAGIC Applies the two governed tags to the demo tables and their columns.
-- MAGIC
-- MAGIC **The tagging story is the punchline of the demo:**
-- MAGIC Once policies (step 3) exist, this is the *only* per-table cost when onboarding a new table. One ALTER per table, one per column. No new UDF, no new policy.

-- COMMAND ----------

-- MAGIC %run ./_config

-- COMMAND ----------

USE CATALOG ${c.catalog};
USE SCHEMA  ${c.schema};

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Table 1: `product_plant`
-- MAGIC
-- MAGIC - Tag the *table* with `rls_tag = product_plant_filter` → tells the ABAC policy this table follows the product_plant shape.
-- MAGIC - Tag each *column* with `rls_attr = <attribute name>` → tells the row-filter UDF which column is which logical attribute.

-- COMMAND ----------

ALTER TABLE product_plant SET TAGS ('rls_tag' = 'product_plant_filter');

ALTER TABLE product_plant ALTER COLUMN src_sys_cd SET TAGS ('rls_attr' = 'src_sys_cd');
ALTER TABLE product_plant ALTER COLUMN plant_key  SET TAGS ('rls_attr' = 'plant_key');
ALTER TABLE product_plant ALTER COLUMN region     SET TAGS ('rls_attr' = 'region');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Table 2: `sales_order`

-- COMMAND ----------

ALTER TABLE sales_order SET TAGS ('rls_tag' = 'sales_order_filter');

ALTER TABLE sales_order ALTER COLUMN src_sys_cd SET TAGS ('rls_attr' = 'src_sys_cd');
ALTER TABLE sales_order ALTER COLUMN order_key  SET TAGS ('rls_attr' = 'order_key');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Verify

-- COMMAND ----------

-- Table-level tags
SELECT table_name, tag_name, tag_value
FROM ${c.catalog}.information_schema.table_tags
WHERE schema_name = '${c.schema}'
  AND tag_name = 'rls_tag'
ORDER BY table_name;

-- COMMAND ----------

-- Column-level tags
SELECT table_name, column_name, tag_value
FROM ${c.catalog}.information_schema.column_tags
WHERE schema_name = '${c.schema}'
  AND tag_name = 'rls_attr'
ORDER BY table_name, column_name;
