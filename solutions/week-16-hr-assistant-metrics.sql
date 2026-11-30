-- =====================================================================================
-- Tema reference build · Weeks 13 and 16 · hr_assistant_metrics (metric view)
-- Finished state after labs/week-16, step 2: the Week 13 metric view plus a join to the daily data status,
-- so every query can carry data_status and data_note next to the numbers, and Genie can see them.
-- The Week 13 version (no status join) is kept in reference/snapshots/hr_assistant_metrics_week13.sql.
-- Needs tema_hr_quality.hr_assistant_daily_status (Week 15, 05_quality_schema.sql and 06_health_checks.sql).
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

-- Metric view YAML needs full three-part names, so it says {catalog} and replace() fills in tema_catalog.
-- The YAML sits in a "..." SQL string, so it uses single quotes only (write an apostrophe as '').
DECLARE OR REPLACE VARIABLE metric_view_sql STRING;
SET VAR metric_view_sql = 'CREATE OR REPLACE VIEW ' || tema_catalog || '.tema_hr_semantic.hr_assistant_metrics
WITH METRICS LANGUAGE YAML AS $$' || replace("
version: 1.1
comment: 'How Tema employees use the HR subagent of Tema Assist, by org and over time. Built on engineering telemetry, which can have gaps: always read data_status and data_note with the numbers.'
source: {catalog}.tema_hr_gold.fact_hr_assistant_events
joins:
  - name: status
    source: {catalog}.tema_hr_quality.hr_assistant_daily_status
    on: source.event_date = status.status_date
dimensions:
  - name: event_date
    expr: source.event_date
    display_name: Date
  - name: week
    expr: source.week_start
    display_name: Week starting
    comment: 'Monday of the week (UTC).'
  - name: month
    expr: DATE_TRUNC('MONTH', source.event_date)
    display_name: Month
  - name: channel
    expr: source.channel
    display_name: Channel
    synonyms: ['surface', 'app']
  - name: intent
    expr: source.intent
    display_name: Question type
    synonyms: ['topic', 'intent', 'reason']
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
    comment: 'The VP whose organisation the asker sits in (the VP counts in their own org).'
    synonyms: ['my org', 'vice president', 'org']
  - name: svp_name
    expr: source.svp_name
    display_name: SVP org
  - name: data_status
    expr: COALESCE(status.status, 'not checked')
    display_name: Data status
    comment: 'complete, in_progress (today, still arriving), incomplete (open data issue) or known_gap (data permanently missing). Anything but complete means the numbers are too low.'
  - name: data_note
    expr: status.note
    display_name: Data note
    comment: 'Plain-language warning for this date from tema_hr_quality.data_incidents. Show it to the user whenever it is not null.'
measures:
  - name: requests
    display_name: HR requests
    comment: 'Questions the HR subagent handled. Undercounted on any date whose data_status is not complete.'
    synonyms: ['questions', 'usage', 'conversations', 'volume']
    expr: COUNT(1)
  - name: active_users
    display_name: People using it
    synonyms: ['users', 'adopters']
    expr: COUNT(DISTINCT source.employee_id)
  - name: resolution_rate
    display_name: Resolved by the assistant
    comment: 'Share of requests the subagent answered without a person.'
    expr: AVG(CASE WHEN source.is_resolved THEN 1.0 ELSE 0.0 END)
    format:
      type: percentage
  - name: handoff_rate
    display_name: Handed to HR
    comment: 'Share of requests the subagent handed to HR Operations as a case (logged as escalated, later handed_off).'
    synonyms: ['escalation rate']
    expr: AVG(CASE WHEN source.is_escalated THEN 1.0 ELSE 0.0 END)
    format:
      type: percentage
  - name: thumbs_up_rate
    display_name: Thumbs up
    comment: 'Share of rated answers rated thumbs up.'
    synonyms: ['csat', 'satisfaction']
    expr: AVG(CASE source.csat WHEN 1 THEN 1.0 WHEN -1 THEN 0.0 END)
    format:
      type: percentage
  - name: median_latency_seconds
    display_name: Median answer time (s)
    expr: MEDIAN(source.latency_ms) / 1000.0
  - name: days_with_data_issues
    display_name: Days with data issues
    comment: 'Days in the selection whose data is not complete. Anything above 0 means read data_note before using the numbers.'
    expr: COUNT(DISTINCT CASE WHEN COALESCE(status.status, 'not checked') <> 'complete' THEN source.event_date END)
", '{catalog}', tema_catalog) || '$$';
EXECUTE IMMEDIATE metric_view_sql;

-- Try it: the VP question from Week 13, now with the data status alongside.
SELECT week, MEASURE(requests), MEASURE(active_users), MEASURE(days_with_data_issues)
FROM tema_hr_semantic.hr_assistant_metrics
WHERE vp_name = 'Gabriel Sharma' AND week BETWEEN '2026-09-07' AND '2026-10-12'
GROUP BY ALL ORDER BY week;
