-- 05_orchestration.sql
-- Tasks and SQL procedures for pipeline orchestration.

use database EV_DEMO_CC;
use schema   GOVERNANCE;

create or replace procedure EV_DEMO_CC.GOVERNANCE.SP_REFRESH_SERVING_LAYER()
returns variant
language sql
execute as caller
as
$$
declare
  v_run_id string;
  v_started_at timestamp_ntz;
  v_tables_refreshed number;
begin
  v_run_id := uuid_string();
  v_started_at := current_timestamp();
  v_tables_refreshed := 11;

  alter dynamic table EV_DEMO_CC.SILVER.EV_REGISTRATIONS_STANDARDIZED refresh;
  alter dynamic table EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN refresh;
  alter dynamic table EV_DEMO_CC.SILVER.EV_REGISTRATIONS_QUARANTINE refresh;

  alter dynamic table EV_DEMO_CC.GOLD.DIM_LOCATION refresh;
  alter dynamic table EV_DEMO_CC.GOLD.DIM_VEHICLE refresh;
  alter dynamic table EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION refresh;

  alter dynamic table EV_DEMO_CC.GOLD.AGG_EV_POPULATION_BY_MODEL_YEAR refresh;
  alter dynamic table EV_DEMO_CC.GOLD.AGG_EV_REGISTRATIONS_BY_SNAPSHOT refresh;
  alter dynamic table EV_DEMO_CC.GOLD.AGG_EV_ADOPTION_BY_REGION refresh;
  alter dynamic table EV_DEMO_CC.GOLD.AGG_MAKE_MARKET_SHARE refresh;
  alter dynamic table EV_DEMO_CC.GOLD.AGG_CAFV_ELIGIBILITY_SUMMARY refresh;

  insert into EV_DEMO_CC.GOVERNANCE.PIPELINE_AUDIT
    (pipeline_name, step_name, status, rows_affected, error_message, started_at, completed_at, run_id)
  values
    ('EV_POPULATION_PIPELINE', 'REFRESH_SERVING_LAYER', 'SUCCEEDED', :v_tables_refreshed, null, :v_started_at, current_timestamp(), :v_run_id);

  return object_construct(
    'run_id', v_run_id,
    'started_at', v_started_at,
    'completed_at', current_timestamp(),
    'tables_refreshed', v_tables_refreshed
  );
end;
$$;

create or replace task EV_DEMO_CC.GOVERNANCE.TASK_ROOT_INGEST_6H
  warehouse = EV_DEMO_CC_WH
  schedule  = 'USING CRON 0 */6 * * * UTC'
as
  call EV_DEMO_CC.BRONZE.SP_INGEST_RAW_DOCUMENTS();

create or replace task EV_DEMO_CC.GOVERNANCE.TASK_BRONZE_FLATTEN
  warehouse = EV_DEMO_CC_WH
  after EV_DEMO_CC.GOVERNANCE.TASK_ROOT_INGEST_6H
as
  call EV_DEMO_CC.BRONZE.SP_FLATTEN_RAW_RECORDS();

create or replace task EV_DEMO_CC.GOVERNANCE.TASK_REFRESH_SERVING_LAYER
  warehouse = EV_DEMO_CC_WH
  after EV_DEMO_CC.GOVERNANCE.TASK_BRONZE_FLATTEN
as
  call EV_DEMO_CC.GOVERNANCE.SP_REFRESH_SERVING_LAYER();

create or replace task EV_DEMO_CC.GOVERNANCE.TASK_RUN_DATA_QUALITY
  warehouse = EV_DEMO_CC_WH
  after EV_DEMO_CC.GOVERNANCE.TASK_REFRESH_SERVING_LAYER
as
  call EV_DEMO_CC.GOVERNANCE.RUN_DATA_QUALITY_CHECKS(null);

-- Tasks are intentionally left suspended until manual validation.

alter task EV_DEMO_CC.GOVERNANCE.TASK_RUN_DATA_QUALITY suspend;
alter task EV_DEMO_CC.GOVERNANCE.TASK_REFRESH_SERVING_LAYER suspend;
alter task EV_DEMO_CC.GOVERNANCE.TASK_BRONZE_FLATTEN suspend;
alter task EV_DEMO_CC.GOVERNANCE.TASK_ROOT_INGEST_6H suspend;

show tasks in schema EV_DEMO_CC.GOVERNANCE;

describe task EV_DEMO_CC.GOVERNANCE.TASK_ROOT_INGEST_6H;
describe task EV_DEMO_CC.GOVERNANCE.TASK_BRONZE_FLATTEN;
describe task EV_DEMO_CC.GOVERNANCE.TASK_REFRESH_SERVING_LAYER;
describe task EV_DEMO_CC.GOVERNANCE.TASK_RUN_DATA_QUALITY;

select *
from table(EV_DEMO_CC.INFORMATION_SCHEMA.TASK_HISTORY(
  scheduled_time_range_start => dateadd('day', -1, current_timestamp()),
  result_limit => 100,
  task_name => 'TASK_ROOT_INGEST_6H'
));

select *
from table(EV_DEMO_CC.INFORMATION_SCHEMA.TASK_HISTORY(
  scheduled_time_range_start => dateadd('day', -1, current_timestamp()),
  result_limit => 100,
  task_name => 'TASK_RUN_DATA_QUALITY'
));

select
  name,
  state,
  scheduled_time,
  completed_time,
  error_message
from table(EV_DEMO_CC.INFORMATION_SCHEMA.TASK_HISTORY(
  scheduled_time_range_start => dateadd('day', -1, current_timestamp()),
  result_limit => 1000
))
where database_name = 'EV_DEMO_CC'
  and schema_name = 'GOVERNANCE'
order by scheduled_time desc;
