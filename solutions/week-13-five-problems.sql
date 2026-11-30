-- Week 13 answer key: the five problems hiding in tema_agent_raw.hr_subagent_events
-- Expected numbers are for Tema at 5,000 people (seed 42), with all logs loaded.

DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

-- 0. The releases, for lining everything up
SELECT released_at, component, version, touches_logging, change_summary
FROM tema_agent_raw.platform_releases
ORDER BY released_at;

-- 1. Schema drift: employee_id empty, the ID moved to requester_employee_id
--    16 Sep 10:00 to 21 Sep 14:00, 2,205 rows, subagent 2.12.0 (fixed by 2.12.1)
SELECT subagent_version,
       min(event_ts) AS first_event, max(event_ts) AS last_event,
       count(*) AS rows_delivered,
       count_if(employee_id IS NULL) AS no_employee_id,
       count_if(requester_employee_id IS NOT NULL) AS has_requester_employee_id
FROM tema_agent_raw.hr_subagent_events
GROUP BY subagent_version
ORDER BY first_event;

SELECT count(*) AS rows_without_employee_id,
       min(event_ts) AS starts, max(event_ts) AS ends
FROM tema_agent_raw.hr_subagent_events
WHERE employee_id IS NULL;                                        -- 2,205

-- 2. Completeness: events routed to HR but never logged
--    2 Oct 16:00 to 9 Oct 18:00, Slack and mobile, about 52% missing, subagent 2.14.0
WITH routed AS (
  SELECT date_trunc('HOUR', event_ts) AS hr, count(*) AS routed
  FROM tema_agent_raw.orchestrator_requests
  WHERE routed_subagent = 'hr'
  GROUP BY ALL
), logged AS (
  SELECT date_trunc('HOUR', event_ts) AS hr, count(DISTINCT request_id) AS logged
  FROM tema_agent_raw.hr_subagent_events
  GROUP BY ALL
)
SELECT CAST(r.hr AS DATE) AS day, sum(r.routed) AS routed, sum(coalesce(l.logged, 0)) AS logged,
       round(sum(coalesce(l.logged, 0)) / sum(r.routed), 2) AS ratio
FROM routed r LEFT JOIN logged l ON l.hr = r.hr
WHERE r.hr BETWEEN '2026-09-28' AND '2026-10-12'
GROUP BY ALL ORDER BY day;

-- Exactly when: the first and last hour in which fewer than 70% were logged
WITH routed AS (
  SELECT date_trunc('HOUR', event_ts) AS hr, count(*) AS routed
  FROM tema_agent_raw.orchestrator_requests WHERE routed_subagent = 'hr' GROUP BY ALL
), logged AS (
  SELECT date_trunc('HOUR', event_ts) AS hr, count(DISTINCT request_id) AS logged
  FROM tema_agent_raw.hr_subagent_events GROUP BY ALL
)
SELECT min(r.hr) AS gap_starts, max(r.hr) AS gap_ends,
       sum(r.routed) AS routed, sum(coalesce(l.logged, 0)) AS logged,
       sum(r.routed) - sum(coalesce(l.logged, 0)) AS missing          -- 2,183 of 3,618 in those hours
FROM routed r LEFT JOIN logged l ON l.hr = r.hr
WHERE r.hr >= '2026-10-02T16:00:00' AND r.hr < '2026-10-09T18:00:00';

-- 3. Value drift: escalated renamed handed_off from 14 Oct 09:00, subagent 2.15.0
SELECT outcome, min(event_ts) AS first_seen, max(event_ts) AS last_seen, count(*) AS rows_delivered
FROM tema_agent_raw.hr_subagent_events
GROUP BY outcome ORDER BY first_seen;                              -- handed_off: 1,191

-- The independent check: every hand-off opens an HR case
SELECT CAST(c.opened_at AS DATE) AS day,
       count(*) AS agent_cases,
       count_if(e.outcome = 'escalated') AS logged_escalated,
       count_if(e.outcome = 'handed_off') AS logged_handed_off
FROM tema_hr_raw.hr_cases c
LEFT JOIN tema_agent_raw.hr_subagent_events e ON e.case_id = c.case_id
WHERE c.source = 'agent_handoff' AND c.opened_at BETWEEN '2026-10-10' AND '2026-10-18'
GROUP BY ALL ORDER BY day;

-- 4. Timeliness: events from 19 Oct 06:00 to 21 Oct 12:00 arrived in a burst, 22 Oct 15:00 to 23 Oct 02:00
SELECT CAST(event_ts AS DATE) AS day,
       count(*) AS rows_delivered,
       count_if(timestampdiff(MINUTE, event_ts, _ingested_at) > 60) AS more_than_1h_late,
       round(percentile(timestampdiff(SECOND, event_ts, _ingested_at), 0.5) / 60, 1) AS median_arrival_minutes,
       max(_ingested_at) AS last_arrival
FROM tema_agent_raw.hr_subagent_events
WHERE event_ts BETWEEN '2026-10-17' AND '2026-10-25'
GROUP BY ALL ORDER BY day;

SELECT count(*) AS late_rows,                                     -- 1,488
       min(event_ts) AS events_from, max(event_ts) AS events_to,
       min(_ingested_at) AS arrived_from, max(_ingested_at) AS arrived_to
FROM tema_agent_raw.hr_subagent_events
WHERE timestampdiff(MINUTE, event_ts, _ingested_at) > 60;

-- 5. Uniqueness: the same event_id sent two or three times, mobile only, 23 Oct 09:00 to 27 Oct 20:00
SELECT channel, min(event_ts) AS first_dup, max(event_ts) AS last_dup,
       count(*) - count(DISTINCT event_id) AS repeated_rows        -- 169
FROM tema_agent_raw.hr_subagent_events
WHERE event_id IN (SELECT event_id FROM tema_agent_raw.hr_subagent_events GROUP BY event_id HAVING count(*) > 1)
GROUP BY channel;

-- What it all did to Gabriel Sharma's weekly numbers (the naive Week 13 fact table)
SELECT week_start, count(*) AS requests
FROM tema_hr_gold.fact_hr_assistant_events
WHERE vp_name = 'Gabriel Sharma' AND week_start BETWEEN '2026-09-07' AND '2026-10-26'
GROUP BY ALL ORDER BY week_start;                                  -- Oct 5: 197, down 55% on September

-- ...and what the orchestrator saw (it never lost a request)
SELECT CAST(date_trunc('WEEK', o.event_ts) AS DATE) AS week_start, count(*) AS routed_to_hr
FROM tema_agent_raw.orchestrator_requests o
JOIN tema_hr_gold.dim_reporting_line r ON r.employee_id = o.employee_id
WHERE o.routed_subagent = 'hr' AND r.vp_name = 'Gabriel Sharma'
  AND o.event_ts >= '2026-09-07' AND o.event_ts < '2026-11-02'
GROUP BY ALL ORDER BY week_start;                                  -- Oct 5: 529, about the same as September
