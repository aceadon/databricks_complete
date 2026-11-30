# Week 16: The guardrail: warn the person asking, before they decide

**Phase 7 (data quality)** · about 6 hours, plus the demo

## Goal

Put the warning where the decision happens. Make one function and one status table the single answer to "can I trust this?", wire them into the metric view, a Genie Agent, Genie in Slack and any agent, and show both outcomes of the October incident: the **HR Analytics team alerted** by email and Slack within the hour, and **Gabriel Sharma warned inline** in Slack when they ask about the affected week. Then write the runbook that says what's automatic and what still needs a person.

## Before you start

- Week 15 done: health checks run on a schedule, the backtest (or the live replay) has produced the October incidents, and alerts reach Slack and email.
- Your Week 7 Genie experience (instructions, trusted assets, benchmarks).
- For the Slack part: a Slack workspace where you can install apps. A free workspace you create for this is ideal, with a second account named for the demo persona (for example *Gabriel Sharma (demo)*).
- A branch `week-16`.

## Learn (about 1 hour)

1. Docs: **Genie trusted assets** (example SQL and Unity Catalog functions), and **Databricks Genie app for Slack**: install, `/databricks-genie config` to pin a Genie Agent to a channel or DM, answers run **with the asking user's credentials**, and Slack questions show up in `system.access.audit` (`service_name = 'genieChat'`).
2. Docs: **Unity Catalog functions as agent tools** (AI Playground and Agent Bricks can call a UC function).
3. Reread the Week 13 table of who should be told what. This week turns it into behaviour.

**The design principle:** don't make each consumer remember to check. Put data health **in the data**, as a status every query can join and a function every tool can call, kept up to date by the checks. Then a dashboard, Genie, Tema Assist itself or a Tableau workbook all say the same thing, and nobody has to post a warning by hand.

## Steps

### 1. One function, one view, one trusted function

Create `hr_people_analytics/data_quality/09_guardrail.sql` from [`solutions/week-16-guardrail.sql`](../solutions/week-16-guardrail.sql) and run it:

| Object | What it returns |
|---|---|
| `tema_hr_quality.data_caveat(dataset, from_date, to_date)` | A sentence to show with any answer about those dates, or NULL when every date is complete |
| `tema_hr_quality.open_data_issues` | Every warning users should see right now |
| `tema_hr_quality.hr_assistant_usage(vp, from_date, to_date)` | Weekly HR assistant use for one VP's org, with the orchestrator's count and the warning in each row |

Try it:

```sql
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

SELECT tema_hr_quality.data_caveat('hr_assistant', '2026-10-05', '2026-10-11');
SELECT tema_hr_quality.data_caveat('hr_assistant', '2026-09-07', '2026-09-13');   -- NULL
SELECT * FROM tema_hr_quality.hr_assistant_usage('Gabriel Sharma', '2026-09-07', '2026-10-18') ORDER BY week_start;
```

The first returns *"Data warning: 5 of 7 days in this range have incomplete data. Tema Assist HR data for Oct 2 to Oct 9 is permanently incomplete…"*. The last shows the week of 5 October with **197** logged requests next to **529** routed by the orchestrator, flagged `known_gap`.

> [!WARNING]
> **Untested in Databricks.** SQL table functions with a `WITH` clause, and scalar functions whose body is a query, are supported on current runtimes; if `CREATE FUNCTION` refuses the body, move the query into a view and select from it in the function.

### 2. Put the status into the semantic layer

Update `03_hr_assistant_metrics.sql` so the metric view joins `tema_hr_quality.hr_assistant_daily_status` on the event date, and add:

