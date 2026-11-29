-- =====================================================================================
-- Tema reference build · Week 14 · contract check and lineage
-- Finished state of labs/week-14, steps 7 and 8.
--   Part 1: does engineering's table still match the contract (contracts/hr_subagent_events.yml)?
--   Part 2: who is downstream of it, so a broken upstream table reaches the right people.
-- Also creates the tema_hr_quality schema with accepted_values (used by silver's rules and the Week 15 checks).
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

CREATE SCHEMA IF NOT EXISTS tema_hr_quality
  COMMENT 'Tema (fictional) data health: contracts, accepted values, check results, data incidents and daily data status for HR datasets. Read by alerts, dashboards, Genie and agents before they answer. Synthetic data only.';

-- The values each checked column may hold, and what renamed values map to (the silver CASE uses the same mapping).
CREATE OR REPLACE TABLE tema_hr_quality.accepted_values (
  dataset     STRING COMMENT 'Dataset the rule belongs to, for example hr_assistant.',
  column_name STRING COMMENT 'Column being checked.',
  value       STRING COMMENT 'A value the column may hold, as delivered.',
  maps_to     STRING COMMENT 'The value silver uses. Equal to value unless engineering renamed it.',
  note        STRING COMMENT 'Why the value is here, especially for renamed values.'
) COMMENT 'Allowed values for checked columns, including renamed values the pipeline already maps.';

INSERT INTO tema_hr_quality.accepted_values VALUES
  ('hr_assistant', 'outcome', 'resolved',   'resolved',  'Answered without a person.'),
  ('hr_assistant', 'outcome', 'escalated',  'escalated', 'Handed to HR Operations as a case.'),
  ('hr_assistant', 'outcome', 'abandoned',  'abandoned', 'The employee left before an answer.'),
  ('hr_assistant', 'outcome', 'error',      'error',     'The subagent failed.'),
  ('hr_assistant', 'outcome', 'handed_off', 'escalated', 'HR subagent 2.15.0 (14 Oct 2026) renamed escalated to handed_off. Silver maps it back (Week 14).'),
  ('hr_assistant', 'channel', 'slack',      'slack',     NULL),
  ('hr_assistant', 'channel', 'web',        'web',       NULL),
  ('hr_assistant', 'channel', 'mobile',     'mobile',    NULL);

-- Part 1 · Schema contract check
-- The contract's columns and types, as a small table. Keep it in step with the YAML (or generate it from the YAML in CI).
CREATE OR REPLACE TABLE tema_hr_quality.contract_columns (
  dataset STRING, table_name STRING, column_name STRING, data_type STRING, required BOOLEAN, note STRING
) COMMENT 'Columns promised by each data contract (from contracts/*.yml). Used to catch upstream schema changes.';

INSERT INTO tema_hr_quality.contract_columns VALUES
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'event_id',              'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'request_id',            'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'employee_id',           'BIGINT',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'requester_employee_id', 'BIGINT',    false, 'Deprecated in contract 1.1.0: only filled Sep 16 to 21 2026.'),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'event_ts',              'TIMESTAMP', true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'channel',               'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'intent',                'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'tool_calls',            'INT',       true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'latency_ms',            'INT',       true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'outcome',               'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'case_id',               'STRING',    false, NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'csat',                  'INT',       false, NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', 'subagent_version',      'STRING',    true,  NULL),
  ('hr_assistant', 'tema_agent_raw.hr_subagent_events', '_ingested_at',          'TIMESTAMP', true,  NULL);

-- Differences between the contract and the table as it is now. Empty = the table matches.
-- Run it in staging before every logging release, and in the health check job after.
WITH actual AS (
  SELECT column_name, upper(full_data_type) AS data_type
  FROM information_schema.columns
  WHERE table_schema = 'tema_agent_raw' AND table_name = 'hr_subagent_events'
),
promised AS (
  SELECT column_name, data_type, required FROM tema_hr_quality.contract_columns
  WHERE table_name = 'tema_agent_raw.hr_subagent_events'
)
SELECT coalesce(p.column_name, a.column_name) AS column_name,
       CASE WHEN a.column_name IS NULL AND p.required THEN 'BREAKING: required column missing'
            WHEN a.column_name IS NULL THEN 'optional column missing'
            WHEN p.column_name IS NULL THEN 'new column not in the contract'
            WHEN a.data_type <> p.data_type THEN concat('BREAKING: type changed from ', p.data_type, ' to ', a.data_type)
       END AS problem
FROM promised p FULL OUTER JOIN actual a ON a.column_name = p.column_name
WHERE a.column_name IS NULL OR p.column_name IS NULL OR a.data_type <> p.data_type;

-- Value-level contract: values the contract doesn't list, by the release that started sending them.
SELECT e.subagent_version, e.outcome, min(e.event_ts) AS first_seen, count(*) AS rows_sent
FROM tema_agent_raw.hr_subagent_events e
LEFT JOIN tema_hr_quality.accepted_values v
  ON v.dataset = 'hr_assistant' AND v.column_name = 'outcome' AND v.value = e.outcome AND v.value = v.maps_to
WHERE v.value IS NULL
GROUP BY ALL ORDER BY first_seen;

-- Part 2 · Lineage: everything that reads engineering's HR telemetry, directly or further down.
-- Needs SELECT on system.access.table_lineage (a metastore admin grants it). Lineage is captured as queries run,
-- so build the pipeline, gold table and metric view, and query them once, before you look.
WITH RECURSIVE downstream (table_name, depth) AS (
  SELECT DISTINCT target_table_full_name, 1
  FROM system.access.table_lineage
  WHERE source_table_full_name = tema_catalog || '.tema_agent_raw.hr_subagent_events'
    AND target_table_full_name IS NOT NULL AND event_date >= current_date() - INTERVAL 90 DAYS
  UNION ALL
  SELECT DISTINCT l.target_table_full_name, d.depth + 1
  FROM downstream d
  JOIN system.access.table_lineage l ON l.source_table_full_name = d.table_name
  WHERE l.target_table_full_name IS NOT NULL AND d.depth < 5 AND l.event_date >= current_date() - INTERVAL 90 DAYS
)
SELECT table_name, min(depth) AS hops FROM downstream GROUP BY ALL ORDER BY hops, table_name;

-- Who reads them (people, jobs, dashboards, Genie): the audience for a warning.
SELECT l.source_table_full_name AS reads_table, l.entity_type, l.created_by, count(*) AS reads, max(l.event_time) AS last_read
FROM system.access.table_lineage l
WHERE l.source_table_full_name IN (
        tema_catalog || '.tema_hr_agent.hr_assistant_events',
        tema_catalog || '.tema_hr_gold.fact_hr_assistant_events',
        tema_catalog || '.tema_hr_semantic.hr_assistant_metrics')
  AND l.event_date >= current_date() - INTERVAL 30 DAYS
GROUP BY ALL ORDER BY reads DESC;
