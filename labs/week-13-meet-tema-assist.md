# Week 13: Meet Tema Assist, and the data you can't see

**Phase 7 (data quality)** · about 6 hours · the first of four weeks on data you can trust

## Goal

Load the logs of **Tema Assist**, Tema's new company-wide AI agent, join them to the HR warehouse, and answer a VP's question the obvious way. Then find out why that answer was wrong. By the end you'll have found five upstream problems yourself, and you'll know which of them no ordinary check would have caught.

## The story

In July 2026 Tema rolled out **Tema Assist**, an AI agent every employee can ask things in Slack, on the web or in the mobile app. An **orchestrator** reads each request and routes it to a subagent: HR, IT, Finance, Workplace or Knowledge. The **HR subagent** answers questions about time off, payslips, benefits, leave and policy, and when it can't, it hands the person to HR Operations by opening an HR case.

The AI Platform team (engineering) owns the logs. HR Tech joins them to employee and hierarchy data so leaders can see who uses the HR assistant and whether it works. Nobody in HR is told when engineering changes how the logs are written.

| Date (2026) | What happened |
|---|---|
| 6 Jul | Pilot for Corporate and Product & Design |
| 3 Aug | Company-wide launch. Adoption climbs through September |
| 19 Oct | Open enrollment emails go out; benefits questions climb |
| 2 Nov | Open enrollment opens. Leaders want to know: can the HR assistant carry the load? |

## Before you start

- Weeks 1 to 3 done (gold dimensions and your first metric view). The rest of Phases 2 to 6 helps but isn't needed.
- Tema generated at **5,000 people** for the checkpoint numbers.
- A branch `week-13`.

## Learn (about 1.5 hours)

### Six ways data goes wrong

| Dimension | The question | Tema Assist example |
|---|---|---|
| **Completeness** | Is everything there? | The HR subagent logged half the requests it handled one week |
| **Timeliness** (freshness) | Is it there *yet*? | Three days of logs arrived in one burst, three days late |
| **Validity** | Does each value follow the rules? | An `outcome` value nobody downstream has heard of |
| **Uniqueness** | Is each thing there once? | The mobile app sent the same event twice |
| **Consistency** | Does it agree with other sources and with itself over time? | The case system shows more hand-offs than the logs |
| **Accuracy** | Does it match reality? | The hardest one: you usually measure it through the other five |

Keep one distinction in mind all month. **Row-level problems** (a bad value, a missing ID) show up in the rows you have. **Dataset-level problems** (missing rows, late rows, a volume drop) don't show up in any single row. Most data quality tools start with row-level rules. Most expensive mistakes come from dataset-level problems.

### What it costs when nobody notices

Read these before you start. Each one is a pattern you'll meet in Tema Assist's logs.

