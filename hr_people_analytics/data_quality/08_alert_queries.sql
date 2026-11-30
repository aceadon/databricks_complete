-- =====================================================================================
-- Tema reference build · Week 15 · the queries behind the SQL alerts
-- Finished state of labs/week-15, step 8. Each query is saved as its own query and turned into an alert
-- (Alerts > Create alert) that runs on a schedule and notifies the HR Analytics team by email and Slack.
-- Alert settings for each are in the comment above it. Templates are in labs/week-15, step 8.
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

-- ALERT 1 · "HR data incident opened or changed"
--   Schedule: every hour, a few minutes after the health check job.
--   Condition: first value of incidents_changed > 0.   Empty result state: OK.   Notify on OK: off.
--   Notify: hr-analytics@ (email) and #hr-analytics-data-alerts (Slack destination).
--   Wall-clock window: changed_at is set by the checks when an incident opens, grows, closes or becomes a known gap.
--   Columns are kept few and short: Slack shows {{QUERY_RESULT_ROWS}} as raw JSON (tested Nov 2026).
--   The full detail is one click away in data_incidents (analyst_detail, owner, downstream_assets).
SELECT count(*) OVER ()                                    AS incidents_changed,
       CASE WHEN user_facing THEN 'USERS SEE A WARNING' ELSE 'handled by the pipeline' END AS impact,
       concat(upper(severity), ', ', status)               AS severity_status,
       concat(date_format(affected_start, 'MMM d'), ' to ', date_format(affected_end, 'MMM d')) AS dates,
       likely_cause,
       coalesce(user_message, analyst_detail)              AS what_users_see
FROM tema_hr_quality.data_incidents
WHERE changed_at >= current_timestamp() - INTERVAL 65 MINUTES
ORDER BY user_facing DESC, CASE severity WHEN 'high' THEN 1 WHEN 'medium' THEN 2 ELSE 3 END;

-- ALERT 2 · "HR assistant telemetry stopped arriving"
--   A second, simpler net that doesn't depend on the incident logic: it fires straight from the freshness check.
--   Schedule: every hour.   Condition: first value of failing_runs > 0.
SELECT count(*) AS failing_runs, max(detail) AS detail
FROM tema_hr_quality.check_results
WHERE dataset = 'hr_assistant' AND check_type = 'freshness' AND status = 'fail'
  AND run_at = (SELECT max(run_at) FROM tema_hr_quality.check_results WHERE dataset = 'hr_assistant');

-- ALERT 3 · "Daily HR data health digest" (optional)
--   Schedule: weekdays 08:00 in your time zone.   Condition: first value of open_issues >= 0 (always sends).
--   A short morning summary so the team sees known gaps even when nothing changed overnight.
SELECT (SELECT count(*) FROM tema_hr_quality.open_data_issues) AS open_issues,
       dataset, status, severity, affected_start, affected_end, user_message
FROM tema_hr_quality.open_data_issues
ORDER BY affected_start;
