-- =====================================================================================
-- Tema reference build · Week 16 · health tags (optional second task of the health check job)
-- Finished state of labs/week-16, step 4. Puts the data health where people browse: a data_health tag on the
-- gold table and the metric view, so Catalog Explorer, search and Genie's context show "degraded" while a
-- user-facing problem is open. Tags may need governed-tag permission at work; Free Edition may refuse them.
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

DECLARE OR REPLACE VARIABLE health STRING;
SET VAR health = (SELECT CASE WHEN count_if(status = 'open') > 0 THEN 'degraded'
                              WHEN count_if(status = 'known_gap') > 0 THEN 'known_gaps'
                              ELSE 'healthy' END
                  FROM tema_hr_quality.open_data_issues WHERE dataset = 'hr_assistant');

DECLARE OR REPLACE VARIABLE tag_sql STRING;
SET VAR tag_sql = "ALTER TABLE tema_hr_gold.fact_hr_assistant_events SET TAGS ('data_health' = '" || health || "')";
EXECUTE IMMEDIATE tag_sql;
SET VAR tag_sql = "ALTER VIEW tema_hr_semantic.hr_assistant_metrics SET TAGS ('data_health' = '" || health || "')";
EXECUTE IMMEDIATE tag_sql;
SELECT health;
