-- =====================================================================================
-- Tema reference build · Week 15 · the data health schema
-- Finished state of labs/week-15, step 3. Adds the tables that every check writes to and every guardrail
-- reads from to tema_hr_quality (created in Week 14 by 04_contract_and_lineage.sql, with accepted_values and
-- contract_columns). Run once; 06_health_checks.sql fills them.
--
--   check_results        one row per check, per slice, per date, per run (history kept, so you can see when you'd have known)
--   data_incidents       one row per data problem: affected dates, status, a plain-language message for users,
--                        and detail for the HR Analytics team. Opened, updated and closed by the checks, not by hand.
--   daily_data_status    one row per dataset per date: complete, in_progress, incomplete or known_gap, with the note to show
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

CREATE OR REPLACE TABLE tema_hr_quality.check_results (
  run_at          TIMESTAMP COMMENT 'The as-of time of the run: what had arrived by then. Data clock, not wall clock.',
  dataset         STRING    COMMENT 'Dataset checked, for example hr_assistant.',
  check_type      STRING    COMMENT 'completeness, reconciliation, freshness, duplicates, schema_drift or unknown_values.',
  check_name      STRING    COMMENT 'Readable name of the check.',
  slice           STRING    COMMENT 'all, or a slice such as channel=slack.',
  window_date     DATE      COMMENT 'Event date the result is about (freshness: the run date).',
  observed        DOUBLE    COMMENT 'What the data shows.',
  expected        DOUBLE    COMMENT 'What it should show.',
  ratio           DOUBLE    COMMENT 'observed / expected where that makes sense.',
  status          STRING    COMMENT 'pass, warn, fail or skipped.',
  raises_incident BOOLEAN   COMMENT 'True when this result should open or extend a data incident.',
  user_facing     BOOLEAN   COMMENT 'True when the problem changes numbers users see (false when the pipeline already corrects it).',
  affected_from   TIMESTAMP COMMENT 'Freshness only: the last arrival before the delay.',
  detail          STRING    COMMENT 'One line for the HR Analytics team.'
) COMMENT 'Every data health check result, kept for every run.';

CREATE OR REPLACE TABLE tema_hr_quality.data_incidents (
  incident_id       STRING    COMMENT 'dataset-check_type-first affected date.',
  dataset           STRING    COMMENT 'Dataset affected, for example hr_assistant.',
  check_type        STRING    COMMENT 'The check that found it.',
  severity          STRING    COMMENT 'high, medium or low.',
  status            STRING    COMMENT 'open (being fixed or still arriving), known_gap (permanently missing) or resolved.',
  user_facing       BOOLEAN   COMMENT 'True when users must be warned: dashboards, Genie and agents show user_message.',
  affected_start    DATE      COMMENT 'First event date affected.',
  affected_end      DATE      COMMENT 'Last event date affected (so far).',
  observed_requests BIGINT    COMMENT 'Completeness: HR requests in the telemetry over the affected dates.',
  expected_requests BIGINT    COMMENT 'Completeness: HR requests the orchestrator saw over the affected dates.',
  missing_share     DOUBLE    COMMENT 'Completeness: share of HR requests missing from the telemetry.',
  detected_as_of    TIMESTAMP COMMENT 'Data clock: the first check run that saw it.',
  last_seen_as_of   TIMESTAMP COMMENT 'Data clock: the latest run that still saw it.',
  resolved_as_of    TIMESTAMP COMMENT 'Data clock: the run that closed it.',
  likely_cause      STRING    COMMENT 'The upstream release that most likely caused it, from tema_agent_raw.platform_releases.',
  user_message      STRING    COMMENT 'Plain-language warning for anyone using the data. Written by the checks.',
  analyst_detail    STRING    COMMENT 'Detail for the HR Analytics team: evidence, channels, counts.',
  downstream_assets STRING    COMMENT 'Tables, views and dashboards that read the affected data (from lineage).',
  owner             STRING    COMMENT 'Team that fixes the source.',
  changed_at        TIMESTAMP COMMENT 'Wall clock: when this row last changed in a way worth an alert.'
) COMMENT 'Data incidents for HR datasets, opened, updated and closed by the health checks. The source of truth for every data warning.';

CREATE OR REPLACE TABLE tema_hr_quality.daily_data_status (
  dataset       STRING    COMMENT 'Dataset, for example hr_assistant.',
  status_date   DATE      COMMENT 'Event date.',
  status        STRING    COMMENT 'complete, in_progress, incomplete or known_gap.',
  note          STRING    COMMENT 'What to tell a user about this date. NULL when complete.',
  incident_ids  STRING    COMMENT 'Incidents behind the status.',
  checked_as_of TIMESTAMP COMMENT 'Data clock of the run that wrote this row.'
) COMMENT 'One row per dataset per date with its data status. Rebuilt by every health check run.';

CREATE OR REPLACE VIEW tema_hr_quality.hr_assistant_daily_status
COMMENT 'Data status of the HR assistant data, one row per date. Joined into tema_hr_semantic.hr_assistant_metrics.'
AS SELECT status_date, status, note, incident_ids, checked_as_of
FROM tema_hr_quality.daily_data_status WHERE dataset = 'hr_assistant';
