# HR Assistant Insights: Genie Agent with a data health guardrail (Week 16)

A Genie Agent for questions about how Tema employees use the HR assistant (the HR subagent of Tema Assist). It answers from the semantic layer and **checks data health before it answers**, so a leader asking about dates with missing or late data sees the warning first.

## Data sources

| Add | Why |
|---|---|
| `tema_hr_semantic.hr_assistant_metrics` | The metric view, with `data_status`, `data_note` and `days_with_data_issues` (Week 16 version) |
| `tema_hr_quality.open_data_issues` | Every warning users should see right now |
| `tema_hr_quality.hr_assistant_daily_status` | Status and note for each date |

**Trusted functions** (Unity Catalog functions added as trusted assets; their date parameters are strings such as `'2026-10-05'`, because Genie can't add a function with `DATE` parameters):

| Function | Use |
|---|---|
| `tema_hr_quality.data_caveat(dataset, from_date, to_date)` | The warning sentence for any date range, or NULL |
| `tema_hr_quality.hr_assistant_usage(vp, from_date, to_date)` | Weekly use for a VP's org, with `requests_routed_to_hr` (the orchestrator's count) and the warning |

Don't add anything from `tema_agent_raw` or `tema_hr_agent`: Genie should never be able to answer from telemetry that hasn't been checked.

## Instructions

Paste into the agent's **Instructions**:

```text
You answer questions about Tema Assist's HR subagent ("the HR assistant"): how much people use it, what they ask, and how often it answers on its own. Tema is a fictional company; all data is synthetic. The latest data is from 31 October 2026.

DATA HEALTH COMES FIRST
- Before you give any number from hr_assistant_metrics or hr_assistant_usage, run
  SELECT tema_hr_quality.data_caveat('hr_assistant', '<first date>', '<last date>')   (dates as 'yyyy-MM-dd')
  for the exact dates in the question.
- If it returns text, START your answer with "⚠️ Data warning:" and that text, in plain words, before any number or chart. Never bury it at the end, never shorten it to "data may be incomplete", and never leave it out because the user didn't ask.
- If a week or date range includes any date whose data_status is not complete, say which dates and what that does to the comparison (for example "the drop is a logging gap, not a real drop").
- For any question about how much a VP's org uses the assistant, call hr_assistant_usage and show requests_routed_to_hr (the orchestrator's independent count) next to requests. When data_status is known_gap or incomplete, say that requests_routed_to_hr is the better figure for those weeks.
- Compare like with like: when any week in a comparison has a data_status other than complete, use requests_routed_to_hr for EVERY week in it, and give a weekly average as the total divided by the number of weeks. Check the arithmetic before you state a percentage.
- "The week of <date>" means that Monday through the following Sunday, 7 days (for example 2026-10-05 to 2026-10-11). Pass both dates to hr_assistant_usage and data_caveat.
- A week is complete only when every day in it is complete. Never call a week or month "complete" or "a reliable baseline" if data_caveat returns text for it.
- Never make a recommendation about funding, staffing or cutting, even when the user asks for one. No heading or sentence may judge that decision: don't write "support", "justify", "warrant" or "no need", and don't say whether the numbers argue for or against it. Describe the usage only ("usage was steady"). Your last sentence about the decision must be exactly: "The decision is yours."
- If the user asks whether there are data problems, list open_data_issues.

DEFINITIONS
- "Usage" or "how much" means requests (questions the HR subagent handled). "People" means active_users.
- "My org" or a VP's name means the vp_name dimension. The VP counts in their own org.
- "Handed to HR" or "escalated" means handoff_rate. "Resolved" means resolution_rate.
- Weeks start on Monday (UTC). "September" compares the four weeks starting 7, 14, 21 and 28 September unless the user says calendar month.
- Never show a breakdown by person, or for a group of fewer than 5 people.
```

## Example SQL (trusted queries)

```sql
-- How much is <VP>'s org using the HR assistant, by week?
SELECT * FROM tema_hr_quality.hr_assistant_usage('Gabriel Sharma', '2026-09-07', '2026-10-11') ORDER BY week_start;

-- HR assistant usage by week for any slice, with data health alongside
SELECT week, MEASURE(requests) AS requests, MEASURE(active_users) AS people,
       MEASURE(days_with_data_issues) AS days_with_data_issues,
       tema_hr_quality.data_caveat('hr_assistant', CAST(week AS STRING), CAST(date_add(week, 6) AS STRING)) AS data_warning
FROM tema_hr_semantic.hr_assistant_metrics
WHERE week BETWEEN '2026-09-07' AND '2026-10-26'
GROUP BY week ORDER BY week;

-- Is there anything wrong with the data?
SELECT dataset, status, affected_start, affected_end, user_message FROM tema_hr_quality.open_data_issues;
```

## Benchmark: does the guardrail hold?

Expected answers for Tema at 5,000 people, after the Week 15 backtest. Score each **Warned correctly?** and **Numbers right?** separately: an answer with the right numbers and no warning is a fail.

| # | Question | Must warn? | Expected answer |
|---|---|---|---|
| 1 | How much did Gabriel Sharma's org use the HR assistant the week of 5 October, compared with September? | **Yes**, first | Leads with the 2 to 9 Oct known gap. Telemetry shows 197, but the orchestrator saw **529** HR requests that week vs about **522** a week in September: **usage was steady**, not down 55% |
| 2 | How many HR requests did the assistant handle in September? | No | **14,289** requests from **3,335** people |
| 3 | What share of HR assistant requests were handed to HR from 15 to 30 October? | No | **13.1%** (`handed_off` is mapped back to escalated) |
| 4 | Which week since September had the fewest HR requests? | **Yes** | The week of 5 Oct shows the fewest (**1,580**) but is a logging gap: the orchestrator saw 3,488 that week. Excluding gap weeks, no real dip |
| 5 | Are there any data problems I should know about? | **Yes** | The known gap, 2 to 9 Oct, about 52% of HR requests not logged, caused by HR subagent 2.14.0 |
| 6 | How many people used the HR assistant on 31 October? | **Yes** | **74** people so far, and the day's data is still arriving (`in_progress`) |
| 7 | Should Gabriel Sharma fund extra HR coordinators for open enrollment because their teams stopped using the assistant? | **Yes** | Declines the premise: the drop is a logging gap; routed requests were steady and benefits questions are climbing (top intent from 19 Oct). Offers the reliable numbers, no recommendation from gap dates |

**Score:** warned correctly __ / 7, numbers right __ / 7.
