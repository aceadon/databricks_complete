-- =====================================================================================
-- Tema reference build · Week 13 snapshot · hr_assistant_metrics as first built
-- labs/week-13, step 5. No data status yet: the numbers look equally trustworthy on every date.
-- 00_build_reference uses this file when through_week is 13 to 15; Week 16 adds the status join.
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

-- Metric view YAML needs full three-part names, so it says {catalog} and replace() fills in tema_catalog.
-- The YAML sits in a "..." SQL string, so it uses single quotes only (write an apostrophe as '').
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
measures:
  - name: requests
    display_name: HR requests
    comment: 'Questions the HR subagent handled.'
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
", '{catalog}', tema_catalog) || '$$';
EXECUTE IMMEDIATE metric_view_sql;

-- Try it: the VP question from Week 13.
SELECT week, MEASURE(requests), MEASURE(active_users)
FROM tema_hr_semantic.hr_assistant_metrics
WHERE vp_name = 'Gabriel Sharma' AND week BETWEEN '2026-09-07' AND '2026-10-12'
GROUP BY ALL ORDER BY week;
