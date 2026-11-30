# Week 14: Catch it at the door: pipeline expectations, contracts and lineage

**Phase 7 (data quality)** · about 6 hours

## Goal

Put a **Lakeflow pipeline** between engineering's raw logs and HR's gold table, with **expectations** that count, fix or refuse bad rows, a **quarantine** for what it refuses, and a check on daily volume. Then write the **data contract** that would have stopped three of last week's problems, and use **lineage** to find everyone downstream. By the end, three of the five problems are fixed for good, and you'll know exactly why the biggest one still gets through.

## Before you start

- Week 13 done: `dim_reporting_line`, the first `fact_hr_assistant_events` and `hr_assistant_metrics`.
- Your five problems from Week 13, with dates.
- A branch `week-14`.

## Learn (about 1.5 hours)

1. Databricks docs: **Manage data quality with pipeline expectations**. Learn the three actions:

   | `ON VIOLATION` | What happens to the row | What happens to the pipeline | Use it for |
   |---|---|---|---|
   | *(nothing: warn)* | Kept | Carries on; failures are counted | Watching. Bronze, or anything you want to know about but not stop |
   | `DROP ROW` | Removed from the target | Carries on; drops are counted | Rows you can't use downstream (no employee to join to) |
   | `FAIL UPDATE` | Nothing is written | The update stops | Things that should never happen and would corrupt everything after (no `event_id`) |

2. Read **Expectation recommendations and advanced patterns**, especially quarantining invalid rows and validating row counts across tables.
3. Skim **Monitor pipelines with the event log** (the `event_log()` table-valued function), and **Unity Catalog lineage** (the lineage graph and the `system.access.table_lineage` system table).
4. Skim the **Open Data Contract Standard** (ODCS) from Bitol: what a data contract holds (schema, quality rules, service levels, owners) and why it's an agreement between producer and consumer, not a document HR writes alone.

**Check yourself:** An expectation runs on each row as it flows through. Can it ever notice that a row *didn't* arrive? (Not on its own. Only an expectation on an aggregate, like a daily count compared with another table, can.)

## Steps

### 1. Create the schema for silver

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);
CREATE SCHEMA IF NOT EXISTS tema_hr_agent
  COMMENT 'SYNTHETIC DATA. Tema Assist logs cleaned for HR use: bronze, silver and quarantine. Built by the HR assistant pipeline (Week 14).';
```

### 2. Start the pipeline file: bronze

Create `hr_people_analytics/data_quality/pipeline/hr_assistant_pipeline.sql`. This is a **pipeline source file**, not something you run in the SQL editor. Bronze is a streaming copy of exactly what engineering delivered, with warn-only expectations, so it records the problems without hiding them:

```sql
CREATE OR REFRESH STREAMING TABLE hr_subagent_events_bronze (
  CONSTRAINT event_id_present    EXPECT (event_id IS NOT NULL) ON VIOLATION FAIL UPDATE,
  CONSTRAINT employee_id_present EXPECT (employee_id IS NOT NULL),
  CONSTRAINT known_outcome       EXPECT (outcome IN ('resolved', 'escalated', 'abandoned', 'error')),
  CONSTRAINT known_channel       EXPECT (channel IN ('slack', 'web', 'mobile')),
  CONSTRAINT arrived_after_event EXPECT (_ingested_at >= event_ts),
  CONSTRAINT arrived_within_1h   EXPECT (_ingested_at <= event_ts + INTERVAL 1 HOUR)
)
COMMENT 'SYNTHETIC DATA. Tema Assist HR subagent telemetry exactly as delivered by AI Platform, with warn-only quality expectations.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS SELECT * FROM STREAM(tema_agent_raw.hr_subagent_events);

