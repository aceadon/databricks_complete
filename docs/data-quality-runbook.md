# Data quality runbook: Tema Assist HR telemetry

*Finished example (Weeks 13 to 16). Synthetic data: Tema is a fictional company. The learner repo has the blank template.*

## The dataset

| | |
|---|---|
| Tables | `tema_agent_raw.hr_subagent_events` (engineering), `tema_hr_agent.hr_assistant_events` (silver), `tema_hr_gold.fact_hr_assistant_events`, `tema_hr_semantic.hr_assistant_metrics` |
| Produced by | AI Platform (engineering), `#ai-platform-oncall` |
| Owned for HR by | HR Analytics, `#hr-analytics-data-alerts` and the HR Analytics inbox |
| Independent sources to check it against | `tema_agent_raw.orchestrator_requests` (every request routed to HR), `tema_hr_raw.hr_cases` (every hand-off opens a case), `tema_agent_raw.platform_releases` (what changed) |
| Used by | The HR assistant adoption dashboard, the HR Assistant Insights Genie Agent (UI and Slack), Tema Assist itself through `data_caveat`, VPs and HRBPs asking about their orgs |
| Contract | [`hr_subagent_events.yml`](../hr_people_analytics/data_quality/contracts/hr_subagent_events.yml), version 1.1.0 |

## What each problem did to the VP's answer (Week 13)

| Problem | Row-level or dataset-level? | Would a rule on each row catch it? | What it did to Gabriel's numbers | Who fixes the source? | What should users be told, and when? |
|---|---|---|---|---|---|
| 1 Renamed requester | Row | Yes: `employee_id IS NOT NULL` | Week of 14 Sep looks half as busy (267 vs 534): the rows vanish in the INNER JOIN | AI Platform | Nothing, once silver falls back to the new column. Tell HR Analytics |
| 2 Lost events | **Dataset** | **No: every row that arrived is valid** | Week of 5 Oct "down 55%" (197). The orchestrator saw 529, about the same as September | AI Platform | **Yes, before anyone reads the numbers**, for as long as the gap exists. The events are gone for good |
| 3 Renamed outcome | Row | Yes: accepted values | Hand-off rate falls to 0% from 14 Oct | AI Platform | Nothing, once silver maps it. Tell HR Analytics |
| 4 Late data | **Dataset** | Partly: a rule on arrival lag only sees rows once they've arrived | 20 to 22 Oct look nearly empty until the backlog lands | AI Platform (log pipeline) | Yes, while it's late: "these days will fill in" |
| 5 Duplicates | Row (across rows) | Yes, if you check uniqueness | Usage slightly inflated 23 to 27 Oct (169 extra rows) | Mobile Apps | Nothing, once silver deduplicates. Tell HR Analytics |

## Checks (Weeks 14 and 15)

| Check | Where it runs | Threshold | Opens an incident? | Users see it? |
|---|---|---|---|---|
| `event_id` present | Pipeline expectation, bronze | Any NULL | Fails the update | No |
| Has a requester, known outcome, valid latency and CSAT | Pipeline expectations, silver | Row dropped to quarantine | No (counted in the event log) | No |
| Daily completeness ≥ 95% of routed | Pipeline aggregate expectation, and `06_health_checks.sql` | Fail < 95%, warn < 99% | Yes: `completeness` | **Yes** |
| Hand-offs reconcile with HR cases | `06_health_checks.sql` | Fail < 95% | Recorded | No |
| Freshness (rows arriving) | `06_health_checks.sql` | No rows in 6 hours while 5 or more were routed | Yes: `freshness` | **Yes** |
| Duplicates | `06_health_checks.sql` | Over 0.5% repeated | Yes: `duplicates` | No (silver deduplicates) |
| Schema drift (`employee_id` empty) | `06_health_checks.sql` and the contract check | Over 1% | Yes: `schema_drift` | No (silver falls back) |
| Unknown values | `06_health_checks.sql` against `accepted_values` | Any | Yes: `unknown_values` | **Yes** until mapped |
| Contract vs `information_schema` | `04_contract_and_lineage.sql`, and in staging before a logging release | Any difference | Blocks the release | No |
| Freshness and completeness anomalies | Data quality monitoring on `tema_hr_gold` | Learned | Alerts on its own | No |

## When an alert fires

1. **Acknowledge** in `#hr-analytics-data-alerts` within one working hour (react, and reply with who's on it).
2. **Read the incident**: `SELECT * FROM tema_hr_quality.data_incidents WHERE status <> 'resolved'`. `likely_cause` names the latest logging release a few days either side of the start; `downstream_assets` lists what reads the table.
3. **Contact the producer**: post in `#ai-platform-oncall` with the incident ID, the dates, the missing share and the release.
4. **Check what users see**: `SELECT * FROM tema_hr_quality.open_data_issues`. The message is written by the checks; only edit `user_message` if it's misleading, and note why.
5. **Closing**: completeness and freshness incidents resolve themselves when the checks pass again; after 96 hours without recovery a completeness incident becomes a `known_gap` and stays visible. A person closes the loop with the post-incident review.

## Who does what (Week 16)

| Step | Automatic? | Who knows | A person still… |
|---|---|---|---|
| HR subagent 2.14.0 ships on Friday 16:00 | No | AI Platform | …should have announced it (contract), and not shipped on a Friday |
| Telemetry drops; the next health check run sees 2 Oct at 73% | Yes | | |
| Incident opens with dates, missing share, likely cause and downstream tables | Yes | | |
| Alert in `#hr-analytics-data-alerts` and email | Yes | HR Analytics | …acknowledges it and pings `#ai-platform-oncall` |
| Every query on the metric view carries `days_with_data_issues`; Genie, Slack and agents lead with the warning | Yes | Anyone who asks | |
| Status tag on the table and metric view says `degraded` | Yes | Anyone browsing | |
| Fix (2.14.1) ships 9 Oct | No | AI Platform | …fixes the exporter |
| After four days without recovery, the incident becomes a `known_gap` and the message changes to "permanently incomplete" with the orchestrator's count | Yes | Anyone who asks | |
| Post-incident review and contract change | No | HR Analytics, AI Platform | …writes it within a week and adds the deploy rules |

The data team's only required action before a leader is protected is **none**. Everything a person does is fixing the cause or improving the process.

## Post-incident review: the October gap

| | |
|---|---|
| What happened | HR subagent 2.14.0 (Friday 2 Oct, 16:00 UTC) replaced the telemetry exporter for Slack and mobile. Its buffer overflowed and dropped about 86% of those events. Web was unaffected. 2.14.1 fixed it on 9 Oct, 18:00 |
| Impact | 2 to 9 Oct: about 52% of HR requests never logged (1,983 of 4,166 at 5,000 people). The loss is permanent. Weekly usage for every org looked down by half for the week of 5 Oct |
| How long until HR Analytics knew | At the first health check run after 2 Oct was complete enough to compare (daily replay: 3 Oct, 07:00; hourly schedule: within the hour of the drop showing in the daily ratio) |
| How long until a leader asking was warned | Immediately from the same run: the status table, the metric view and `data_caveat` all changed in that run |
| Root cause | A logging change shipped without announcement, without a staging check of completeness, on a Friday |
| What changes | Contract 1.1.0: announce logging releases 2 working days ahead; completeness check in staging; no Friday logging releases. Orchestrator count shown beside telemetry in `hr_assistant_usage` |
