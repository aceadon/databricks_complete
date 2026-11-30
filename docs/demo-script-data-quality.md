# Demo script: when the logs go quiet

*Phase 7 (Weeks 13 to 16). About 5 minutes. Recorded and shared, not presented live, so it ends on the point rather than a question. Tema is fictional and every number is synthetic, from the 70,000-person build.*

**The one-line version:** an upstream logging change halved a VP's numbers for a week; the checks caught it within the hour and told the HR Analytics team, and when the VP asked Genie in Slack, the answer led with the warning. Nobody on the data team had to step in.

The scene-by-scene narration, picture and on-screen actions are in [`demo-video/data-quality/shot-list.md`](../demo-video/data-quality/shot-list.md) (generated from `scenes.json`). This page is the plan around it: who it's for, the numbers, how to set it up, and what can go wrong.

## Who it's for

| Audience | What they should leave with |
|---|---|
| HR and People Ops leaders | AI answers about their orgs will be wrong sometimes for reasons nobody in HR caused; this is how they get told in the same answer |
| The HR Analytics team | They hear about upstream problems from a check within the hour, not from a VP days later |
| Engineering (AI Platform) | A short contract and a release log prevent most of it; the rest is caught automatically |
| The data platform team | The pattern is a few tables and one function, reusable for any dataset |

## The story in numbers (70,000 people)

| Fact | Value |
|---|---|
| The VP | Gabriel Sharma, VP of Trust & Safety Operations (1,610 people) |
| Their org's HR assistant requests, telemetry, weeks of 7 Sep to 28 Sep | 1,035, 1,106, 1,093, 987 (about 1,050 a week) |
| Week of 5 Oct, telemetry | **421**: "down 60%" |
| Week of 5 Oct, orchestrator (routed to HR) | **1,125**, against about 1,073 a week in September: usage was steady |
| The release | HR subagent 2.14.0, Friday 2 Oct 16:00 UTC, new async telemetry exporter for Slack and mobile; fixed by 2.14.1 on 9 Oct |
| Company-wide, 2 to 9 Oct | 27,769 of 58,592 routed HR requests logged (about 53% missing) |
| Detected | The first health check run with 2 October complete enough to compare (3 Oct 07:00 in the daily replay); within the hour on an hourly job |
| Becomes a known gap | After 96 hours without recovery; the message changes to "permanently incomplete" with the orchestrator's count |
| VP asks | Monday 12 October, nine days after the checks knew |

At 5,000 people the same story reads 197 logged against 529 routed (see the lab sheets).

## Before recording

**Data and build** (the day before):

1. Generate Tema at 70,000 people (`00_generate_hr_data.py`), then the logs with `data_quality/00_generate_agent_logs.py`.
2. Build through week 16 with `reference/00_build_reference` (`through_week` 16). To demo from the `tema_hr_*` names the labs use, set `reference_prefix` to `tema_hr`; that replaces your own gold, semantic and secure objects, so commit your work first.
3. Create the **HR Assistant Insights** Genie Agent from [`genie/hr_assistant_insights.md`](../hr_people_analytics/genie/hr_assistant_insights.md) and run its benchmark once. Questions 1 and 7 are the ones in the video.
4. Tag the tables: run `10_health_tags.sql` so the metric view shows `data_health = known_gaps`.

