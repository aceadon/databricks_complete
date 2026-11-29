-- =====================================================================================
-- Tema reference build · Week 14 · silver without a pipeline (fallback)
-- The same rules as hr_assistant_pipeline.sql, as plain tables you can build from the SQL editor.
-- Use it if your workspace can't run Lakeflow pipelines; the reference build uses it too.
-- What you lose: expectations, their metrics in the event log, and incremental refresh.
-- The "expectation report" at the end gives you the same counts by hand.
-- Checkpoint at 5,000 people: hr_assistant_events 33,820 · orchestrator_hr_requests 36,003 · quarantine 0 ·
-- hr_telemetry_daily_completeness 117 days, 8 of them below 95% (2 to 9 Oct)
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);
CREATE SCHEMA IF NOT EXISTS tema_hr_agent
  COMMENT 'SYNTHETIC DATA. Tema Assist logs cleaned for HR use: bronze, silver and quarantine. Built by the HR assistant pipeline (Week 14).';

CREATE OR REPLACE TABLE tema_hr_agent.hr_assistant_events
COMMENT 'SYNTHETIC DATA. Cleaned Tema Assist HR subagent events: deduplicated on event_id, requester and outcome names made consistent across releases. One row per HR request the subagent handled. Does NOT fill gaps: check tema_hr_quality for known missing data.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT event_id, request_id,
       COALESCE(employee_id, requester_employee_id) AS employee_id,
       employee_id IS NULL AND requester_employee_id IS NOT NULL AS used_renamed_requester_field,
       event_ts, CAST(event_ts AS DATE) AS event_date, channel, intent, tool_calls, latency_ms,
       CASE outcome WHEN 'handed_off' THEN 'escalated' ELSE outcome END AS outcome,
       outcome AS outcome_as_logged,
       case_id, csat, subagent_version, _ingested_at
FROM tema_agent_raw.hr_subagent_events
WHERE COALESCE(employee_id, requester_employee_id) IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY event_id ORDER BY _ingested_at) = 1;

CREATE OR REPLACE TABLE tema_hr_agent.orchestrator_hr_requests
COMMENT 'SYNTHETIC DATA. Every Tema Assist request the orchestrator routed to the HR subagent, deduplicated. The reference count for HR telemetry completeness.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT request_id, session_id, employee_id, event_ts, CAST(event_ts AS DATE) AS event_date, channel, _ingested_at
FROM tema_agent_raw.orchestrator_requests
WHERE routed_subagent = 'hr'
QUALIFY ROW_NUMBER() OVER (PARTITION BY request_id ORDER BY _ingested_at) = 1;

CREATE OR REPLACE TABLE tema_hr_agent.hr_telemetry_daily_completeness
COMMENT 'SYNTHETIC DATA. Per day: HR requests the orchestrator routed vs HR subagent events logged. A ratio well below 1 means telemetry is missing.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT o.event_date, o.routed_requests, coalesce(h.logged_events, 0) AS logged_events,
       round(coalesce(h.logged_events, 0) / o.routed_requests, 3) AS ratio
FROM (SELECT event_date, count(*) AS routed_requests FROM tema_hr_agent.orchestrator_hr_requests GROUP BY ALL) o
LEFT JOIN (SELECT event_date, count(*) AS logged_events FROM tema_hr_agent.hr_assistant_events GROUP BY ALL) h
  ON h.event_date = o.event_date;

CREATE OR REPLACE TABLE tema_hr_agent.hr_assistant_events_quarantine
COMMENT 'SYNTHETIC DATA. HR subagent events that fail a silver rule (no requester, unknown outcome, impossible latency), with the reason.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT *,
       CASE WHEN COALESCE(employee_id, requester_employee_id) IS NULL THEN 'no requester'
            WHEN outcome NOT IN ('resolved', 'escalated', 'abandoned', 'error', 'handed_off') THEN 'unknown outcome'
            ELSE 'latency out of range' END AS quarantine_reason
FROM tema_agent_raw.hr_subagent_events
WHERE COALESCE(employee_id, requester_employee_id) IS NULL
   OR outcome NOT IN ('resolved', 'escalated', 'abandoned', 'error', 'handed_off')
   OR latency_ms NOT BETWEEN 0 AND 120000;

-- Expectation report by hand: what the pipeline's warn expectations on bronze would count.
SELECT count(*)                                                        AS rows_delivered,
       count_if(employee_id IS NULL)                                   AS failed_employee_id_present,
       count_if(outcome NOT IN ('resolved', 'escalated', 'abandoned', 'error')) AS failed_known_outcome,
       count_if(_ingested_at > event_ts + INTERVAL 1 HOUR)             AS failed_arrived_within_1h,
       count(*) - count(DISTINCT event_id)                             AS duplicate_rows
FROM tema_agent_raw.hr_subagent_events;

-- The aggregate expectation by hand: days where the telemetry has less than 95% of what the orchestrator routed.
SELECT * FROM tema_hr_agent.hr_telemetry_daily_completeness WHERE logged_events < 0.95 * routed_requests ORDER BY event_date;
