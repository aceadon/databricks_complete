-- =====================================================================================
-- Tema reference build · Week 13 snapshot · fact_hr_assistant_events as first built
-- labs/week-13, step 4: straight from engineering's raw table with an INNER JOIN to the reporting line.
-- It looks fine and is wrong in three ways the Week 13 profiling uncovers: duplicates count twice,
-- rows with the renamed requester field vanish in the join, and handed_off isn't counted as escalated.
-- 00_build_reference uses this file when through_week = 13. Checkpoint at 5,000 people: 31,784 rows.
-- =====================================================================================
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
