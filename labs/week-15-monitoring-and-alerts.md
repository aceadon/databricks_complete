# Week 15: Watch the whole dataset: monitoring, health checks and alerts

**Phase 7 (data quality)** · about 6 hours

## Goal

Catch the problems no row-level rule can see, and tell the right people without anyone watching a screen. You'll turn on Databricks **data quality monitoring**, build **health checks** that compare Tema Assist's telemetry with two independent sources, have them **open and close incidents by themselves**, replay September and October to see exactly when you'd have known, and send **email and Slack alerts** to the HR Analytics team.

## Before you start

- Week 14 done: the pipeline (or fallback) with `hr_assistant_events` and `orchestrator_hr_requests`, gold rebuilt on silver, `tema_hr_quality` with `accepted_values`.
- Workspace admin rights (Free Edition gives you these) to create notification destinations. A Slack workspace where you can add an incoming webhook is useful; a free one you create for this is fine.
- A branch `week-15`.

## Learn (about 1.5 hours)

1. Databricks docs: **Data quality monitoring** and **Anomaly detection**. Note what it watches and how:
   - **Freshness**: it learns each table's commit pattern and marks a table stale when the next commit is late.
   - **Completeness**: it predicts how many rows should be committed in 24 hours and marks the table incomplete when fewer arrive.
   - You turn it on for a whole **schema** (or up to 50 schemas from a catalog) in Catalog Explorer; results land in the system table `system.data_quality_monitoring.table_results`; alerts go to people or notification destinations when a table turns unhealthy. It needs serverless and `MANAGE` on the schema, and it learns from history, so a new table shows **Training** for a while. It's in Public Preview at the time of writing; check the status banner.
2. Docs: **Data profiling** (what used to be called Lakehouse Monitoring): time series profiles of a table, with profile and drift metrics tables you can query and alert on.
3. Docs: **Databricks SQL alerts** and **notification destinations**. An alert runs a query on a schedule, tests a condition, and notifies by email, Slack, Teams or webhook, with a template that can include the query results.

**Why build your own checks too?** The built-in monitor watches each table on its own, by when commits happen and how many rows they bring. It's the right first net across hundreds of tables, at no effort. It can't know that the orchestrator saw twice as many HR requests as the telemetry logged, or that the HR case system shows hand-offs the logs don't. That's business knowledge: **reconciling a dataset with an independent source**. You'll use both, and route both to the same people.

**Check yourself:** During the October gap, telemetry still arrived every few minutes from the web channel. Would a freshness check have fired? (No. Freshness asks "is anything arriving?", and something was. Completeness asks "is *everything* arriving?")

## Steps

### 1. Turn on data quality monitoring

In Catalog Explorer, open the schema `tema_agent_raw`, go to **Details > Data Quality Monitoring > Enable**, switch on **Anomaly detection**, and save. Do the same for `tema_hr_agent`. Look at the health indicator on each table over the next days.

> [!WARNING]
> **Untested in Databricks.** In a personal workspace the tables were written once by a notebook, so there is no commit history to learn from: expect **Training** or **Healthy**, not an incident. That's fine: the point is to know where the switch is and what it watches. At work, on pipelines that commit every hour, this is your broadest net. If the option is missing, your workspace may not have the preview; note it and carry on. Reading `system.data_quality_monitoring.table_results` needs an account admin to grant access.

### 2. Profile silver over time

In Catalog Explorer, open `tema_hr_agent.hr_assistant_events` > **Quality** > **Get started** (data profiling). Choose **Time series** with timestamp column `event_ts`, granularity **1 day**, and slice by `channel`. When it has run, open the generated dashboard and find the week of 5 October in the row count by channel.

Then query the profile metrics table it created (named `<table>_profile_metrics`):

```sql
SELECT window.start AS day, slice_key, slice_value, count
FROM tema_hr_agent.hr_assistant_events_profile_metrics
WHERE column_name = ':table' AND window.start BETWEEN '2026-09-28' AND '2026-10-12'
ORDER BY day, slice_value;
```