CREATE OR REFRESH STREAMING TABLE orchestrator_requests_bronze (
  CONSTRAINT request_id_present EXPECT (request_id IS NOT NULL) ON VIOLATION FAIL UPDATE
)
COMMENT 'SYNTHETIC DATA. Tema Assist orchestrator log as delivered. Used as the independent count of HR requests.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS SELECT * FROM STREAM(tema_agent_raw.orchestrator_requests);
```

Inside a pipeline, two-part names (`tema_agent_raw.hr_subagent_events`) resolve against the pipeline's **default catalog**, which you set in step 4.

### 3. Your turn: silver

Add a materialized view `hr_assistant_events` to the same file: one clean row per HR subagent event. It must undo the three row-level problems from Week 13, and drop (and count) any row that still has no requester:

- the same `event_id` more than once (keep the first arrival),
- the requester in `requester_employee_id` instead of `employee_id`,
- `handed_off` meaning `escalated`.

Keep the value as delivered in an extra column, so nobody has to trust your mapping blindly. Add `event_date`. Then add a second materialized view `orchestrator_hr_requests`: the orchestrator's requests routed to HR, one row per `request_id`.

<details>
<summary>Hint</summary>

`QUALIFY ROW_NUMBER() OVER (PARTITION BY event_id ORDER BY _ingested_at) = 1` keeps the first arrival. Put the `DROP ROW` expectation on the *cleaned* `employee_id`, so the 2,205 renamed rows survive. Read from `hr_subagent_events_bronze`, not the raw table.
</details>

<details>
<summary>Answer</summary>

```sql
CREATE OR REFRESH MATERIALIZED VIEW hr_assistant_events (
  CONSTRAINT has_requester   EXPECT (employee_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT known_outcome   EXPECT (outcome IN ('resolved', 'escalated', 'abandoned', 'error')),
  CONSTRAINT valid_latency   EXPECT (latency_ms BETWEEN 0 AND 120000),
  CONSTRAINT valid_csat      EXPECT (csat IS NULL OR csat IN (-1, 1))
)
COMMENT 'SYNTHETIC DATA. Cleaned Tema Assist HR subagent events: deduplicated on event_id, requester and outcome names made consistent across releases. One row per HR request the subagent handled. Does NOT fill gaps: check tema_hr_quality for known missing data.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT event_id, request_id,
       COALESCE(employee_id, requester_employee_id) AS employee_id,
       employee_id IS NULL AND requester_employee_id IS NOT NULL AS used_renamed_requester_field,
       event_ts, CAST(event_ts AS DATE) AS event_date, channel, intent, tool_calls, latency_ms,
       CASE outcome WHEN 'handed_off' THEN 'escalated' ELSE outcome END AS outcome,
       outcome AS outcome_as_logged,
       case_id, csat, subagent_version, _ingested_at
FROM hr_subagent_events_bronze
QUALIFY ROW_NUMBER() OVER (PARTITION BY event_id ORDER BY _ingested_at) = 1;

CREATE OR REFRESH MATERIALIZED VIEW orchestrator_hr_requests
COMMENT 'SYNTHETIC DATA. Every Tema Assist request the orchestrator routed to the HR subagent, deduplicated. The reference count for HR telemetry completeness.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT request_id, session_id, employee_id, event_ts, CAST(event_ts AS DATE) AS event_date, channel, _ingested_at
FROM orchestrator_requests_bronze
WHERE routed_subagent = 'hr'
QUALIFY ROW_NUMBER() OVER (PARTITION BY request_id ORDER BY _ingested_at) = 1;
```
</details>

Finish the file with a **quarantine** view (rows silver would refuse, with the reason) and the **daily completeness** view from the finished file: `hr_people_analytics/data_quality/pipeline/hr_assistant_pipeline.sql` in the reference repo, or [`solutions/week-14-pipeline.sql`](../solutions/week-14-pipeline.sql). The completeness view is an expectation on an aggregate:

```sql
CREATE OR REFRESH MATERIALIZED VIEW hr_telemetry_daily_completeness (
  CONSTRAINT telemetry_complete EXPECT (logged_events >= 0.95 * routed_requests)
) AS
SELECT o.event_date, o.routed_requests, coalesce(h.logged_events, 0) AS logged_events,
       round(coalesce(h.logged_events, 0) / o.routed_requests, 3) AS ratio
FROM (SELECT event_date, count(*) AS routed_requests FROM orchestrator_hr_requests GROUP BY ALL) o
LEFT JOIN (SELECT event_date, count(*) AS logged_events FROM hr_assistant_events GROUP BY ALL) h
  ON h.event_date = o.event_date;
```

### 4. Create and run the pipeline

**Jobs & Pipelines > Create > ETL pipeline.** Name it `tema_hr_assistant`. Set the **default catalog** to your catalog and the **default schema** to `tema_hr_agent`. Add your `.sql` file from the Git folder as the source (or open it in the pipeline editor). Serverless, triggered mode. Run it.

> [!WARNING]
> **Untested in Databricks.** The parts most likely to need a fix:
> - **Free Edition** may limit pipelines. If you can't create one, run [`pipeline/silver_without_pipeline.sql`](../solutions/week-14-silver-without-pipeline.sql) in the SQL editor instead: same rules as plain tables, with the expectation counts done by hand. Everything after this step works with either.
> - **After you regenerate the logs with `mode = overwrite`**, the bronze streams can't follow a replaced table. Run the pipeline with **Full refresh**.
> - The pipeline editor and settings move around between releases. You want: source file, default catalog, default schema, serverless.

### 5. Read what the expectations saw

Open the pipeline graph and click each dataset; the **Data quality** tab shows passed and failed records per expectation. Then query the event log:

```sql
SELECT e.dataset, e.name AS expectation, sum(e.passed_records) AS passed, sum(e.failed_records) AS failed
FROM (
  SELECT explode(from_json(details:flow_progress:data_quality:expectations,
           'array<struct<name: string, dataset: string, passed_records: bigint, failed_records: bigint>>')) AS e
  FROM event_log(TABLE(tema_hr_agent.hr_assistant_events))
  WHERE event_type = 'flow_progress'
)
GROUP BY ALL ORDER BY dataset, expectation;
```

| Dataset | Expectation | Failed (5,000 people) |
|---|---|---|
| bronze | `employee_id_present` | 2,205 (the rename) |
| bronze | `known_outcome` | 1,191 (`handed_off`) |
| bronze | `arrived_within_1h` | 1,488 (the stalled log pipeline) |
| silver | `has_requester` (drop) | 0 |
| silver | every other | 0 |
| `hr_telemetry_daily_completeness` | `telemetry_complete` | **8 days**: 2 to 9 October |

Bronze also has 169 more rows than silver: the duplicates.

> [!WARNING]
> **Untested in Databricks.** The event log's JSON layout and the `event_log(TABLE(...))` form are from the docs and may differ in your release; check **Query the event log** in the docs. The pipeline UI's Data quality tab shows the same numbers without SQL.

### 6. Rebuild gold on silver

Change `02_fact_hr_assistant.sql` to read the clean silver table, and make the join a **LEFT JOIN**, so a person HR can't place is counted as "Unknown" rather than silently dropped:

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

CREATE OR REPLACE TABLE tema_hr_gold.fact_hr_assistant_events
COMMENT 'Tema (fictional): one row per HR question an employee asked Tema Assist that the HR subagent handled, with the asker\'s org. Built from cleaned telemetry (tema_hr_agent.hr_assistant_events). Telemetry can have gaps: see tema_hr_quality.data_incidents. Synthetic data only.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT e.event_id, e.request_id, e.employee_id,
       e.event_ts, e.event_date, CAST(date_trunc('WEEK', e.event_date) AS DATE) AS week_start,
       e.channel, e.intent, e.outcome,
       e.outcome = 'resolved'  AS is_resolved,
       e.outcome = 'escalated' AS is_escalated,
       e.tool_calls, e.latency_ms, e.csat, e.subagent_version,
       r.department_id,
       COALESCE(r.department_name, 'Unknown') AS department_name,
       COALESCE(r.division, 'Unknown')        AS division,
       r.vp_id, COALESCE(r.vp_name, 'No VP')  AS vp_name,
       r.svp_id, COALESCE(r.svp_name, 'No SVP') AS svp_name
FROM tema_hr_agent.hr_assistant_events e
LEFT JOIN tema_hr_gold.dim_reporting_line r ON r.employee_id = e.employee_id;
```

You should get **33,820** rows. Now rerun Gabriel's query from Week 13:

| Week starting | Week 13 | Now | Why |
|---|---|---|---|
| 14 Sep | 267 | **534** | The renamed requester rows are back |
| 5 Oct | 197 | **197** | Unchanged: those events never arrived |
| 19 Oct, handed to HR | 0% | **12%** | `handed_off` is mapped |

Three problems fixed for every report that uses the gold table. The one that misled the VP is still there, and every expectation on every row passed. Only the daily completeness view flagged it, and only in a pipeline screen that nobody in HR watches. Weeks 15 and 16 fix that.

### 7. Your turn: the data contract

Engineering didn't break the logs on purpose. Nobody had agreed what the logs promise. Write that agreement.

Copy the template [`docs/data-contract-template.yml`](../docs/data-contract-template.yml) to `hr_people_analytics/data_quality/contracts/hr_subagent_events.yml` and fill it in: owners on both sides, every column with its type and whether it's required, allowed values for `channel`, `intent` and `outcome`, the quality rules (completeness against the orchestrator, unique `event_id`, hand-offs reconcile with HR cases), the service levels (how soon rows must land), and **change management**: what engineering must do before a release changes the logs.

Then check the table against it. Put the contract's columns into a small table and compare with `information_schema`:

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);
CREATE SCHEMA IF NOT EXISTS tema_hr_quality
  COMMENT 'Tema (fictional) data health: contracts, accepted values, check results, data incidents and daily data status for HR datasets. Synthetic data only.';