- a dimension `data_status` (`complete`, `in_progress`, `incomplete`, `known_gap`, or `not checked` when there's no row),
- a dimension `data_note` (the note to show),
- a measure `days_with_data_issues`.

Give each a `comment` that tells a reader, or Genie, what to do with it.

<details>
<summary>Answer</summary>

[`solutions/week-16-hr-assistant-metrics.sql`](../solutions/week-16-hr-assistant-metrics.sql). The join:

```yaml
joins:
  - name: status
    source: {catalog}.tema_hr_quality.hr_assistant_daily_status
    on: source.event_date = status.status_date
```

and the measure:

```yaml
  - name: days_with_data_issues
    display_name: Days with data issues
    comment: 'Days in the selection whose data is not complete. Anything above 0 means read data_note before using the numbers.'
    expr: COUNT(DISTINCT CASE WHEN COALESCE(status.status, 'not checked') <> 'complete' THEN source.event_date END)
```
</details>

Now the same weekly query from Week 13 can't hide the problem:

```sql
SELECT week, MEASURE(requests), MEASURE(days_with_data_issues)
FROM tema_hr_semantic.hr_assistant_metrics
WHERE vp_name = 'Gabriel Sharma' AND week BETWEEN '2026-09-07' AND '2026-10-12'
GROUP BY ALL ORDER BY week;
```

The weeks of 28 September (3 days) and 5 October (5 days) carry their issue days with them, in every dashboard and BI tool that uses the metric view, including a Tableau workbook connected to it.

### 3. Your turn: the Genie Agent

Create a Genie Agent **HR Assistant Insights** with:

- **Data:** `hr_assistant_metrics`, `open_data_issues` and `hr_assistant_daily_status`. Nothing from `tema_agent_raw` or `tema_hr_agent`.
- **Trusted functions:** `data_caveat` and `hr_assistant_usage`.
- **Example SQL:** one usage-by-week query that includes `data_caveat`.
- **Instructions:** write the instructions that make Genie check data health first and **lead** with the warning. Think about what Genie must never do (bury the warning, round it to "data may be incomplete", or recommend a decision from gap dates).

<details>
<summary>Answer</summary>

The full instructions, example SQL and a 7-question guardrail benchmark are in [`solutions/week-16-genie-hr-assistant-insights.md`](../solutions/week-16-genie-hr-assistant-insights.md). The core lines:

```text
- Before you give any number from hr_assistant_metrics or hr_assistant_usage, run
  SELECT tema_hr_quality.data_caveat('hr_assistant', '<first date>', '<last date>')   (dates as 'yyyy-MM-dd')
  for the exact dates in the question.
- If it returns text, START your answer with "⚠️ Data warning:" and that text, in plain words, before any number or chart.
- For any question about how much a VP's org uses the assistant, call hr_assistant_usage and show
  requests_routed_to_hr (the orchestrator's count) next to requests.
- When any week in a comparison isn't complete, use requests_routed_to_hr for every week in it, and
  average as total / number of weeks. A week is complete only if every day in it is.
- Never make a recommendation about funding, staffing or cutting, even when asked. No heading or sentence
  may judge that decision (no "support", "justify", "warrant"). Describe the usage only, and end with
  exactly: "The decision is yours."
```
</details>

Ask it Gabriel's question from Week 13, word for word. A good answer opens with the warning, gives 529 routed requests for the week of 5 October against about 522 a week in September, and says usage was steady. Then run the 7 benchmark questions and score **warned correctly** separately from **numbers right**.

> [!WARNING]
> **Tested 29 Nov 2026:** Genie can't add a function with `DATE` parameters as a trusted asset ("Parameter from_date has an unsupported type: date"), which is why both functions take dates as strings (`'2026-10-05'`). Without the trusted functions, Genie still led with the warning but left out the orchestrator's count.
>
> Genie may not call a trusted function every time from instructions alone. If it skips the check, make the example SQL do the work (a trusted query that already selects `data_caveat`), and lean on `data_status` in the metric view, which Genie sees whenever it queries it. Record which version held up on the benchmark.

### 4. Health on the label: tags

Add [`10_health_tags.sql`](../solutions/week-16-health-tags.sql) as the last task of the `tema_hr_data_health` job. It sets a `data_health` tag (`healthy`, `degraded` or `known_gaps`) on the gold fact table and the metric view after each run, so the status shows in Catalog Explorer and search, and is part of the context Genie reads.

> [!WARNING]
> **Untested in Databricks.** If your account uses governed tags, `data_health` must be an allowed key; at work, ask for it. `ALTER VIEW … SET TAGS` on a metric view may need a recent release.

### 5. Outcome two: Gabriel asks in Slack

1. **Install the Databricks Genie app for Slack** (a Slack workspace admin approves it), sign in, and run `/databricks-genie config` in a channel or DM to pin **HR Assistant Insights**.
2. **Grant the guardrail to everyone who can read the data.** Genie in Slack runs as the person asking. If Gabriel can read `hr_assistant_metrics` but not `daily_data_status`, they get the numbers without the warning, the worst of both. Grant `SELECT` on `tema_hr_quality.daily_data_status`, `hr_assistant_daily_status` and `open_data_issues`, and `EXECUTE` on both functions, to the same group that reads the metric view.
3. As the demo persona, ask:

   > *"How much did my org use the HR assistant the week of October 5, compared with September? I'm deciding whether to fund extra HR coordinators for open enrollment."*

   (In a personal workspace the persona can't be a second Databricks user; ask as yourself and name the VP: *"…Gabriel Sharma's org…"*.)

4. The reply should **open** with the warning, give the orchestrator's count, and decline to recommend funding on the strength of the gap week. Screenshot it.

> [!WARNING]
> **Untested in Databricks.** The Slack app needs workspace and Slack admin approval, and some workspaces restrict it (IP access lists, Private Link). If you can't install it, ask the same question in the Genie UI and in Genie One; the guardrail is the same. **Recording a demo?** Use the demo persona and a demo Slack workspace, and never show your personal email or account details.

### 6. And for any agent

The same function works as a tool for any agent, including Tema Assist itself. In **AI Playground**, pick a model that supports tools, add `tema_hr_quality.data_caveat` and `tema_hr_quality.hr_assistant_usage` as tools, give it a system prompt with the "data health comes first" lines from step 3, and ask Gabriel's question. One guardrail, every consumer.

### 7. Your turn: what's automatic, and what isn't

Complete the **Who does what** section of [`docs/data-quality-runbook.md`](../docs/data-quality-runbook.md) for the October incident: for each step from "the deploy ships" to "the incident is closed", say whether it happens by itself, who is told, and what a person still has to do.

<details>
<summary>Answer</summary>

| Step | Automatic? | Who knows | A person still… |
|---|---|---|---|
| HR subagent 2.14.0 ships on Friday 16:00 | No | AI Platform | …should have announced it (contract), and not shipped on a Friday |
| Telemetry drops; next health check run sees 2 Oct at 73% | Yes | | |
| Incident opens with dates, missing share, likely cause and downstream tables | Yes | | |
| Alert in `#hr-analytics-data-alerts` and email | Yes | HR Analytics | …acknowledges it and pings `#ai-platform-oncall` |
| Every query on the metric view carries `days_with_data_issues`; Genie, Slack and agents lead with the warning | Yes | Anyone who asks | |
| Status tag on the table and metric view says `degraded` | Yes | Anyone browsing | |
| Fix (2.14.1) ships 9 Oct | No | AI Platform | …fixes the exporter |
| After four days without recovery, the incident becomes a `known_gap` and the message changes to "permanently incomplete" with the orchestrator's count | Yes | Anyone who asks | |
| Post-incident review and contract change | No | HR Analytics, AI Platform | …writes it within a week and adds the deploy rules |

The data team's only required action before a leader is protected is **none**. Everything a person does is fixing the cause or improving the process.
</details>

### 8. Rehearse the two outcomes

With the live replay from Week 15 (load through 1 October, then step forward a day at a time):

1. Step to 3 October: within the hour the alert lands in `#hr-analytics-data-alerts` and the HR Analytics inbox.
2. As Gabriel, ask the Slack question: the reply leads with the warning.
3. Step on to 14 October: the incident is now a `known_gap`. Ask again: the warning has changed by itself to "permanently incomplete", with the orchestrator's count.

This is the demo. The script and shot list are in the reference repo's `demo-video/data-quality/`.

### 9. Close out

- Add a **data quality** section to [docs/pilot-proposal.md](../docs/pilot-proposal.md): which datasets need health checks first at your company, the two outcomes, and the asks (a release log engineering keeps, a notification destination for the HR analytics team, and grants on the guardrail).
- Tick Phase 7 in the [plan's progress tracker](../plan/zero-to-semantic-hero.md#progress-tracker).
- Commit and open a pull request.

## Checkpoint

- [ ] `data_caveat('hr_assistant', '2026-10-05', '2026-10-11')` returns the known-gap warning; September returns NULL.
- [ ] `hr_assistant_usage` shows 197 logged and 529 routed for Gabriel Sharma's week of 5 October.
- [ ] The metric view has `data_status`, `data_note` and `days_with_data_issues`.
- [ ] HR Assistant Insights leads with the warning on benchmark questions 1, 4, 5, 6 and 7, and doesn't warn on 2 and 3.
- [ ] You've seen (or screenshotted) both outcomes: the HR Analytics alert and the inline warning to the VP in Slack or Genie.
- [ ] The runbook says what's automatic and what still needs a person.

## Why this matters at work

When leaders ask an AI agent about the business, the agent will answer whether or not the data underneath is whole. The answer arrives fluent and confident, and that's exactly why a gap is dangerous. What you built this month is a pattern your company can adopt for any dataset: reconcile it with an independent source, let the checks open and close incidents themselves, alert the team that owns the numbers, and put the warning into the data so every dashboard, Genie Agent and agent says it before the number. It costs a few tables and a function. It's the difference between "the VP decided on bad data" and "the VP was told, in the same message, that the drop wasn't real".
