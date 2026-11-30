-- =====================================================================================
-- Tema reference build · Week 14 · the HR assistant pipeline (Lakeflow Spark Declarative Pipelines)
-- Finished state of labs/week-14, steps 2 to 5.
--
-- This file is a pipeline source file, not something to run in the SQL editor. Create an ETL pipeline
-- (Jobs & Pipelines > Create > ETL pipeline), set its default catalog to your tema_catalog and its default
-- schema to tema_hr_agent, add this file as the source, and run it. Rerun with "Full refresh" after you
-- regenerate the logs with mode = overwrite (a stream can't follow a table that was replaced).
--
-- Layers:  tema_agent_raw (engineering's tables)  ->  bronze (as delivered, watched)  ->  silver (cleaned)
--          ->  quarantine (rows silver refused, for review)  +  a daily completeness check
-- The fallback for workspaces without pipelines is silver_without_pipeline.sql (same rules, plain tables).
-- =====================================================================================

-- BRONZE: a streaming copy of what engineering delivered, with warn-only expectations.
-- Warn (the default) keeps every row and counts the failures, so bronze is a faithful record.
CREATE OR REFRESH STREAMING TABLE hr_subagent_events_bronze (
  CONSTRAINT event_id_present   EXPECT (event_id IS NOT NULL) ON VIOLATION FAIL UPDATE,
  CONSTRAINT employee_id_present EXPECT (employee_id IS NOT NULL),
  CONSTRAINT known_outcome      EXPECT (outcome IN ('resolved', 'escalated', 'abandoned', 'error')),
  CONSTRAINT known_channel      EXPECT (channel IN ('slack', 'web', 'mobile')),
  CONSTRAINT arrived_after_event EXPECT (_ingested_at >= event_ts),
  CONSTRAINT arrived_within_1h  EXPECT (_ingested_at <= event_ts + INTERVAL 1 HOUR)
)
COMMENT 'SYNTHETIC DATA. Tema Assist HR subagent telemetry exactly as delivered by AI Platform, with warn-only quality expectations.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS SELECT * FROM STREAM(tema_agent_raw.hr_subagent_events);

CREATE OR REFRESH STREAMING TABLE orchestrator_requests_bronze (
  CONSTRAINT request_id_present EXPECT (request_id IS NOT NULL) ON VIOLATION FAIL UPDATE
)
COMMENT 'SYNTHETIC DATA. Tema Assist orchestrator log as delivered. Used as the independent count of HR requests.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS SELECT * FROM STREAM(tema_agent_raw.orchestrator_requests);

-- SILVER: one row per HR subagent event, fixed for the upstream changes we know about.
--   * duplicates (mobile retries, Oct 23-27): keep the first arrival of each event_id
--   * renamed requester field (Sep 16-21): employee_id falls back to requester_employee_id
--   * renamed outcome (from Oct 14): handed_off means escalated
-- DROP ROW removes what we still can't use (no requester at all) and the pipeline counts it.
CREATE OR REFRESH MATERIALIZED VIEW hr_assistant_events (
  CONSTRAINT has_requester   EXPECT (employee_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT known_outcome   EXPECT (outcome IN ('resolved', 'escalated', 'abandoned', 'error')),
  CONSTRAINT valid_latency   EXPECT (latency_ms BETWEEN 0 AND 120000),
  CONSTRAINT valid_csat      EXPECT (csat IS NULL OR csat IN (-1, 1))
)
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
FROM hr_subagent_events_bronze
QUALIFY ROW_NUMBER() OVER (PARTITION BY event_id ORDER BY _ingested_at) = 1;

CREATE OR REFRESH MATERIALIZED VIEW orchestrator_hr_requests
COMMENT 'SYNTHETIC DATA. Every Tema Assist request the orchestrator routed to the HR subagent, deduplicated. The reference count for HR telemetry completeness.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT request_id, session_id, employee_id, event_ts, CAST(event_ts AS DATE) AS event_date, channel, _ingested_at
FROM orchestrator_requests_bronze
WHERE routed_subagent = 'hr'
QUALIFY ROW_NUMBER() OVER (PARTITION BY request_id ORDER BY _ingested_at) = 1;

-- COMPLETENESS (an expectation on an aggregate): one row per day comparing the telemetry with the orchestrator.
-- Row rules can't see rows that never arrived; a rule on a daily count can. Warn only: a pipeline is the wrong
-- place to stop the data, but the failed days show up in the pipeline's data quality metrics.
CREATE OR REFRESH MATERIALIZED VIEW hr_telemetry_daily_completeness (
  CONSTRAINT telemetry_complete EXPECT (logged_events >= 0.95 * routed_requests)
)
COMMENT 'SYNTHETIC DATA. Per day: HR requests the orchestrator routed vs HR subagent events logged. A ratio well below 1 means telemetry is missing.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT o.event_date, o.routed_requests, coalesce(h.logged_events, 0) AS logged_events,
       round(coalesce(h.logged_events, 0) / o.routed_requests, 3) AS ratio
FROM (SELECT event_date, count(*) AS routed_requests FROM orchestrator_hr_requests GROUP BY ALL) o
LEFT JOIN (SELECT event_date, count(*) AS logged_events FROM hr_assistant_events GROUP BY ALL) h
  ON h.event_date = o.event_date;

-- QUARANTINE: the rows silver would refuse, kept for review instead of silently disappearing.
CREATE OR REFRESH MATERIALIZED VIEW hr_assistant_events_quarantine
COMMENT 'SYNTHETIC DATA. HR subagent events that fail a silver rule (no requester, unknown outcome, impossible latency), with the reason.'
TBLPROPERTIES ('synthetic_data' = 'true')
AS
SELECT *,
       CASE WHEN COALESCE(employee_id, requester_employee_id) IS NULL THEN 'no requester'
            WHEN outcome NOT IN ('resolved', 'escalated', 'abandoned', 'error', 'handed_off') THEN 'unknown outcome'
            ELSE 'latency out of range' END AS quarantine_reason
FROM hr_subagent_events_bronze
WHERE COALESCE(employee_id, requester_employee_id) IS NULL
   OR outcome NOT IN ('resolved', 'escalated', 'abandoned', 'error', 'handed_off')
   OR latency_ms NOT BETWEEN 0 AND 120000;
