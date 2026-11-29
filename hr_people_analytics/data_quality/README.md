# Data quality: Tema Assist and the HR subagent (Phase 7, Weeks 13 to 16)

**Finished versions.** Every file is the end state of its lab. **Tema Assist** is Tema's company-wide AI agent; its **HR subagent** answers questions about PTO, payslips, benefits, leave and policy. AI Platform (engineering) owns the logs; HR joins them to employee and hierarchy data. Five upstream problems are planted in the logs; the lab sheets walk through finding, catching and surfacing them. Everything is synthetic.

## Run order

| Step | File | Week | Creates |
|---|---|---|---|
| 0 | [`00_generate_agent_logs.py`](00_generate_agent_logs.py) | 13 | `tema_agent_raw.orchestrator_requests`, `hr_subagent_events`, `platform_releases`; `tema_hr_raw.hr_cases` (same file as the learner repo) |
| 1 | [`01_reporting_line.sql`](01_reporting_line.sql) | 13 | `tema_hr_gold.dim_reporting_line`: each person's VP and SVP |
| 2 | [`pipeline/hr_assistant_pipeline.sql`](pipeline/hr_assistant_pipeline.sql) | 14 | `tema_hr_agent` bronze, silver, completeness and quarantine, with expectations (a Lakeflow pipeline) |
| 2b | [`pipeline/silver_without_pipeline.sql`](pipeline/silver_without_pipeline.sql) | 14 | The same tables as plain SQL, if you can't run a pipeline |
| 3 | [`02_fact_hr_assistant.sql`](02_fact_hr_assistant.sql) | 14 | `tema_hr_gold.fact_hr_assistant_events` on silver (the Week 13 version is in `reference/snapshots/`) |
| 4 | [`04_contract_and_lineage.sql`](04_contract_and_lineage.sql) | 14 | `tema_hr_quality` schema, `accepted_values`, `contract_columns`, the contract check and lineage queries |
| 5 | [`05_quality_schema.sql`](05_quality_schema.sql) | 15 | `check_results`, `data_incidents`, `daily_data_status`, `hr_assistant_daily_status` |
| 6 | [`06_health_checks.sql`](06_health_checks.sql) | 15 | Runs every check as of `check_as_of`; opens, extends and resolves incidents; writes daily status |
| 6b | [`06b_record_downstream.sql`](06b_record_downstream.sql) | 15 | Downstream tables on each open incident, from lineage |
| 7 | [`07_backtest_health_checks.py`](07_backtest_health_checks.py) | 15 | Replays step 6 at 07:00 each day from 14 Sep to 31 Oct |
| 8 | [`08_alert_queries.sql`](08_alert_queries.sql) | 15 | Queries for the three SQL alerts to the HR Analytics team |
| 9 | [`09_guardrail.sql`](09_guardrail.sql) | 16 | `data_caveat()`, `open_data_issues`, `hr_assistant_usage()` |
| 10 | [`03_hr_assistant_metrics.sql`](03_hr_assistant_metrics.sql) | 16 | `tema_hr_semantic.hr_assistant_metrics` with `data_status` (needs step 5; the Week 13 version is in `reference/snapshots/`) |
| 11 | [`10_health_tags.sql`](10_health_tags.sql) | 16 | `data_health` tags on the fact table and metric view |
| | [`contracts/hr_subagent_events.yml`](contracts/hr_subagent_events.yml) | 14 | The data contract |
| | [`../genie/hr_assistant_insights.md`](../genie/hr_assistant_insights.md) | 16 | The HR Assistant Insights Genie Agent and its guardrail benchmark |

`reference/00_build_reference` runs steps 1 to 11 for `through_week` 13 to 16 (with the backtest standing in for a schedule).

## Jobs and alerts (set up by hand)

- Job `tema_hr_data_health`, hourly: the pipeline update (or step 2b), step 6, step 6b, step 11.
- Notification destinations: Slack `#hr-analytics-data-alerts` and the HR Analytics email list.
- Three SQL alerts on step 8's queries, about 10 minutes after the job.
- The Genie app for Slack, pinned to HR Assistant Insights.

## The five planted problems

| # | Problem | Dates (UTC) | Release |
|---|---|---|---|
| 1 | `employee_id` empty, moved to `requester_employee_id` | 16 Sep 10:00 to 21 Sep 14:00 | HR subagent 2.12.0 → 2.12.1 |
| 2 | Most Slack and mobile events never logged | 2 Oct 16:00 to 9 Oct 18:00 | HR subagent 2.14.0 → 2.14.1 |
| 3 | `escalated` renamed `handed_off` | from 14 Oct 09:00 | HR subagent 2.15.0 |
| 4 | Events arrive late in a burst | events 19 Oct 06:00 to 21 Oct 12:00 | log pipeline 0.9.4 restart |
| 5 | Mobile events sent two or three times | 23 Oct 09:00 to 27 Oct 20:00 | mobile app 5.3.0 → 5.3.1 |