You'll see Slack and mobile fall to a third of their usual count while web carries on. The profile *shows* the drop; nothing in it says the drop is wrong, because people really do use the assistant less at weekends and in holidays. Only a comparison with the orchestrator can say "these requests happened and weren't logged".

> [!WARNING]
> **Untested in Databricks.** The column and table names of profile metrics vary by release (`window`, `slice_key`, `column_name = ':table'`); run `DESCRIBE` on the metrics table first. If data profiling isn't available in Free Edition, skip this step.

### 3. Create the data health tables

Create `hr_people_analytics/data_quality/05_quality_schema.sql` from [`solutions/week-15-quality-schema.sql`](../solutions/week-15-quality-schema.sql) and run it. It adds three tables to `tema_hr_quality`:

| Table | One row per | Who writes it | Who reads it |
|---|---|---|---|
| `check_results` | check, slice and date, per run (history kept) | the health checks | you, to see what each run saw |
| `data_incidents` | data problem: dates, status, a message for users, detail for analysts, likely cause, owner | the health checks: **opened, extended and closed without a person** | alerts, Genie, agents, dashboards |
| `daily_data_status` | dataset and date: `complete`, `in_progress`, `incomplete` or `known_gap`, with the note to show | the health checks, rebuilt each run | the metric view and Genie (Week 16) |

### 4. Your turn: write the completeness check

The heart of this week is one comparison. For each full day in the last 7 days, compare the HR requests the **orchestrator** routed (by `request_id`) with the events the **HR subagent** logged (by `event_id`), counting only rows that had arrived by `check_as_of`, overall and by channel. Fail below 95%, warn below 99%.

Write it as a `SELECT` first, with `check_as_of` set to Saturday 3 October, 07:00:

```sql
DECLARE OR REPLACE VARIABLE check_as_of TIMESTAMP DEFAULT TIMESTAMP'2026-10-03 07:00:00';
-- your query here
```

<details>
<summary>Hint</summary>

Two aggregates by `CAST(event_ts AS DATE)` and `channel`, each filtered on `_ingested_at <= check_as_of` and on dates from `date_sub(CAST(check_as_of AS DATE), 7)` to `CAST(check_as_of - INTERVAL 25 HOURS AS DATE)` (a day counts once it ended at least an hour ago), then a LEFT JOIN from the orchestrator side. Why from the orchestrator side? Because a day with *zero* telemetry must still show up, as 0%.
</details>

<details>
<summary>Answer</summary>

For 2 October you should get **501 of 682** (73.5%, fail), with Slack at 62% and mobile at 65%. The full statement, which also writes the result into `check_results`, is check 1 in [`solutions/week-15-health-checks.sql`](../solutions/week-15-health-checks.sql).
</details>

### 5. The full health check file

Create `hr_people_analytics/data_quality/06_health_checks.sql` from [`solutions/week-15-health-checks.sql`](../solutions/week-15-health-checks.sql). Read it top to bottom before you run it; every step has a comment. It runs six checks against engineering's **raw** tables (where an upstream change shows first):

| Check | Compares | Raises an incident when | Users see it? |
|---|---|---|---|
| `completeness` | telemetry vs the orchestrator's routed requests, per day and channel | a day is below 95% | **Yes** |
| `reconciliation` | logged hand-offs vs `agent_handoff` cases in the HR case system | (evidence only) | in the analyst detail |
| `freshness` | HR requests routed in the last 6 hours vs telemetry that arrived | requests were routed and **nothing** arrived | **Yes** |
| `duplicates` | rows vs distinct `event_id` | more than 0.5% repeated | No: silver deduplicates |
| `schema_drift` | rows with no `employee_id` | more than 1% | No: silver falls back |
| `unknown_values` | `outcome` and `channel` vs `accepted_values` | any value silver can't map | **Yes** |

Then it manages incidents, the part that removes the person from the loop:

1. **Open or extend.** Consecutive failing days of one check become one incident. If they touch an open incident, it grows instead of a new one opening. The likely cause is looked up in `platform_releases`: the latest logging release from three days before the problem began.
2. **Close.** When every re-checked affected day passes (late data arrived), or the latest day is clean again (a rename reverted, a retry bug fixed), the incident resolves itself.
3. **Known gap.** A completeness incident that hasn't recovered after four days won't: those events were never logged. It becomes a `known_gap`, and its warning stays with those dates for good.
4. **Write the messages.** Counts are recomputed over the whole affected range and a plain-language message is written for users, plus detail for HR Analytics.
5. **Daily status.** Every date since the pilot gets a status and a note.

Run it once as it is. `check_as_of` defaults to the latest arrival in the orchestrator log, late on 31 October. You'll see one duplicates incident, opened and closed in the same run because the retries stopped on 27 October, and nothing user-facing: today looks fine. That's the trap. The October gap is outside the 7-day window, so a check switched on today never sees it.

> [!WARNING]
> **Untested in Databricks.** The file uses `MERGE` with a CTE inside `USING`, `max_by`, `INSERT OVERWRITE` and session variables. If a `MERGE` is refused, the error names the step; the most likely fix is moving the `WITH` out of the `USING (...)` into a temporary view.

### 6. Replay the autumn: when would you have known?

Open [`hr_people_analytics/data_quality/07_backtest_health_checks.py`](../solutions/week-15-backtest-health-checks.py) as a notebook (copy it from the solutions folder) and run it. It clears the health tables, then runs your check file once per simulated day at 07:00 UTC from 14 September to 31 October, each time seeing only what had arrived by then.

You should end with five incidents:

| Incident | Status at the end | Detected | Users told |
|---|---|---|---|
| `schema_drift` 16 to 21 Sep | resolved 23 Sep | Thu 17 Sep 07:00 | No (silver handles it) |
| **`completeness` 2 to 9 Oct** | **known_gap**, 52% missing | **Sat 3 Oct 07:00**, 15 hours after the deploy | **Yes** |
| `completeness` 19 to 21 Oct | resolved 23 Oct (arrived late) | Tue 20 Oct 07:00 | Yes, while it was late |
| `freshness` from 19 Oct | resolved 22 Oct (arriving again) | Tue 20 Oct 07:00 | Yes |
| `duplicates` 23 to 27 Oct | resolved 29 Oct | Sat 24 Oct 07:00 | No (silver handles it) |

The gap was detected on **Saturday 3 October**, nine days before Gabriel asked. The likely cause on the incident names **HR subagent 2.14.0, deployed Friday 2 October 16:00 UTC: "New async telemetry exporter for Slack and mobile connectors"**. Nobody looked anything up.

Read the user messages the checks wrote. This one would have reached Gabriel:

> *Tema Assist HR data for Oct 2 to Oct 9 is permanently incomplete: about 52% of HR assistant requests were never logged because of an upstream logging fault. The orchestrator log shows about 4,166 HR requests in that time, not 1,983. Treat trends across these dates with care.*

### 7. Your turn: what if nobody had mapped `handed_off`?

Delete the `handed_off` row from `accepted_values`, rerun the backtest from 10 to 20 October, and read what happens on 14 October. Then put the row back.

<details>
<summary>Answer</summary>

An `unknown_values` incident opens on **Thu 15 Oct 07:00** for 14 October onwards, user-facing: *"Some Tema Assist HR records from Oct 14 to Oct 19 have outcome or channel values the reports don't recognise yet, so breakdowns by outcome or channel for these dates may be wrong until HR Analytics maps them."* One row in `accepted_values` (and the `CASE` in silver) closes it. That's the right split of work: the check notices without anyone, a person decides what the new value means.
</details>

### 8. Alerts to the HR Analytics team

**Notification destinations** (admin): **Settings > Notifications > Add destination**.