CREATE OR REPLACE TABLE tema_hr_quality.contract_columns (
  dataset STRING, table_name STRING, column_name STRING, data_type STRING, required BOOLEAN, note STRING);
INSERT INTO tema_hr_quality.contract_columns VALUES
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'event_id',     'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'request_id',   'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'employee_id',  'BIGINT',    true,  NULL)
  -- ... one row per column in your contract
;

WITH actual AS (
  SELECT column_name, upper(full_data_type) AS data_type FROM information_schema.columns
  WHERE table_schema = 'tema_agent_raw' AND table_name = 'hr_subagent_events'),
promised AS (
  SELECT column_name, data_type, required FROM tema_hr_quality.contract_columns
  WHERE table_name = 'tema_agent_raw.hr_subagent_events')
SELECT coalesce(p.column_name, a.column_name) AS column_name,
       CASE WHEN a.column_name IS NULL AND p.required THEN 'BREAKING: required column missing'
            WHEN a.column_name IS NULL THEN 'optional column missing'
            WHEN p.column_name IS NULL THEN 'new column not in the contract'
            WHEN a.data_type <> p.data_type THEN concat('BREAKING: type changed from ', p.data_type, ' to ', a.data_type) END AS problem
FROM promised p FULL OUTER JOIN actual a ON a.column_name = p.column_name
WHERE a.column_name IS NULL OR p.column_name IS NULL OR a.data_type <> p.data_type;
```

If you wrote the contract as it stood at launch, the check reports `requester_employee_id` as **a new column not in the contract**: the September rename, caught the moment it shipped. Decide what the contract should now say about it, and bump the contract's version.

Also create `tema_hr_quality.accepted_values` (the allowed values, and what renamed values map to); Week 15's checks read it. It's in [`solutions/week-14-contract-and-lineage.sql`](../solutions/week-14-contract-and-lineage.sql).

<details>
<summary>Answer: the finished contract</summary>

[`solutions/week-14-hr_subagent_events.yml`](../solutions/week-14-hr_subagent_events.yml). The important part is `changeManagement`: logging releases announced two working days ahead, renames treated as breaking changes with a 30-day overlap, the contract check run in staging as a deploy gate, and no Friday logging releases. Each line maps to one of the five problems; the Friday rule is the October gap.
</details>

> [!WARNING]
> **Untested in Databricks.** `information_schema.columns.full_data_type` is lowercase in some releases (hence `upper()`), and `INT` may show as `int`. If every column shows a type change, compare `data_type` instead.

### 8. Your turn: who is downstream?

When the source breaks, who needs to know? Open `tema_agent_raw.hr_subagent_events` in Catalog Explorer and look at the **Lineage** tab: you should see bronze, silver, the gold fact and the metric view. Then answer it with a query, so a job can answer it too:

```sql
SELECT DISTINCT source_table_full_name, target_table_full_name, entity_type
FROM system.access.table_lineage
WHERE source_table_full_name LIKE '%tema_agent_raw.hr_subagent_events'
  AND event_date >= current_date() - INTERVAL 30 DAYS;
