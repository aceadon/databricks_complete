-- =====================================================================================
-- Tema reference build · Week 13 · reporting line
-- Finished state of labs/week-13, step 3. Every person ever employed, with the VP and SVP above them,
-- so Tema Assist logs can be rolled up to "my org" for any leader. Leaders count in their own org.
-- People managers never leave Tema, so a leaver's last manager still gives the right chain.
-- Checkpoint at 5,000 people: 7,207 rows; Gabriel Sharma (VP, Trust & Safety Operations) has the largest VP org.
-- =====================================================================================
DECLARE OR REPLACE VARIABLE tema_catalog STRING DEFAULT 'workspace';  -- your catalog: see README, "Choose your catalog"
USE CATALOG IDENTIFIER(tema_catalog);

CREATE OR REPLACE TABLE tema_hr_gold.dim_reporting_line
COMMENT 'Tema (fictional): every person ever employed, with the VP (M4) and SVP (M5) above them in their latest reporting line. Leaders appear in their own org. Synthetic data only.'
AS
WITH RECURSIVE chain (employee_id, ancestor_id, depth) AS (
  SELECT employee_id, employee_id, 0 FROM tema_hr_gold.dim_employee
  UNION ALL
  SELECT c.employee_id, a.manager_id, c.depth + 1
  FROM chain c
  JOIN tema_hr_gold.dim_employee a ON a.employee_id = c.ancestor_id
  WHERE a.manager_id IS NOT NULL
),
leaders AS (
  SELECT c.employee_id, c.ancestor_id, c.depth, j.job_level, l.employee_name
  FROM chain c
  JOIN tema_hr_gold.dim_employee l ON l.employee_id = c.ancestor_id
  JOIN tema_hr_gold.dim_job j ON j.job_id = l.job_id
  WHERE j.job_level IN ('M4', 'M5')
),
vp AS (SELECT * FROM leaders WHERE job_level = 'M4' QUALIFY ROW_NUMBER() OVER (PARTITION BY employee_id ORDER BY depth) = 1),
svp AS (SELECT * FROM leaders WHERE job_level = 'M5' QUALIFY ROW_NUMBER() OVER (PARTITION BY employee_id ORDER BY depth) = 1)
SELECT e.employee_id, e.employee_name, e.manager_id, e.department_id, d.department_name, d.division,
       vp.ancestor_id AS vp_id, vp.employee_name AS vp_name,
       svp.ancestor_id AS svp_id, svp.employee_name AS svp_name,
       e.is_current_employee
FROM tema_hr_gold.dim_employee e
JOIN tema_hr_gold.dim_department d ON d.department_id = e.department_id
LEFT JOIN vp ON vp.employee_id = e.employee_id
LEFT JOIN svp ON svp.employee_id = e.employee_id;
