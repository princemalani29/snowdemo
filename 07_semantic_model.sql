-- 07_semantic_model.sql
-- Cortex Analyst semantic model staging helpers.
-- The Streamlit app will reference the staged YAML file directly for Cortex Analyst.

use database EV_DEMO_CC;
use schema   SEMANTIC;

create stage if not exists EV_DEMO_CC.SEMANTIC.MODEL_STAGE
  directory = (enable = true)
  comment = 'Stores semantic model YAML files for Cortex Analyst';

list @EV_DEMO_CC.SEMANTIC.MODEL_STAGE;

select *
from directory(@EV_DEMO_CC.SEMANTIC.MODEL_STAGE)
order by relative_path;

-- Optional (environment-specific): upload the YAML into the stage.
-- Use your preferred deployment mechanism (Snowsight upload, CI/CD, Snowflake CLI, etc.).
-- Example for Snowsight Workspaces:
-- copy files into @EV_DEMO_CC.SEMANTIC.MODEL_STAGE
-- from 'snow://workspace/USER$.PUBLIC.DEFAULT$/versions/live'
-- files = ('semantic_model/ev_population_semantic_model.yaml');

-- Expected staged path:
--   @EV_DEMO_CC.SEMANTIC.MODEL_STAGE/ev_population_semantic_model.yaml