```

Extend it to follow the chain all the way down (every table built from a table built from the raw one), and list **who reads** the gold table and metric view (`created_by`, `entity_type`).

<details>
<summary>Answer</summary>

A recursive query over `system.access.table_lineage`, and a "who reads it" query, in [`solutions/week-14-contract-and-lineage.sql`](../solutions/week-14-contract-and-lineage.sql). In Week 15 the health checks write that list onto every incident, so the alert says who is affected without anyone looking.
</details>

> [!WARNING]
> **Untested in Databricks.** `system.access` tables need a metastore admin to grant `SELECT`. In Free Edition you may only have the lineage graph in Catalog Explorer; write the query anyway, you'll need it at work. Lineage is recorded as queries run, so run the pipeline and query the gold table and metric view once before you look.

### 9. Commit

Commit the pipeline file, the updated gold file, the contract and the contract check, and open a pull request.

## Checkpoint

- [ ] The pipeline (or the fallback) builds `hr_assistant_events` with **33,820** rows, `orchestrator_hr_requests` with **36,003**, and an empty quarantine.
- [ ] Bronze expectation failures: 2,205 `employee_id_present`, 1,191 `known_outcome`, 1,488 `arrived_within_1h`.
- [ ] `hr_telemetry_daily_completeness` fails on 8 days, 2 to 9 October.
- [ ] `fact_hr_assistant_events` has **33,820** rows; Gabriel Sharma's week of 14 September shows 534, the week of 5 October still 197.
- [ ] A contract file with owners, schema, quality rules, service levels and change management, and a check that flags `requester_employee_id`.
- [ ] You can list every table downstream of the raw telemetry.

## Why this matters at work

Expectations make a pipeline honest: rows are counted, fixed or refused, and nothing disappears without a number next to it. A contract turns "engineering changed the logs" from a surprise into a release step with a reviewer. Lineage tells you who to warn. But notice what this week didn't do: every row-level rule passed while half a week of data was missing, and the one check that noticed sits in a pipeline screen. That's the gap most data quality programs stop at, and it's the one that reaches a VP.
