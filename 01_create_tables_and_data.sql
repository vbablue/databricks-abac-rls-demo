-- Databricks notebook source
-- MAGIC %md
-- MAGIC # ABAC + RLS Demo — Step 1: Tables and Seed Data
-- MAGIC
-- MAGIC Creates the four tables the demo needs and loads the seed data.
-- MAGIC
-- MAGIC | Table | Purpose |
-- MAGIC |---|---|
-- MAGIC | `user_group_control_table` | The "policy engine" — one row per (group, rule). Driven entirely by data, no DDL needed to add a group. |
-- MAGIC | `user_group_membership` | Many-to-many: user ↔ group. Demo uses this; in production swap to `is_account_group_member()` in the UDF. |
-- MAGIC | `product_plant` | First demo shape: `(src_sys_cd, plant_key, prod_code, region)`. |
-- MAGIC | `sales_order` | Second demo shape: `(src_sys_cd, order_key, order_amt, customer)`. |

-- COMMAND ----------

-- MAGIC %run ./_config

-- COMMAND ----------

USE CATALOG ${c.catalog};
USE SCHEMA  ${c.schema};

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Control table

-- COMMAND ----------

CREATE OR REPLACE TABLE user_group_control_table (
  user_group           STRING,
  business_group_name  STRING,
  lkp_cd1              STRING,  -- attribute name for the 1st predicate
  lkp_value1           STRING,  -- comma-separated allowed values (or 'ALL')
  lkp_cd2              STRING,  -- attribute name for the 2nd predicate (optional)
  lkp_value2           STRING,  -- comma-separated allowed values (or 'ALL')
  restrict_flg         STRING,  -- 'yes' to enable a deny-list carve-out
  restrict_value       STRING,  -- comma-separated values to deny when restrict_flg='yes'
  rec_crt_ts           TIMESTAMP,
  rec_crt_by           STRING
) USING DELTA
COMMENT 'Per-group RLS rules. lkp_cd* names the attribute; lkp_value* is the inclusion list. restrict_flg=yes adds a deny carve-out.';

-- COMMAND ----------

-- Seed the control rules used by the demos.
INSERT INTO user_group_control_table VALUES
  ('group_sys_a_only',         'sys_a',        'src_sys_cd','sys_a',          NULL,        NULL,            NULL,  NULL,             current_timestamp(), current_user()),
  ('group_apac_regions',       'sys_b',        'region',    'china,india',  NULL,        NULL,            NULL,  NULL,             current_timestamp(), current_user()),
  ('group_plant_333',        'sys_c',        'plant_key', '333',          NULL,        NULL,            NULL,  NULL,             current_timestamp(), current_user()),
  ('group_us_admin',      'Admin',      'src_sys_cd','ALL',          'region',    'USA',           NULL,  NULL,             current_timestamp(), current_user()),
  ('group_sys_a_and_c',  'SystemA_and_C',        'src_sys_cd','sys_a,sys_c',      NULL,        NULL,            NULL,  NULL,             current_timestamp(), current_user()),
  ('group_sys_b',      'sys_b',        'src_sys_cd','sys_b',          NULL,        NULL,            NULL,  NULL,             current_timestamp(), current_user()),
  ('group_see_all',  'ALL',        'src_sys_cd','ALL',          NULL,        NULL,            NULL,  NULL,             current_timestamp(), current_user()),
  ('group_non_special','NonSpecial','src_sys_cd','ALL',         NULL,        NULL,            'yes','sys_special',          current_timestamp(), current_user()),
  -- sales_order shape rules
  ('group_orders_explicit',      'OrderKey',   'order_key', 'O100,O200,O300', NULL,      NULL,            NULL,  NULL,             current_timestamp(), current_user()),
  ('group_sys_a_orders',    'SystemA-Orders', 'src_sys_cd','sys_a',          'order_key', 'O100,O101',     NULL,  NULL,             current_timestamp(), current_user()),
  ('group_orders_no_o300',       'NoO300',     'order_key', 'ALL',          NULL,        NULL,            'yes','O300,O301,O302',  current_timestamp(), current_user());

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## User-group membership
-- MAGIC
-- MAGIC In production, replace this table with `is_account_group_member(<group_name>)` calls inside the row-filter UDF. For demo we use a data-driven table so identity changes don't require account-admin involvement.

-- COMMAND ----------

CREATE OR REPLACE TABLE user_group_membership (
  user_email STRING,
  user_group STRING
) USING DELTA
COMMENT 'User-to-group mapping. Demo only. In production, use is_account_group_member() in the UDF instead.';

-- Default the current demo user to a "see-all" group so they can validate the negative cases by switching groups
INSERT INTO user_group_membership VALUES (current_user(), 'group_see_all');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Demo data table 1: `product_plant`

-- COMMAND ----------

CREATE OR REPLACE TABLE product_plant (
  src_sys_cd STRING,
  plant_key  INT,
  prod_code  STRING,
  region     STRING
) USING DELTA
COMMENT 'Demo product-plant master. 10 rows across 3 source systems / 4 regions / 6 plant keys.';

INSERT INTO product_plant VALUES
  ('sys_a', 111, 'abc', 'USA'),
  ('sys_a', 444, 'ghi', 'USA'),
  ('sys_a', 888, 'stu', 'germany'),
  ('sys_b', 222, 'xyz', 'china'),
  ('sys_b', 555, 'jkl', 'india'),
  ('sys_b', 777, 'pqr', 'china'),
  ('sys_b', 999, 'yza', 'china'),
  ('sys_c', 333, 'def', 'mexico'),
  ('sys_c', 333, 'vwx', 'mexico'),
  ('sys_c', 666, 'mno', 'brazil');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Demo data table 2: `sales_order`

-- COMMAND ----------

CREATE OR REPLACE TABLE sales_order (
  src_sys_cd STRING,
  order_key  STRING,
  order_amt  DOUBLE,
  customer   STRING
) USING DELTA
COMMENT 'Demo sales orders. 10 rows: 3 sys_a (O100-O102), 4 sys_b (O200-O203), 3 sys_c (O300-O302).';

INSERT INTO sales_order VALUES
  ('sys_a','O100', 1500.0, 'Acme'),
  ('sys_a','O101',  750.5, 'Beta'),
  ('sys_a','O102', 3200.0, 'Gamma'),
  ('sys_b','O200',  900.0, 'Delta'),
  ('sys_b','O201', 1800.0, 'Epsilon'),
  ('sys_b','O202', 2400.0, 'Zeta'),
  ('sys_b','O203',  600.0, 'Eta'),
  ('sys_c','O300', 2100.0, 'Theta'),
  ('sys_c','O301',  500.0, 'Iota'),
  ('sys_c','O302', 1100.0, 'Kappa');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Verify

-- COMMAND ----------

SELECT 'control'   AS tbl, COUNT(*) AS rows FROM user_group_control_table UNION ALL
SELECT 'membership',         COUNT(*)        FROM user_group_membership   UNION ALL
SELECT 'product_plant',    COUNT(*)        FROM product_plant         UNION ALL
SELECT 'sales_order',        COUNT(*)        FROM sales_order
ORDER BY tbl;
-- Expect: control=11, membership=1, product_plant=10, sales_order=10