- **Unity Software, 2022.** Unity told investors that ingesting bad data from a large customer, together with a fault in its platform, had degraded its ad targeting tool, Audience Pinpointer. It estimated the hit at about **$110 million** of 2022 revenue ([Q1 2022 prepared remarks](https://s205.q4cdn.com/200788659/files/doc_events/2022/05/Q1-2022-Prepared-Remarks.pdf)). An ads company, like Tema, losing months of revenue to data it didn't check on the way in.
- **Public Health England, October 2020.** 15,841 positive COVID-19 results were left out of daily case counts and contact tracing for about a week. Reporting at the time put it down to a load step that used the old Excel `.xls` format, which silently stopped at 65,536 rows ([The Register](https://www.theregister.com/2020/10/05/excel_england_coronavirus_contact_error/)). It was found when reported cases "seemingly doubled overnight". The data wasn't wrong, it was *missing*, and nothing complained.
- **An ad network schema change, told in VentureBeat, September 2026.** A data engineer describes an upstream partner renaming a field without notice: the join key stopped matching, audience counts were wrong for eleven days, and every job ran green. A client's poor campaign was the alarm ([VentureBeat](https://venturebeat.com/ai/most-pipeline-monitoring-checks-if-the-job-ran-this-one-didnt-check-if-the-numbers-were-right)). It's one practitioner's account, but the lesson travels: check the *numbers*, not just whether the job ran.
- **PostHog, February 2026.** A replication bug deleted cold log data for about eight and a half hours before anyone knew, because monitoring covered incoming data and query speed, not data that silently disappeared ([post-mortem](https://posthog.com/handbook/company/post-mortems/2026-02-20-posthog-us-logs-data-loss.md)). PostHog's write-up is a good model for the incident notes you'll write in Week 16.

### Docs to skim now (you'll use them in Weeks 14 to 16)

- **Lakeflow Spark Declarative Pipelines: expectations** (`CONSTRAINT … EXPECT … ON VIOLATION`).
- **Data quality monitoring**: anomaly detection (freshness and completeness for every table in a schema) and data profiling.
- **SQL alerts** and **notification destinations** (email, Slack, Teams, webhooks).
- **Databricks Genie app for Slack**.

**Check yourself:** Which of the six dimensions can a rule on a single row test? (Validity, and some uniqueness and consistency.) Which need you to compare the dataset with something else? (Completeness, timeliness, consistency across sources.)

## Steps

### 1. Generate the Tema Assist logs

Open [`hr_people_analytics/data_quality/00_generate_agent_logs.py`](../hr_people_analytics/data_quality/00_generate_agent_logs.py) as a notebook. Leave `load_through` empty and `mode` as `overwrite`, set `catalog` if yours isn't `workspace`, and run it. It reads your Tema people from `tema_hr_raw`, so it must come after `00_generate_hr_data.py`; rerun it whenever you regenerate HR data.

It writes four tables:

| Table | Owner (in the story) | Rows at 5,000 people |
|---|---|---|
| `tema_agent_raw.orchestrator_requests` | AI Platform | 116,135 |
| `tema_agent_raw.hr_subagent_events` | AI Platform | 33,989 |
| `tema_agent_raw.platform_releases` | AI Platform | 18 |
| `tema_hr_raw.hr_cases` | HR Operations | 6,463 |

Don't read the notebook's markdown about what goes wrong yet. Finding it is this week's work.

### 2. Meet the tables

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

-- Where do requests go?
SELECT routed_subagent, count(*) AS requests, round(count(*) / sum(count(*)) OVER (), 3) AS share
FROM tema_agent_raw.orchestrator_requests GROUP BY ALL ORDER BY requests DESC;

-- Adoption by month
SELECT date_trunc('MONTH', event_ts) AS month, count(*) AS requests, count(DISTINCT employee_id) AS people
FROM tema_agent_raw.orchestrator_requests GROUP BY ALL ORDER BY month;

-- What do people ask the HR subagent, and how often does it answer on its own?
SELECT intent, count(*) AS events, round(avg(CASE WHEN outcome = 'resolved' THEN 1 ELSE 0 END), 3) AS resolved
FROM tema_agent_raw.hr_subagent_events GROUP BY ALL ORDER BY events DESC;

SELECT * FROM tema_agent_raw.platform_releases ORDER BY released_at;
```

Note the two time columns on every log table: `event_ts` (when it happened) and `_ingested_at` (when it landed in Databricks). You'll need both.

### 3. Roll people up to their VP

A VP asks about "my org", which means everyone below them at any depth. Create `hr_people_analytics/data_quality/01_reporting_line.sql`:

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

CREATE OR REPLACE TABLE tema_hr_gold.dim_reporting_line
COMMENT 'Tema (fictional): every person ever employed, with the VP (M4) and SVP (M5) above them in their latest reporting line. Leaders appear in their own org. Synthetic data only.'
AS
WITH RECURSIVE chain (employee_id, ancestor_id, depth) AS (
  SELECT employee_id, employee_id, 0 FROM tema_hr_gold.dim_employee
  UNION ALL
  SELECT c.employee_id, a.manager_id, c.depth + 1
  FROM chain c
  JOIN tema_hr_gold.dim_employee a ON a.employee_id = c.ancestor_id
  WHERE a.manager_id IS NOT NULL
),
leaders AS (
  SELECT c.employee_id, c.ancestor_id, c.depth, j.job_level, l.employee_name
  FROM chain c
  JOIN tema_hr_gold.dim_employee l ON l.employee_id = c.ancestor_id
  JOIN tema_hr_gold.dim_job j ON j.job_id = l.job_id
  WHERE j.job_level IN ('M4', 'M5')
),
vp AS (SELECT * FROM leaders WHERE job_level = 'M4' QUALIFY ROW_NUMBER() OVER (PARTITION BY employee_id ORDER BY depth) = 1),
svp AS (SELECT * FROM leaders WHERE job_level = 'M5' QUALIFY ROW_NUMBER() OVER (PARTITION BY employee_id ORDER BY depth) = 1)
SELECT e.employee_id, e.employee_name, e.manager_id, e.department_id, d.department_name, d.division,
       vp.ancestor_id AS vp_id, vp.employee_name AS vp_name,
       svp.ancestor_id AS svp_id, svp.employee_name AS svp_name,
       e.is_current_employee
FROM tema_hr_gold.dim_employee e
JOIN tema_hr_gold.dim_department d ON d.department_id = e.department_id
LEFT JOIN vp ON vp.employee_id = e.employee_id
LEFT JOIN svp ON svp.employee_id = e.employee_id;

SELECT vp_name, count(*) AS people FROM tema_hr_gold.dim_reporting_line
GROUP BY ALL ORDER BY people DESC LIMIT 5;
```

The largest VP org belongs to **Gabriel Sharma** (Trust & Safety Operations, 811 people ever employed). They're your VP this month.

> [!WARNING]
> **Untested in Databricks.** Recursive CTEs need a recent runtime or SQL warehouse (Week 8 uses them too). If `WITH RECURSIVE` fails, reuse `tema_hr_secure.org_closure` from Week 8 instead.

### 4. Build the fact table the obvious way

Create `hr_people_analytics/data_quality/02_fact_hr_assistant.sql`. This is how most first versions look: straight from engineering's table, joined to HR.

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

CREATE OR REPLACE TABLE tema_hr_gold.fact_hr_assistant_events
COMMENT 'Tema (fictional): one row per HR question an employee asked Tema Assist that the HR subagent handled, with the asker\'s org. Synthetic data only.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT e.event_id, e.request_id, e.employee_id,
       e.event_ts, CAST(e.event_ts AS DATE) AS event_date, CAST(date_trunc('WEEK', e.event_ts) AS DATE) AS week_start,
       e.channel, e.intent, e.outcome,
       e.outcome = 'resolved'  AS is_resolved,
       e.outcome = 'escalated' AS is_escalated,
       e.tool_calls, e.latency_ms, e.csat, e.subagent_version,
       r.department_id, r.department_name, r.division,
       r.vp_id, COALESCE(r.vp_name, 'No VP') AS vp_name,
       r.svp_id, COALESCE(r.svp_name, 'No SVP') AS svp_name
FROM tema_agent_raw.hr_subagent_events e
JOIN tema_hr_gold.dim_reporting_line r ON r.employee_id = e.employee_id;
```

You should get **31,784** rows. Engineering's table has 33,989. Keep that difference in mind.

### 5. Put a metric view on top

Create `hr_people_analytics/data_quality/03_hr_assistant_metrics.sql`. It follows the Week 3 pattern (YAML in a string, catalog filled in, `EXECUTE IMMEDIATE`):

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

DECLARE OR REPLACE VARIABLE metric_view_sql STRING;
SET VAR metric_view_sql = 'CREATE OR REPLACE VIEW ' || tema_catalog || '.tema_hr_semantic.hr_assistant_metrics
WITH METRICS LANGUAGE YAML AS $$' || replace("
version: 1.1
comment: 'How Tema employees use the HR subagent of Tema Assist, by org and over time.'
source: {catalog}.tema_hr_gold.fact_hr_assistant_events
dimensions:
  - name: event_date
    expr: source.event_date
    display_name: Date
  - name: week
    expr: source.week_start
    display_name: Week starting
  - name: month
    expr: DATE_TRUNC('MONTH', source.event_date)
    display_name: Month
  - name: channel
    expr: source.channel
    display_name: Channel
  - name: intent
    expr: source.intent
    display_name: Question type
  - name: outcome
    expr: source.outcome
    display_name: Outcome
  - name: division
    expr: source.division
    display_name: Division
  - name: department
    expr: source.department_name
    display_name: Department
  - name: vp_name
    expr: source.vp_name
    display_name: VP org
    synonyms: ['my org', 'vice president', 'org']
  - name: svp_name
    expr: source.svp_name
    display_name: SVP org
measures:
  - name: requests
    display_name: HR requests
    synonyms: ['questions', 'usage', 'conversations', 'volume']
    expr: COUNT(1)
  - name: active_users
    display_name: People using it
    expr: COUNT(DISTINCT source.employee_id)
  - name: resolution_rate
    display_name: Resolved by the assistant
    expr: AVG(CASE WHEN source.is_resolved THEN 1.0 ELSE 0.0 END)
    format:
      type: percentage
  - name: handoff_rate
    display_name: Handed to HR
    synonyms: ['escalation rate']
    expr: AVG(CASE WHEN source.is_escalated THEN 1.0 ELSE 0.0 END)
    format:
      type: percentage
  - name: thumbs_up_rate
    display_name: Thumbs up
    expr: AVG(CASE source.csat WHEN 1 THEN 1.0 WHEN -1 THEN 0.0 END)
    format:
      type: percentage
  - name: median_latency_seconds
    display_name: Median answer time (s)
    expr: MEDIAN(source.latency_ms) / 1000.0
", '{catalog}', tema_catalog) || '$$';
EXECUTE IMMEDIATE metric_view_sql;
```

### 6. The VP's question

It's Monday 12 October. Gabriel Sharma, VP of Trust & Safety Operations, messages the HR Tech team:

> *"Open enrollment starts 2 November and my frontline teams will have a lot of benefits questions. Last week looked quiet for the HR assistant. How much is my org actually using it, compared with September? If people have stopped using it, I'd rather fund extra HR coordinators for November."*

Answer it the way anyone would:

```sql
SELECT week, MEASURE(requests) AS requests, MEASURE(active_users) AS people, MEASURE(handoff_rate) AS handed_to_hr
FROM tema_hr_semantic.hr_assistant_metrics
WHERE vp_name = 'Gabriel Sharma' AND week BETWEEN '2026-09-07' AND '2026-10-26'
GROUP BY ALL ORDER BY week;
```

| Week starting | Requests | People |
|---|---|---|
| 7 Sep | 524 | 217 |
| 14 Sep | 267 | 151 |
| 21 Sep | 458 | 199 |
| 28 Sep | 485 | 211 |
| **5 Oct** | **197** | **134** |

Against the four September weeks (average 434), the week of 5 October is **down 55%**. And if you look further, the share handed to HR falls from about 11% to 4% in the week of 12 October and to **0%** after that, as if the assistant suddenly answered everything itself.

Write down, in two sentences, what you would have told Gabriel. Then keep going.

### 7. Your turn: find what's wrong

Five different upstream problems are hiding in `tema_agent_raw.hr_subagent_events`. None of them stops a query from running. Find all five, with the dates they start and end and how many rows they touch.

Profile with questions, not with a single query:

- **Compare the logs with each other.** The orchestrator logs every request it routes to HR. Does the HR subagent log the same number, day by day? By channel?
- **Compare with a system engineering doesn't run.** Every hand-off opens a case in `tema_hr_raw.hr_cases` (`source = 'agent_handoff'`).
- **Compare the two clocks.** How long after `event_ts` does each row arrive? Does that change on some days?
- **Count what should be unique.** Is `event_id` unique?
- **Look at every column by day and by `subagent_version`.** Nulls, new values, values that disappear.
- **Line it up with `platform_releases`.**

A starter profile you can extend:

```sql
SELECT CAST(event_ts AS DATE) AS day,
       count(*)                          AS rows_delivered,
       count(DISTINCT event_id)          AS events,
       count_if(employee_id IS NULL)     AS no_employee_id,
       count(DISTINCT outcome)           AS outcomes,
       round(percentile(timestampdiff(SECOND, event_ts, _ingested_at), 0.5) / 60, 1) AS median_arrival_minutes
FROM tema_agent_raw.hr_subagent_events
GROUP BY ALL ORDER BY day;
```

<details>
<summary>Hint: the comparison that finds the biggest one</summary>

```sql
SELECT o.d, o.channel, o.routed, coalesce(h.logged, 0) AS logged, round(coalesce(h.logged, 0) / o.routed, 2) AS ratio
FROM (SELECT CAST(event_ts AS DATE) AS d, channel, count(*) AS routed
      FROM tema_agent_raw.orchestrator_requests WHERE routed_subagent = 'hr' GROUP BY ALL) o
LEFT JOIN (SELECT CAST(event_ts AS DATE) AS d, channel, count(DISTINCT event_id) AS logged
           FROM tema_agent_raw.hr_subagent_events GROUP BY ALL) h ON h.d = o.d AND h.channel = o.channel
WHERE o.d BETWEEN '2026-09-28' AND '2026-10-12'
ORDER BY o.d, o.channel;
```
</details>

<details>
<summary>Answer: the five problems</summary>

| # | Problem | Dates (UTC) | Rows | Dimension | Cause in `platform_releases` |
|---|---|---|---|---|---|
| 1 | `employee_id` empty; the ID moved to a new column `requester_employee_id` | 16 Sep 10:00 to 21 Sep 14:00 | 2,205 | Validity, consistency (schema drift) | HR subagent 2.12.0, fixed by 2.12.1 |
| 2 | Most Slack and mobile events never logged | 2 Oct 16:00 to 9 Oct 18:00 | about 2,180 missing (52% of HR requests in those days) | **Completeness** | HR subagent 2.14.0 (Friday deploy), fixed by 2.14.1 |
| 3 | `escalated` renamed `handed_off` | from 14 Oct 09:00, never reverted | 1,191 | Validity (value drift) | HR subagent 2.15.0 |
| 4 | Three days of events arrived late, in one burst | events 19 Oct 06:00 to 21 Oct 12:00, arrived 22 Oct 15:00 to 23 Oct 02:00 | 1,488 more than an hour late | **Timeliness** | None. The log pipeline stalled; 0.9.4 is the restart |
| 5 | The same event sent two or three times | 23 Oct 09:00 to 27 Oct 20:00, mobile only | 169 repeated rows | Uniqueness | Mobile app 5.3.0, fixed by 5.3.1 |

Queries for each are in [`solutions/week-13-five-problems.sql`](../solutions/week-13-five-problems.sql).
</details>

### 8. Your turn: what each problem did to the VP's answer

For each problem, fill in a table in `docs/data-quality-runbook.md` (the template has it):

| Problem | Row-level or dataset-level? | Would a rule on each row catch it? | What it did to Gabriel's numbers | Who fixes the source? | What should users be told, and when? |
|---|---|---|---|---|---|

<details>
<summary>Answer</summary>

| Problem | Level | Row rule catches it? | Effect on the VP's numbers | Fixes the source | Tell users |
|---|---|---|---|---|---|
| 1 Renamed requester | Row | Yes: `employee_id IS NOT NULL` | Week of 14 Sep looks half as busy: the rows vanish in the INNER JOIN | AI Platform | Nothing, once silver falls back to the new column. Tell HR Analytics |
| 2 Lost events | **Dataset** | **No: every row that arrived is valid** | Week of 5 Oct "down 55%". It wasn't: the orchestrator saw 529 HR requests from their org that week, about the same as September | AI Platform | **Yes, before anyone reads the numbers**, for as long as the gap exists. The events are gone for good |
| 3 Renamed outcome | Row | Yes: accepted values | Hand-off rate falls to 0% from 14 Oct | AI Platform | Nothing, once silver maps it. Tell HR Analytics |
| 4 Late data | **Dataset** | Partly: a row rule on arrival lag only sees the rows once they've arrived | On 20 to 22 Oct, the last three days look nearly empty | AI Platform (log pipeline) | Yes, while it's late: "these days will fill in" |
| 5 Duplicates | Row (across rows) | Yes, if you check uniqueness | Usage slightly inflated 23 to 27 Oct | Mobile Apps | Nothing, once silver deduplicates. Tell HR Analytics |

The pattern: the three row-level problems are fixable in the pipeline and invisible to users. The two dataset-level problems need checks against something outside the table, and a way to **tell the person asking** before they decide. That's Weeks 15 and 16.
</details>

### 9. Commit

Commit the three SQL files and your notes in `docs/data-quality-runbook.md`, and open a pull request.

## Checkpoint

- [ ] Four new tables loaded: 116,135 orchestrator requests, 33,989 HR subagent events, 18 releases, 6,463 HR cases.
- [ ] `dim_reporting_line` has 7,207 rows; Gabriel Sharma's org is the largest (811).
- [ ] `fact_hr_assistant_events` (first version) has 31,784 rows, and you can say where the other 2,205 went.
- [ ] The VP query shows 197 requests for the week of 5 October.
- [ ] All five problems found, with dates, and each classified as row-level or dataset-level.

## Why this matters at work

Your company is rolling out AI agents, and their logs will be joined to HR data the way you did today. The logs belong to engineering, change without notice, and break in ways that leave every query running and every dashboard green. Today's lesson is uncomfortable: the most damaging problem, the week of missing events, passed every row-level check you could write, and the answer it produced was confidently wrong. A VP could have funded the wrong thing for open enrollment. The next three weeks build what stops that: rules at the door, checks on the whole dataset, alerts to the team, and a warning in front of the person asking.
