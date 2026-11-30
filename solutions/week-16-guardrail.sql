-- =====================================================================================
-- Tema reference build · Week 16 · the guardrail: one place every consumer asks "can I trust this?"
-- Finished state of labs/week-16, steps 1 to 3.
--
--   data_caveat(dataset, from, to)       a sentence to show with any answer about those dates, or NULL if the data is fine
--   hr_assistant_usage(vp, from, to)     a trusted Genie function: weekly HR assistant use for a VP's org, warning included
--   open_data_issues                     every warning users should see right now, for dashboards and Genie
--
-- Dates are STRING parameters ('2026-10-05'): Genie can't add a function with DATE parameters as a trusted asset.
-- Genie (instructions and trusted assets), dashboards, Tema Assist's own agents and any BI tool all read the same
-- function and the same table, which the health checks keep up to date. Nobody has to remember to post a warning.
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

CREATE OR REPLACE FUNCTION tema_hr_quality.data_caveat(dataset_name STRING COMMENT 'Dataset, for example hr_assistant',
                                            from_date STRING COMMENT 'First date, yyyy-MM-dd',
                                            to_date STRING COMMENT 'Last date, yyyy-MM-dd')
RETURNS STRING
COMMENT 'Returns a plain-language data warning for a dataset and date range (for example data_caveat(\'hr_assistant\', \'2026-10-05\', \'2026-10-11\')), or NULL when every date is complete. Show the text to the user before any numbers for those dates.'
RETURN (
  SELECT CASE WHEN count_if(status <> 'complete') = 0 THEN NULL
              ELSE concat('Data warning: ', CAST(count_if(status <> 'complete') AS STRING), ' of ', CAST(count(*) AS STRING),
                          ' days in this range have incomplete data. ',
                          concat_ws(' ', array_distinct(collect_list(note)))) END
  FROM tema_hr_quality.daily_data_status
  WHERE dataset = dataset_name AND status_date BETWEEN CAST(from_date AS DATE) AND CAST(to_date AS DATE)
);

CREATE OR REPLACE VIEW tema_hr_quality.open_data_issues
COMMENT 'Data warnings users should see right now: one row per open or permanent data problem in an HR dataset. Empty means no known issues.'
AS
SELECT dataset, incident_id, status, severity, affected_start, affected_end, user_message, detected_as_of
FROM tema_hr_quality.data_incidents
WHERE user_facing AND status IN ('open', 'known_gap');

CREATE OR REPLACE FUNCTION tema_hr_quality.hr_assistant_usage(vp STRING COMMENT 'The VP\'s full name, for example Gabriel Sharma',
                                                   from_date STRING COMMENT 'First date, yyyy-MM-dd',
                                                   to_date STRING COMMENT 'Last date, yyyy-MM-dd')
RETURNS TABLE (week_start DATE, requests BIGINT, requests_routed_to_hr BIGINT, active_users BIGINT,
               resolution_rate DOUBLE, handoff_rate DOUBLE, data_status STRING, data_warning STRING)
COMMENT 'Weekly HR assistant (Tema Assist HR subagent) usage for one VP\'s organisation, with the data status and any warning for each week. requests comes from the HR subagent telemetry; requests_routed_to_hr is the orchestrator\'s independent count, the better volume figure when data_status is not complete. Use for questions like "how much is my org using the HR assistant?". vp is the VP\'s full name, for example \'Gabriel Sharma\'.'
RETURN
  WITH weeks AS (
    SELECT week_start, count(*) AS requests, count(DISTINCT employee_id) AS active_users,
           avg(CASE WHEN is_resolved THEN 1.0 ELSE 0.0 END) AS resolution_rate,
           avg(CASE WHEN is_escalated THEN 1.0 ELSE 0.0 END) AS handoff_rate
    FROM tema_hr_gold.fact_hr_assistant_events
    WHERE vp_name = vp AND event_date BETWEEN CAST(from_date AS DATE) AND CAST(to_date AS DATE)
    GROUP BY week_start
  ),
  routed AS (
    SELECT CAST(date_trunc('WEEK', o.event_date) AS DATE) AS week_start, count(*) AS requests_routed_to_hr
    FROM tema_hr_agent.orchestrator_hr_requests o
    JOIN tema_hr_gold.dim_reporting_line r ON r.employee_id = o.employee_id
    WHERE r.vp_name = vp AND o.event_date BETWEEN CAST(from_date AS DATE) AND CAST(to_date AS DATE)
    GROUP BY ALL
  )
  SELECT w.week_start, w.requests, o.requests_routed_to_hr, w.active_users, w.resolution_rate, w.handoff_rate,
         CASE WHEN count_if(s.status = 'known_gap') > 0 THEN 'known_gap' WHEN count_if(s.status = 'incomplete') > 0 THEN 'incomplete'
              WHEN count_if(s.status = 'in_progress') > 0 THEN 'in_progress' ELSE 'complete' END,
         CASE WHEN count_if(s.status <> 'complete') > 0
              THEN concat_ws(' ', array_distinct(collect_list(s.note))) END
  FROM weeks w
  LEFT JOIN routed o ON o.week_start = w.week_start
  JOIN tema_hr_quality.daily_data_status s
    ON s.dataset = 'hr_assistant' AND s.status_date BETWEEN w.week_start AND date_add(w.week_start, 6)
   AND s.status_date BETWEEN CAST(from_date AS DATE) AND CAST(to_date AS DATE)
  GROUP BY ALL;

-- Try them
SELECT tema_hr_quality.data_caveat('hr_assistant', '2026-10-05', '2026-10-11') AS warning;
SELECT tema_hr_quality.data_caveat('hr_assistant', '2026-09-07', '2026-09-13') AS warning;   -- NULL: nothing to say
SELECT * FROM tema_hr_quality.hr_assistant_usage('Gabriel Sharma', '2026-09-07', '2026-10-18') ORDER BY week_start;