- **Slack:** in Slack, create an incoming webhook for a channel `#hr-analytics-data-alerts` (Slack's "Incoming WebHooks" or a Slack app with a webhook), then add a Slack destination in Databricks with that URL. Name it `HR Analytics Slack`.
- **Email:** at work, a destination for the HR Analytics team's distribution list. In a personal workspace, use your own address as a stand-in.

**Alert 1: an HR data incident opened or changed.** Save the first query in [`solutions/week-15-alert-queries.sql`](../solutions/week-15-alert-queries.sql) as `hr_data_incident_changes`, then **Alerts > Create alert** on it:

- Condition: first value of `incidents_changed` **> 0**. Empty result: **OK**.
- Schedule: every hour, about 10 minutes after the health check job (step 9).
- Notify: `HR Analytics Slack` and the email destination.
- Template (custom):

  Subject: `{{ALERT_STATUS}}: Tema Assist HR data incident`

  Body for Slack (Markdown):
  ```text
  :rotating_light: *HR data health*: {{ALERT_NAME}} is {{ALERT_STATUS}}
  Changed incidents: {{QUERY_RESULT_VALUE}}
  {{QUERY_RESULT_ROWS}}
  Open: {{ALERT_URL}}
  ```

  Body for email (HTML): include `{{QUERY_RESULT_TABLE}}`, which only email renders.

**Alert 2: telemetry stopped arriving.** A second, simpler net straight from the freshness check (the second query in the same file), every hour, to the same destinations.

Also go back to step 1's schema settings and switch on **Alerts** for data quality monitoring, sending to the same two destinations. Now the built-in monitor and your checks both reach the HR Analytics team in the same place.

> [!WARNING]
> **Untested in Databricks.** Alert template variables and the Markdown editor differ between the new and legacy alert editors; the names above (`QUERY_RESULT_VALUE`, `QUERY_RESULT_ROWS`, `QUERY_RESULT_TABLE`, `ALERT_URL`) are from the current docs. Creating a Slack destination needs workspace admin. **Recording a demo?** Never show your personal email address or account: use a team address or crop it out.

### 9. Schedule it

Create a job `tema_hr_data_health`, hourly:

1. **Pipeline task:** refresh `tema_hr_assistant` (skip if you use the fallback).
2. **SQL file task:** `hr_people_analytics/data_quality/06_health_checks.sql` on your SQL warehouse.
3. **SQL file task, optional:** [`06b_record_downstream.sql`](../solutions/week-15-record-downstream.sql), which writes the lineage list of affected tables onto every incident (needs `system.access.table_lineage`).

### 10. Watch it fire live

Make the October deploy happen again, now, with everything switched on:

1. Truncate `check_results`, `data_incidents` and `daily_data_status`.
2. Run the log generator with `load_through` = `2026-10-01 12:00:00` and `mode` = `overwrite`. Run the pipeline with **Full refresh** (or the fallback) and the health checks: all clear.
3. Run the generator with `mode` = `append_next` and `step_hours` = `24`, then the pipeline and checks. All clear: 1 October is complete.
4. Run `append_next` once more. Now 2 October is a full day and two-thirds of its Slack and mobile telemetry is missing. The checks open `hr_assistant-completeness-20261002`, and within the hour your alert lands in `#hr-analytics-data-alerts` and the inbox, naming HR subagent 2.14.0.

Keep this setup: Week 16 and the demo use it.

### 11. Commit

Commit the quality schema, health checks, backtest notebook and alert queries, and open a pull request.

## Checkpoint

- [ ] Data quality monitoring is on for `tema_agent_raw` and `tema_hr_agent` (or you've noted why it isn't available).
- [ ] Your completeness query gives 501 of 682 for 2 October as of 3 October 07:00.
- [ ] The backtest ends with the five incidents above, and the October gap is a `known_gap` detected on 3 October.
- [ ] `daily_data_status` shows 2 to 9 October as `known_gap`.
- [ ] An alert reaches Slack and email when an incident opens.

## Why this matters at work

Most teams find out about a data gap the way Public Health England did: someone notices a number that looks odd, days later. You've built the opposite: checks that compare a dataset with sources it can't fool, incidents that open, grow and close themselves, a likely cause pulled from engineering's own release log, and an alert to the team that owns the numbers within the hour. The replay is also a strong argument at work: it shows, with dates, that the problem was knowable nine days before the leader asked. What's still missing is the leader. They don't read `#hr-analytics-data-alerts`. Week 16 puts the warning where they ask.
