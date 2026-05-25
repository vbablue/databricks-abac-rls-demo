# Databricks notebook source
# MAGIC %md
# MAGIC # Configuration — single source of truth
# MAGIC
# MAGIC **Edit the two values below.** All five demo notebooks `%run` this file and pick up the values automatically.
# MAGIC
# MAGIC To re-point the demo at a different catalog/schema:
# MAGIC 1. Change `CATALOG` and `SCHEMA` below
# MAGIC 2. Re-run any of the numbered notebooks — no other edits needed

# COMMAND ----------

CATALOG = "main"   # <-- change to your catalog
SCHEMA  = "abac_demo"        # <-- change to your schema

# COMMAND ----------

spark.conf.set("c.catalog", CATALOG)
spark.conf.set("c.schema",  SCHEMA)
print(f"Configured: {CATALOG}.{SCHEMA}")