**Slack** (a free demo workspace, not your company's):

1. Create `#hr-analytics-data-alerts`, add it as a Slack notification destination in Databricks, and create Alert 1 from [`08_alert_queries.sql`](../hr_people_analytics/data_quality/08_alert_queries.sql) with the template from the Week 15 lab.
2. Add a second Slack member named **Gabriel Sharma (demo)** for the VP persona.
3. Install the Databricks Genie app, sign in, and run `/databricks-genie config` to pin HR Assistant Insights in the DM you'll record.
4. Check what the Slack app shows after sign-in. If any screen shows your email or account name, crop it or record around it.

**Session A: the alert (record DQ-06 and DQ-07)**

1. Reload the logs as they were at 07:00 on 3 October: run `00_generate_agent_logs.py` with `load_through` = `2026-10-03T07:00:00` and `mode` = `overwrite`.
2. Rebuild silver (`pipeline/silver_without_pipeline.sql`, or a pipeline update), run `05_quality_schema.sql`, then `06_health_checks.sql` once (its `check_as_of` is the latest arrival, so this is the 07:00 run). The incident `hr_assistant-completeness-20261002` opens.
3. Run Alert 1 now (or wait for its schedule). It fires because the incident changed in the last 65 minutes. Record the Slack message and the email body (crop the To and From lines).
4. Record DQ-06 on the incident table.

**Session B: the VP's question (record DQ-03, DQ-09 and DQ-10)**

1. Reload everything: `00_generate_agent_logs.py` with `load_through` empty, then rebuild through week 16 again (step 2 of the data and build list). The build replays the checks through 31 October, so the October gap is now a `known_gap`.
2. Warm up: run each query once, ask Genie the question once in the UI, then clear results.
3. Record DQ-03 (the weekly chart), DQ-09 (Slack) and DQ-10 (the function and Catalog Explorer).

**Every take:** close the Genie right-hand pane and any account menus; no personal email or account details on screen; light theme, 1920×1080, browser zoom 125%, notifications off.

## The script

| Part | Time | Scenes | What happens |
|---|---|---|---|
| The hook | 0:00 | DQ-01, DQ-02 | Unity Software 2022 (bad data from one customer, about $110M of revenue). Then Tema Assist and its HR subagent: engineering owns the logs, HR joins them to the org |
| The wrong answer | 0:55 | DQ-03, DQ-04 | Gabriel's org "down 60%" in the week of 5 Oct. It's a Friday logging release: the orchestrator saw 1,125, slightly more than September. Every row that arrived is valid |
| Outcome 1: the HR Analytics team knows | 1:45 | DQ-05 to DQ-07 | Health checks reconcile with the orchestrator and HR cases, open an incident with its likely cause, and alert `#hr-analytics-data-alerts` and email within the hour |
| Outcome 2: the VP is warned in the answer | 2:31 | DQ-08 to DQ-10 | Gabriel asks Genie in Slack. The reply opens with the warning and the orchestrator's count, and won't recommend funding from the gap week. Under it: one status table, one function, a tag |
| What's automatic | 3:31 | DQ-11 | Everything before the VP is protected is automatic; people fix the cause and change the rules (announce logging releases, staging checks, no Friday releases) |
| Close | 3:52 | DQ-12 | Agents will answer leaders whether or not the data is whole. The asks: a release log, a contract, an alert destination, one status table everyone can read. The VP would have been told in the same message |

### What the Slack answer should look like

> ⚠️ **Data warning:** 5 of 7 days in this range have incomplete data. Tema Assist HR data for Oct 2 to Oct 9 is permanently incomplete: about 53% of HR assistant requests were never logged because of an upstream logging fault. The orchestrator log shows about 58,592 HR requests in that time, not 27,769. Treat trends across these dates with care.
>
> For Gabriel Sharma's org, the logs show 421 requests in the week of 5 October, but the orchestrator routed **1,125** HR requests that week, compared with about 1,073 a week in September. Usage was steady, not down.
>
> I wouldn't base a staffing decision on the logged numbers for that week. On the reliable figures, demand held steady, and benefits questions have been climbing since 19 October.

Genie's wording will differ. What must hold: the warning comes **first**, the routed count is given, and there's no recommendation from the gap week. If it buries the warning, tighten the instructions or make the trusted example query select `data_caveat` (see the Week 16 lab, step 3).

## The 60-second version (to say live, or as a voice note)

"We're about to let leaders ask an AI agent about their orgs. Here's the risk. Engineering shipped a logging change on a Friday and half of the HR assistant's events went missing for a week. A VP's usage chart said their org was down 60%. It wasn't: the agent's own front door logged slightly more requests than September. Every row that arrived was valid, so nothing failed. What I built does two things. Health checks compare the HR logs with two independent sources every hour, open an incident with the likely cause, and alert our HR Analytics team in Slack and email. And because the status lives in the data, when the VP asked Genie in Slack, the answer started with the warning and the real count. Nobody on the data team had to step in. It needs a release log from engineering, a short contract, and one status table everyone can read."

## If something goes wrong

| Problem | Fix |
|---|---|
| Alert 1 doesn't fire in session A | It only looks at incidents changed in the last 65 minutes: rerun `06_health_checks.sql`, then run the alert |
| Genie gives the numbers without the warning | Make sure the asker can read `tema_hr_quality` (grants), the agent has `data_caveat` as a trusted function, and the example SQL includes it |
| The Slack app isn't allowed in your workspace | Record the same question in the Genie UI (DQ-09); say "in Genie" instead of "in Slack" in the narration |
| The weekly chart shows a dip in mid-September too | You're on the Week 13 fact table (raw logs, INNER JOIN): build through week 14 or later |
| Numbers differ from the table above | You're not on the 70,000-person data, or the logs were loaded with `load_through` set |
