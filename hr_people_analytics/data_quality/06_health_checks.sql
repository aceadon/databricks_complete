-- =====================================================================================
-- Tema reference build · Week 15 · HR assistant health checks
-- Finished state of labs/week-15, steps 4 to 7. Run it as a scheduled job (hourly is plenty).
-- Each run: checks what had arrived by check_as_of, writes check_results, opens, extends and closes
-- data_incidents, and rebuilds daily_data_status. Nobody has to be awake for any of it.
--
-- check_as_of is the data clock: by default the latest arrival in the orchestrator log ("now", as far as the
-- data knows). 07_backtest_health_checks.py sets it to past times instead, to replay Sep and Oct 2026.
--
-- Checks (all on engineering's raw tables, because that's where an upstream change shows first):
--   completeness    HR telemetry vs the orchestrator's count of requests it routed to HR   (user-facing)
--   reconciliation  hand-offs in the telemetry vs agent hand-off cases in the HR case system (evidence)
--   freshness       HR requests are being routed but no HR telemetry is arriving              (user-facing)
--   duplicates      repeated event_id                                                         (silver fixes it)
--   schema_drift    rows with employee_id empty because the requester field was renamed       (silver fixes it)
--   unknown_values  outcome or channel values not in accepted_values                          (silver can't map them)
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

DECLARE OR REPLACE VARIABLE lookback_days INT DEFAULT 7;      -- re-check this many past days each run (late data fills in)
DECLARE OR REPLACE VARIABLE check_as_of TIMESTAMP;
SET VAR check_as_of = (SELECT max(_ingested_at) FROM tema_agent_raw.orchestrator_requests);

-- A rerun at the same as-of time replaces that run's results.
DELETE FROM tema_hr_quality.check_results WHERE run_at = check_as_of AND dataset = 'hr_assistant';

-- 1. Completeness: did the telemetry log every request the orchestrator routed to HR? Full days only.
INSERT INTO tema_hr_quality.check_results
WITH orch AS (
  SELECT CAST(event_ts AS DATE) AS d, channel, count(DISTINCT request_id) AS n
  FROM tema_agent_raw.orchestrator_requests
  WHERE routed_subagent = 'hr' AND _ingested_at <= check_as_of
    AND CAST(event_ts AS DATE) BETWEEN date_sub(CAST(check_as_of AS DATE), lookback_days)
                                   AND CAST(check_as_of - INTERVAL 25 HOURS AS DATE)
  GROUP BY ALL
),
hr AS (
  SELECT CAST(event_ts AS DATE) AS d, channel, count(DISTINCT event_id) AS n
  FROM tema_agent_raw.hr_subagent_events
  WHERE _ingested_at <= check_as_of
    AND CAST(event_ts AS DATE) BETWEEN date_sub(CAST(check_as_of AS DATE), lookback_days)
                                   AND CAST(check_as_of - INTERVAL 25 HOURS AS DATE)
  GROUP BY ALL
),
by_slice AS (
  SELECT o.d, concat('channel=', o.channel) AS slice, coalesce(h.n, 0) AS observed, o.n AS expected
  FROM orch o LEFT JOIN hr h ON h.d = o.d AND h.channel = o.channel
  UNION ALL
  SELECT o.d, 'all', coalesce(sum(h.n), 0), sum(o.n)
  FROM orch o LEFT JOIN hr h ON h.d = o.d AND h.channel = o.channel
  GROUP BY o.d
)
SELECT check_as_of, 'hr_assistant', 'completeness', 'HR telemetry vs orchestrator', slice, d,
       observed, expected, observed / expected,
       CASE WHEN observed / expected < 0.95 THEN 'fail' WHEN observed / expected < 0.99 THEN 'warn' ELSE 'pass' END,
       slice = 'all' AND observed / expected < 0.95, true, CAST(NULL AS TIMESTAMP),
       format_string('%d of %d HR requests logged (%.1f%%)', CAST(observed AS BIGINT), CAST(expected AS BIGINT), 100 * observed / expected)
FROM by_slice;

-- 2. Reconciliation: every hand-off opens a case in the HR case system, which engineering doesn't run.
INSERT INTO tema_hr_quality.check_results
WITH cases AS (
  SELECT CAST(opened_at AS DATE) AS d, count(*) AS n
  FROM tema_hr_raw.hr_cases
  WHERE source = 'agent_handoff' AND opened_at <= check_as_of
    AND CAST(opened_at AS DATE) BETWEEN date_sub(CAST(check_as_of AS DATE), lookback_days)
                                    AND CAST(check_as_of - INTERVAL 25 HOURS AS DATE)
  GROUP BY ALL
),
logged AS (
  SELECT CAST(event_ts AS DATE) AS d, count(DISTINCT event_id) AS n
  FROM tema_agent_raw.hr_subagent_events
  WHERE case_id IS NOT NULL AND _ingested_at <= check_as_of
  GROUP BY ALL
)
SELECT check_as_of, 'hr_assistant', 'reconciliation', 'Hand-offs logged vs HR cases opened', 'all', c.d,
       coalesce(l.n, 0), c.n, coalesce(l.n, 0) / c.n,
       CASE WHEN coalesce(l.n, 0) / c.n < 0.95 THEN 'fail' WHEN coalesce(l.n, 0) / c.n < 0.99 THEN 'warn' ELSE 'pass' END,
       false, true, CAST(NULL AS TIMESTAMP),
       format_string('%d of %d agent hand-off cases have a matching telemetry event', coalesce(l.n, 0), c.n)
FROM cases c LEFT JOIN logged l ON l.d = c.d;

-- 3. Freshness: the orchestrator routed HR requests in the last 6 hours, but has any HR telemetry arrived?
--    (During a partial gap some telemetry still arrives, so this stays green: that's completeness's job.)
INSERT INTO tema_hr_quality.check_results
WITH recent AS (
  SELECT
    (SELECT count(*) FROM tema_agent_raw.orchestrator_requests
     WHERE routed_subagent = 'hr' AND _ingested_at > check_as_of - INTERVAL 6 HOURS AND _ingested_at <= check_as_of) AS routed,
    (SELECT count(*) FROM tema_agent_raw.hr_subagent_events
     WHERE _ingested_at > check_as_of - INTERVAL 6 HOURS AND _ingested_at <= check_as_of) AS arrived,
    (SELECT max(_ingested_at) FROM tema_agent_raw.hr_subagent_events WHERE _ingested_at <= check_as_of) AS last_arrival
)
SELECT check_as_of, 'hr_assistant', 'freshness', 'HR telemetry arriving', 'all', CAST(check_as_of AS DATE),
       arrived, routed, CAST(NULL AS DOUBLE),
       CASE WHEN routed < 5 THEN 'skipped' WHEN arrived = 0 THEN 'fail' ELSE 'pass' END,
       routed >= 5 AND arrived = 0, true, last_arrival,
       format_string('%d HR requests routed in the last 6 hours, %d telemetry events arrived; last arrival %s UTC',
                     routed, arrived, date_format(last_arrival, 'MMM d HH:mm'))
FROM recent;

-- 4. Duplicates, 5. renamed requester field, 6. unknown values: one pass over the raw telemetry by date.
INSERT INTO tema_hr_quality.check_results
WITH days AS (
  SELECT CAST(e.event_ts AS DATE) AS d,
         count(*)                                    AS rows_delivered,
         count(DISTINCT e.event_id)                  AS events,
         count_if(e.employee_id IS NULL)             AS no_employee_id,
         count_if(ov.value IS NULL OR cv.value IS NULL) AS unknown_values
  FROM tema_agent_raw.hr_subagent_events e
  LEFT JOIN tema_hr_quality.accepted_values ov
    ON ov.dataset = 'hr_assistant' AND ov.column_name = 'outcome' AND ov.value = e.outcome
  LEFT JOIN tema_hr_quality.accepted_values cv
    ON cv.dataset = 'hr_assistant' AND cv.column_name = 'channel' AND cv.value = e.channel
  WHERE e._ingested_at <= check_as_of
    AND CAST(e.event_ts AS DATE) BETWEEN date_sub(CAST(check_as_of AS DATE), lookback_days)
                                     AND CAST(check_as_of - INTERVAL 25 HOURS AS DATE)
  GROUP BY ALL
)
SELECT check_as_of, 'hr_assistant', 'duplicates', 'Repeated event_id', 'all', d,
       rows_delivered - events, rows_delivered, (rows_delivered - events) / rows_delivered,
       CASE WHEN (rows_delivered - events) / rows_delivered > 0.005 THEN 'warn' ELSE 'pass' END,
       (rows_delivered - events) / rows_delivered > 0.005, false, CAST(NULL AS TIMESTAMP),
       format_string('%d repeated rows out of %d (silver keeps the first)', rows_delivered - events, rows_delivered)
FROM days
UNION ALL
SELECT check_as_of, 'hr_assistant', 'schema_drift', 'employee_id empty (renamed field)', 'all', d,
       no_employee_id, rows_delivered, no_employee_id / rows_delivered,
       CASE WHEN no_employee_id / rows_delivered > 0.01 THEN 'warn' ELSE 'pass' END,
       no_employee_id / rows_delivered > 0.01, false, CAST(NULL AS TIMESTAMP),
       format_string('%d of %d rows have no employee_id (silver falls back to requester_employee_id)', no_employee_id, rows_delivered)
FROM days
UNION ALL
SELECT check_as_of, 'hr_assistant', 'unknown_values', 'outcome or channel not in accepted_values', 'all', d,
       unknown_values, rows_delivered, unknown_values / rows_delivered,
       CASE WHEN unknown_values > 0 THEN 'fail' ELSE 'pass' END,
       unknown_values > 0, true, CAST(NULL AS TIMESTAMP),
       format_string('%d rows with a value silver cannot map: add it to accepted_values and the silver CASE', unknown_values)
FROM days;

-- 7. Open or extend incidents. Consecutive failing dates of the same check form one island; an island that
--    touches an existing unresolved incident extends it instead of opening a new one.
MERGE INTO tema_hr_quality.data_incidents t
USING (
  WITH f AS (
    SELECT check_type, user_facing,
           CASE WHEN check_type = 'freshness' THEN CAST(affected_from AS DATE) ELSE window_date END AS start_date,
           window_date AS end_date, ratio
    FROM tema_hr_quality.check_results
    WHERE run_at = check_as_of AND dataset = 'hr_assistant' AND slice = 'all' AND raises_incident
  ),
  g AS (
    SELECT *, date_sub(end_date, CAST(ROW_NUMBER() OVER (PARTITION BY check_type ORDER BY end_date) AS INT)) AS grp FROM f
  ),
  islands AS (
    SELECT check_type, bool_or(user_facing) AS user_facing, min(start_date) AS s, max(end_date) AS e, min(ratio) AS worst_ratio
    FROM g GROUP BY check_type, grp
  ),
  causes AS (   -- the latest logging release from 3 days before the problem started to 1 day after
    SELECT i.check_type, i.s,
           max_by(concat(r.component, ' ', r.version, ', deployed ', date_format(r.released_at, 'MMM d HH:mm'), ' UTC by ',
                         r.owner_team, ': ', r.change_summary), r.released_at) AS likely_cause
    FROM islands i
    JOIN tema_agent_raw.platform_releases r
      ON r.touches_logging AND r.released_at <= check_as_of
     AND r.released_at BETWEEN CAST(date_sub(i.s, 3) AS TIMESTAMP) AND CAST(date_add(i.s, 1) AS TIMESTAMP)
    GROUP BY i.check_type, i.s
  )
  SELECT i.*, c.likely_cause
  FROM islands i LEFT JOIN causes c ON c.check_type = i.check_type AND c.s = i.s
) s
ON t.dataset = 'hr_assistant' AND t.check_type = s.check_type
   AND (t.status <> 'resolved' OR t.check_type <> 'completeness')   -- old days still in the lookback don't reopen a closed incident
   AND s.s <= date_add(t.affected_end, 1) AND s.e >= date_sub(t.affected_start, 1)
WHEN MATCHED THEN UPDATE SET
  affected_start  = least(t.affected_start, s.s),
  affected_end    = greatest(t.affected_end, s.e),
  last_seen_as_of = check_as_of,
  changed_at      = CASE WHEN s.e > t.affected_end OR s.s < t.affected_start THEN current_timestamp() ELSE t.changed_at END
WHEN NOT MATCHED THEN INSERT
  (incident_id, dataset, check_type, severity, status, user_facing, affected_start, affected_end,
   detected_as_of, last_seen_as_of, likely_cause, owner, changed_at)
VALUES
  (concat('hr_assistant-', s.check_type, '-', date_format(s.s, 'yyyyMMdd')), 'hr_assistant', s.check_type,
   CASE WHEN s.user_facing AND coalesce(s.worst_ratio, 0) < 0.8 THEN 'high' WHEN s.user_facing THEN 'medium' ELSE 'low' END,
   'open', s.user_facing, s.s, s.e, check_as_of, check_as_of, s.likely_cause,
   CASE WHEN s.check_type IN ('completeness', 'freshness', 'duplicates', 'schema_drift') THEN 'AI Platform (engineering)'
        ELSE 'HR Analytics' END,
   current_timestamp());

-- 8. Close incidents that this run shows are over.
--    completeness: every re-checked affected date passes now (for example, late data arrived).
--    everything else: the latest date or run checked is clean again (telemetry arriving, rename reverted, retries fixed).
MERGE INTO tema_hr_quality.data_incidents t
USING (
  WITH latest AS (
    SELECT check_type, max_by(raises_incident, window_date) AS latest_raises, max_by(status, window_date) AS latest_status
    FROM tema_hr_quality.check_results
    WHERE run_at = check_as_of AND dataset = 'hr_assistant' AND slice = 'all'
    GROUP BY check_type
  ),
  ranged AS (
    SELECT i.incident_id,
           count_if(c.raises_incident) AS failing,
           count_if(NOT c.raises_incident AND c.status IN ('pass', 'warn')) AS passing
    FROM tema_hr_quality.data_incidents i
    JOIN tema_hr_quality.check_results c
      ON c.run_at = check_as_of AND c.dataset = i.dataset AND c.check_type = i.check_type AND c.slice = 'all'
     AND c.window_date BETWEEN i.affected_start AND i.affected_end
    WHERE i.dataset = 'hr_assistant' AND i.status <> 'resolved' AND i.check_type = 'completeness'
    GROUP BY i.incident_id
  )
  SELECT incident_id FROM ranged WHERE failing = 0 AND passing > 0
  UNION ALL
  SELECT i.incident_id
  FROM tema_hr_quality.data_incidents i
  JOIN latest l ON l.check_type = i.check_type
  WHERE i.dataset = 'hr_assistant' AND i.status <> 'resolved' AND i.check_type <> 'completeness'
    AND NOT l.latest_raises AND l.latest_status IN ('pass', 'warn')
) s
ON t.incident_id = s.incident_id
WHEN MATCHED THEN UPDATE SET status = 'resolved', resolved_as_of = check_as_of, changed_at = current_timestamp();

-- 9. A completeness incident that hasn't recovered after four days won't: the data was never logged.
--    It becomes a known gap, and the warning stays with those dates for good.
UPDATE tema_hr_quality.data_incidents
SET status = 'known_gap', changed_at = current_timestamp()
WHERE dataset = 'hr_assistant' AND check_type = 'completeness' AND status = 'open'
  AND detected_as_of <= check_as_of - INTERVAL 96 HOURS;

-- 10. Counts and messages, recomputed over each incident's whole affected range.
MERGE INTO tema_hr_quality.data_incidents t
USING (
  WITH inc AS (
    SELECT * FROM tema_hr_quality.data_incidents
    WHERE dataset = 'hr_assistant' AND (status <> 'resolved' OR resolved_as_of = check_as_of)
  ),
  orch AS (
    SELECT i.incident_id, o.channel, count(DISTINCT o.request_id) AS n
    FROM inc i JOIN tema_agent_raw.orchestrator_requests o
      ON o.routed_subagent = 'hr' AND o._ingested_at <= check_as_of
     AND CAST(o.event_ts AS DATE) BETWEEN i.affected_start AND i.affected_end
    GROUP BY ALL
  ),
  hr AS (
    SELECT i.incident_id, h.channel, count(DISTINCT h.event_id) AS n
    FROM inc i JOIN tema_agent_raw.hr_subagent_events h
      ON h._ingested_at <= check_as_of AND CAST(h.event_ts AS DATE) BETWEEN i.affected_start AND i.affected_end
    GROUP BY ALL
  ),
  per_channel AS (
    SELECT o.incident_id, o.channel, o.n AS expected, coalesce(h.n, 0) AS observed
    FROM orch o LEFT JOIN hr h ON h.incident_id = o.incident_id AND h.channel = o.channel
  ),
  stats AS (
    SELECT incident_id, sum(expected) AS expected, sum(observed) AS observed,
           concat_ws(', ', sort_array(collect_list(CASE WHEN observed < 0.95 * expected THEN channel END))) AS channels
    FROM per_channel GROUP BY incident_id
  )
  SELECT i.incident_id, i.check_type, i.status, s.expected, s.observed, s.channels,
         CASE WHEN i.affected_start = i.affected_end THEN date_format(i.affected_start, 'MMM d')
              ELSE concat(date_format(i.affected_start, 'MMM d'), ' to ', date_format(i.affected_end, 'MMM d')) END AS dates,
         round(100 * (1 - s.observed / s.expected)) AS pct_missing,
         f.last_arrival
  FROM inc i
  LEFT JOIN stats s ON s.incident_id = i.incident_id
  LEFT JOIN (SELECT run_at, max(affected_from) AS last_arrival FROM tema_hr_quality.check_results
             WHERE check_type = 'freshness' AND dataset = 'hr_assistant' GROUP BY run_at) f
    ON f.run_at = i.detected_as_of
) s
ON t.incident_id = s.incident_id
WHEN MATCHED THEN UPDATE SET
  expected_requests = CASE WHEN s.check_type = 'completeness' THEN s.expected END,
  observed_requests = CASE WHEN s.check_type = 'completeness' THEN s.observed END,
  missing_share     = CASE WHEN s.check_type = 'completeness' THEN 1 - s.observed / s.expected END,
  user_message = CASE
    WHEN s.check_type = 'completeness' AND s.status = 'open' THEN concat(
      'Tema Assist HR data for ', s.dates, ' is incomplete: about ', CAST(s.pct_missing AS INT),
      '% of HR assistant requests are missing from the logs because of an upstream logging problem. ',
      'Usage, resolution and satisfaction for these dates are understated, so don\'t compare them with other periods until this is fixed.')
    WHEN s.check_type = 'completeness' AND s.status = 'known_gap' THEN concat(
      'Tema Assist HR data for ', s.dates, ' is permanently incomplete: about ', CAST(s.pct_missing AS INT),
      '% of HR assistant requests were never logged because of an upstream logging fault. ',
      'The orchestrator log shows about ', format_number(s.expected, 0), ' HR requests in that time, not ', format_number(s.observed, 0),
      '. Treat trends across these dates with care.')
    WHEN s.check_type = 'completeness' THEN concat(
      'Tema Assist HR data for ', s.dates, ' arrived late and is now complete. No action needed.')
    WHEN s.check_type = 'freshness' AND s.status = 'open' THEN concat(
      'Tema Assist HR data is delayed: no HR assistant records have arrived since ',
      date_format(s.last_arrival, 'MMM d HH:mm'), ' UTC, so numbers from ', date_format(s.last_arrival, 'MMM d'),
      ' onward are incomplete. They will fill in when the delay clears.')
    WHEN s.check_type = 'freshness' THEN
      'Tema Assist HR data is arriving again. Records from the delay may still be missing: check the warning for those dates.'
    WHEN s.check_type = 'unknown_values' AND s.status <> 'resolved' THEN concat(
      'Some Tema Assist HR records from ', s.dates, ' have outcome or channel values the reports don\'t recognise yet, ',
      'so breakdowns by outcome or channel for these dates may be wrong until HR Analytics maps them.')
    ELSE NULL END,
  analyst_detail = concat(
    'Check: ', s.check_type, '. Dates: ', s.dates, '. ',
    CASE WHEN s.check_type = 'completeness' THEN concat('Orchestrator routed ', format_number(s.expected, 0), ' HR requests; telemetry has ',
         format_number(s.observed, 0), coalesce(concat('. Channels short: ', nullif(s.channels, '')), ''), '. ') ELSE '' END,
    'Likely cause: ', coalesce(t.likely_cause, 'no logging release in the 3 days before; check the log pipeline.')),
  severity = CASE WHEN s.check_type = 'completeness' AND s.observed / s.expected < 0.8 THEN 'high' ELSE t.severity END;

-- 11. Daily status for every date since the pilot: what a dashboard, Genie or an agent should say about it.
INSERT OVERWRITE tema_hr_quality.daily_data_status
WITH dates AS (
  SELECT explode(sequence(DATE'2026-07-06', CAST(check_as_of AS DATE), INTERVAL 1 DAY)) AS d
),
hits AS (
  SELECT d.d, i.incident_id, i.status, i.user_message,
         CASE i.status WHEN 'known_gap' THEN 4 ELSE 3 END AS rnk
  FROM dates d
  JOIN tema_hr_quality.data_incidents i
    ON i.dataset = 'hr_assistant' AND i.user_facing AND i.status IN ('open', 'known_gap')
   AND d.d >= i.affected_start
   AND (d.d <= i.affected_end OR i.check_type = 'freshness')
),
ranked AS (
  SELECT d, max(rnk) AS rnk,
         max_by(CASE status WHEN 'open' THEN 'incomplete' ELSE status END, rnk) AS status,
         concat_ws(' ', collect_set(user_message)) AS note,
         concat_ws(', ', sort_array(collect_set(incident_id))) AS incident_ids
  FROM hits GROUP BY d
)
SELECT 'hr_assistant', d.d,
       coalesce(r.status, CASE WHEN d.d > CAST(check_as_of - INTERVAL 25 HOURS AS DATE) THEN 'in_progress' ELSE 'complete' END),
       coalesce(r.note, CASE WHEN d.d > CAST(check_as_of - INTERVAL 25 HOURS AS DATE)
                             THEN 'Data for this date is still arriving, so totals will grow.' END),
       r.incident_ids, check_as_of
FROM dates d LEFT JOIN ranked r ON r.d = d.d;

-- What this run found
SELECT check_type, status, count(*) AS results, min(window_date) AS from_date, max(window_date) AS to_date
FROM tema_hr_quality.check_results WHERE run_at = check_as_of AND slice = 'all'
GROUP BY ALL ORDER BY check_type, status;

SELECT incident_id, status, user_facing, affected_start, affected_end, round(missing_share, 3) AS missing_share, user_message
FROM tema_hr_quality.data_incidents ORDER BY affected_start;
