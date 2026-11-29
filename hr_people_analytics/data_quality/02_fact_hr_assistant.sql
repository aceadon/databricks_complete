-- =====================================================================================
-- Tema reference build · Week 14 · fact_hr_assistant_events (gold)
-- Finished state after labs/week-14, step 6: built on the cleaned silver table, LEFT JOIN to the reporting
-- line so a person HR doesn't recognise is still counted (as 'Unknown') instead of silently dropped.
-- The Week 13 version (straight from raw, INNER JOIN) is kept in reference/snapshots/fact_hr_assistant_week13.sql.
-- Checkpoint at 5,000 people: 33,820 rows (Week 13 version: 31,784).
-- =====================================================================================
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
