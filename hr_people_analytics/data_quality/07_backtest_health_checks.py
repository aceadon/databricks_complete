# Databricks notebook source
# MAGIC %md
# MAGIC # Replay the health checks over Sep and Oct 2026
# MAGIC
# MAGIC Tema Assist's logs already hold every problem from the autumn. This notebook asks: **if the health checks had
# MAGIC been running then, when would we have known, and what would users have been told?**
# MAGIC
# MAGIC It runs `06_health_checks.sql` once per simulated day at `run_hour` UTC, from `start` to `end`, with `check_as_of`
# MAGIC set to that moment. Each run only sees rows that had **arrived** by then (`_ingested_at`), so late data is late here too.
# MAGIC At the end you get the incident log, the time to detect each problem, and the warnings users would have seen.
# MAGIC
# MAGIC Run it after `05_quality_schema.sql` (it clears `check_results`, `data_incidents` and `daily_data_status` first).
# MAGIC Each simulated run takes a few seconds on serverless: about 5 minutes for the default seven weeks.
# MAGIC Finished state of labs/week-15, step 6.

# COMMAND ----------

dbutils.widgets.text("catalog", "workspace")
dbutils.widgets.text("start", "2026-09-14")
dbutils.widgets.text("end", "2026-10-31")
dbutils.widgets.text("run_hour", "7")
CATALOG = dbutils.widgets.get("catalog").strip()

import re
import pandas as pd


def split_sql(text):
    """Split a .sql file into statements on top-level semicolons (skips comments, keeps quoted text intact)."""
    out, buf, i, n = [], [], 0, len(text)
    while i < n:
        c, nxt = text[i], text[i + 1] if i + 1 < n else ""
        if c == "-" and nxt == "-":
            j = text.find("\n", i); i = n if j == -1 else j; continue
        if c in ("'", '"', "`"):
            j = i + 1
            while j < n and not (text[j] == c and (j + 1 >= n or text[j + 1] != c)):
                j += 2 if text[j] == c or (text[j] == "\\" and c != "`") else 1
            buf.append(text[i:j + 1]); i = j + 1; continue
        if c == ";":
            s = "".join(buf).strip()
            if s:
                out.append(s)
            buf, i = [], i + 1; continue
        buf.append(c); i += 1
    s = "".join(buf).strip()
    return out + ([s] if s else [])


statements = split_sql(open("06_health_checks.sql").read())
statements = [s.replace("DEFAULT 'workspace'", f"DEFAULT '{CATALOG}'", 1) if "tema_catalog STRING" in s else s for s in statements]
setup = [s for s in statements if s.upper().startswith(("DECLARE", "USE"))]
body = [s for s in statements if not s.upper().startswith(("DECLARE", "USE", "SET VAR CHECK_AS_OF", "SELECT"))]
print(f"{len(setup)} setup and {len(body)} check statements")

# COMMAND ----------

for s in setup:
    spark.sql(s)
for t in ("check_results", "data_incidents", "daily_data_status"):
    spark.sql(f"TRUNCATE TABLE tema_hr_quality.{t}")

runs = pd.date_range(dbutils.widgets.get("start"), dbutils.widgets.get("end"), freq="D") + pd.Timedelta(hours=int(dbutils.widgets.get("run_hour")))
for t in runs:
    spark.sql(f"SET VAR check_as_of = TIMESTAMP'{t:%Y-%m-%d %H:%M:%S}'")
    for s in body:
        spark.sql(s)
    open_now = spark.sql("""SELECT count(*) AS n FROM tema_hr_quality.data_incidents
                            WHERE user_facing AND status IN ('open', 'known_gap')""").first().n
    print(f"{t:%a %d %b %H:%M}  user-facing issues open or known: {open_now}")

# COMMAND ----------

# MAGIC %md
# MAGIC ## The incident log, and how fast each problem was caught

# COMMAND ----------

display(spark.sql("""
SELECT incident_id, status, user_facing, severity, affected_start, affected_end,
       round(missing_share, 3) AS missing_share, detected_as_of, resolved_as_of, likely_cause
FROM tema_hr_quality.data_incidents ORDER BY affected_start, incident_id"""))

# COMMAND ----------

# Time to detect: from the release (or the first bad day) to the first run that opened the incident.
display(spark.sql("""
SELECT i.incident_id,
       coalesce(min(r.released_at), CAST(i.affected_start AS TIMESTAMP)) AS problem_started,
       i.detected_as_of,
       round((unix_timestamp(i.detected_as_of) - unix_timestamp(coalesce(min(r.released_at), CAST(i.affected_start AS TIMESTAMP)))) / 3600, 1) AS hours_to_detect
FROM tema_hr_quality.data_incidents i
LEFT JOIN tema_agent_raw.platform_releases r
  ON i.likely_cause LIKE concat(r.component, ' ', r.version, ',%')
GROUP BY i.incident_id, i.affected_start, i.detected_as_of ORDER BY problem_started"""))

# COMMAND ----------

# MAGIC %md
# MAGIC ## What users would have been told
# MAGIC Every message the checks wrote, in order. Compare with the VP's question in Week 13: on Monday 12 October they would
# MAGIC have seen the warning before the numbers.

# COMMAND ----------

display(spark.sql("""
SELECT incident_id, status, user_message, analyst_detail FROM tema_hr_quality.data_incidents
WHERE user_facing ORDER BY affected_start"""))
display(spark.sql("""SELECT status_date, status, note FROM tema_hr_quality.daily_data_status
                     WHERE status_date BETWEEN '2026-10-05' AND '2026-10-11' ORDER BY status_date"""))
