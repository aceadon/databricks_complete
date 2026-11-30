-- =====================================================================================
-- Tema reference build · Week 15 · downstream assets on incidents (optional second task of the health check job)
-- Finished state of labs/week-15, step 9. Writes the lineage-based list of affected tables and views onto every
-- HR assistant incident, so the alert to HR Analytics says who is affected without anyone looking it up.
-- Needs SELECT on system.access.table_lineage.
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

-- Record the downstream list on every HR assistant incident, so the alert says who is affected.
UPDATE tema_hr_quality.data_incidents
SET downstream_assets = (
  SELECT concat_ws(', ', sort_array(collect_set(target_table_full_name)))
  FROM system.access.table_lineage
  WHERE source_table_full_name IN (tema_catalog || '.tema_agent_raw.hr_subagent_events',
                                   tema_catalog || '.tema_hr_agent.hr_assistant_events',
                                   tema_catalog || '.tema_hr_gold.fact_hr_assistant_events')
    AND target_table_full_name IS NOT NULL AND event_date >= current_date() - INTERVAL 90 DAYS)
WHERE dataset = 'hr_assistant';
