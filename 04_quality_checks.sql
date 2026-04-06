-- 04_quality_checks.sql
-- Centralized data quality checks + monitoring objects.

use database EV_DEMO_CC;
use schema   GOVERNANCE;

create or replace procedure EV_DEMO_CC.GOVERNANCE.RUN_DATA_QUALITY_CHECKS(run_id string)
returns variant
language sql
as
$$
declare
  v_run_id string;
begin
  v_run_id := coalesce(run_id, uuid_string());

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'BRONZE_RAW_EV_RECORDS_SCHEMA_TYPES'                                                    as check_name,
    'EV_DEMO_CC.BRONZE.RAW_EV_RECORDS'                                                      as table_name,
    null                                                                                    as column_name,
    'SCHEMA_TYPE_VALIDATION'                                                                 as check_type,
    t.total                                                                                  as records_checked,
    t.failed                                                                                 as records_failed,
    iff(t.total = 0, null, (t.total - t.failed) / t.total * 100)                             as pct_pass,
    object_construct(
      'layer','BRONZE',
      'status', iff(t.failed = 0, 'PASS', 'FAIL'),
      'severity', iff(t.failed = 0, 'INFO', 'ERROR'),
      'expected', t.expected,
      'missing_or_mismatched', t.missing_or_mismatched
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    with expected as (
      select * from values
        ('RECORD_ID','NUMBER'),
        ('DOC_ID','NUMBER'),
        ('ROW_INDEX','NUMBER'),
        ('SOURCE_FILE','TEXT'),
        ('LOAD_TS','TIMESTAMP_NTZ'),
        ('RAW_RECORD','VARIANT'),
        ('ROW_HASH','TEXT')
      as e(column_name, expected_type)
    ), checks as (
      select
        e.column_name,
        e.expected_type,
        upper(coalesce(c.data_type, 'MISSING')) as actual_type
      from expected e
      left join EV_DEMO_CC.INFORMATION_SCHEMA.COLUMNS c
        on c.table_schema = 'BRONZE'
       and c.table_name = 'RAW_EV_RECORDS'
       and upper(c.column_name) = e.column_name
    )
    select
      (select count(*) from expected)                                                       as total,
      (select count(*) from checks where actual_type = 'MISSING' or actual_type <> expected_type) as failed,
      (select array_agg(object_construct('column', column_name, 'expected', expected_type, 'actual', actual_type))
         from checks where actual_type = 'MISSING' or actual_type <> expected_type)         as missing_or_mismatched,
      (select array_agg(object_construct('column', column_name, 'expected', expected_type)) from expected) as expected
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'SILVER_CLEAN_KEYS_COMPLETENESS'                                                         as check_name,
    'EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN'                                               as table_name,
    null                                                                                     as column_name,
    'COMPLETENESS'                                                                           as check_type,
    t.total                                                                                  as records_checked,
    t.failed                                                                                 as records_failed,
    iff(t.total = 0, null, (t.total - t.failed) / t.total * 100)                             as pct_pass,
    object_construct(
      'layer','SILVER',
      'status', iff(t.failed = 0, 'PASS', 'FAIL'),
      'severity', iff(t.failed = 0, 'INFO', 'ERROR'),
      'failed_reasons', t.failed_reasons
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      count(*)                                                                              as total,
      count_if(registration_business_key is null
              or vin_prefix is null
              or dol_vehicle_id is null)                                                    as failed,
      array_compact(array_construct(
        iff(count_if(registration_business_key is null) > 0, 'REGISTRATION_BUSINESS_KEY_NULL', null),
        iff(count_if(vin_prefix is null) > 0, 'VIN_PREFIX_NULL', null),
        iff(count_if(dol_vehicle_id is null) > 0, 'DOL_VEHICLE_ID_NULL', null)
      ))                                                                                    as failed_reasons
    from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'SILVER_CLEAN_UNIQUENESS_VIN_DOL'                                                        as check_name,
    'EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN'                                               as table_name,
    null                                                                                     as column_name,
    'UNIQUENESS'                                                                             as check_type,
    t.total                                                                                  as records_checked,
    t.failed                                                                                 as records_failed,
    iff(t.total = 0, null, (t.total - t.failed) / t.total * 100)                             as pct_pass,
    object_construct(
      'layer','SILVER',
      'status', iff(t.failed = 0, 'PASS', 'FAIL'),
      'severity', iff(t.failed = 0, 'INFO', 'ERROR')
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      (select count(*) from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN)                        as total,
      (select coalesce(sum(dup_cnt - 1), 0)
         from (
           select count(*) as dup_cnt
           from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN
           group by vin_prefix, dol_vehicle_id
           having count(*) > 1
         ))                                                                                  as failed
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'GOLD_FACT_SCHEMA_TYPES'                                                                  as check_name,
    'EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION'                                                   as table_name,
    null                                                                                     as column_name,
    'SCHEMA_TYPE_VALIDATION'                                                                 as check_type,
    t.total                                                                                  as records_checked,
    t.failed                                                                                 as records_failed,
    iff(t.total = 0, null, (t.total - t.failed) / t.total * 100)                             as pct_pass,
    object_construct(
      'layer','GOLD',
      'status', iff(t.failed = 0, 'PASS', 'FAIL'),
      'severity', iff(t.failed = 0, 'INFO', 'ERROR'),
      'missing_or_mismatched', t.missing_or_mismatched
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    with expected as (
      select * from values
        ('REGISTRATION_SK','TEXT'),
        ('LOCATION_SK','TEXT'),
        ('VEHICLE_SK','TEXT'),
        ('VIN_PREFIX','TEXT'),
        ('DOL_VEHICLE_ID','TEXT'),
        ('BRONZE_RECORD_ID','NUMBER'),
        ('SOURCE_FILE','TEXT'),
        ('BRONZE_ROW_HASH','TEXT'),
        ('REGISTRATION_LOAD_TS','TIMESTAMP_NTZ'),
        ('REGISTRATION_SNAPSHOT_DATE','DATE'),
        ('CAFV_ELIGIBILITY','TEXT'),
        ('ELECTRIC_RANGE_MILES','NUMBER'),
        ('BASE_MSRP_USD','NUMBER'),
        ('REGISTERED_VEHICLE_COUNT','NUMBER')
      as e(column_name, expected_type)
    ), checks as (
      select
        e.column_name,
        e.expected_type,
        upper(coalesce(c.data_type, 'MISSING')) as actual_type
      from expected e
      left join EV_DEMO_CC.INFORMATION_SCHEMA.COLUMNS c
        on c.table_schema = 'GOLD'
       and c.table_name = 'FACT_EV_REGISTRATION'
       and upper(c.column_name) = e.column_name
    )
    select
      (select count(*) from expected)                                                       as total,
      (select count(*) from checks where actual_type = 'MISSING' or actual_type <> expected_type) as failed,
      (select array_agg(object_construct('column', column_name, 'expected', expected_type, 'actual', actual_type))
         from checks where actual_type = 'MISSING' or actual_type <> expected_type)         as missing_or_mismatched
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'GOLD_FACT_UNIQUENESS_REGISTRATION_SK'                                                   as check_name,
    'EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION'                                                   as table_name,
    'REGISTRATION_SK'                                                                        as column_name,
    'UNIQUENESS'                                                                             as check_type,
    t.total                                                                                  as records_checked,
    t.failed                                                                                 as records_failed,
    iff(t.total = 0, null, (t.total - t.failed) / t.total * 100)                             as pct_pass,
    object_construct(
      'layer','GOLD',
      'status', iff(t.failed = 0, 'PASS', 'FAIL'),
      'severity', iff(t.failed = 0, 'INFO', 'ERROR')
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      (select count(*) from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION)                            as total,
      (select coalesce(sum(dup_cnt - 1), 0)
         from (
           select count(*) as dup_cnt
           from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION
           group by registration_sk
           having count(*) > 1
         ))                                                                                  as failed
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'GOLD_FACT_RI_TO_DIMS'                                                                   as check_name,
    'EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION'                                                   as table_name,
    null                                                                                     as column_name,
    'REFERENTIAL_INTEGRITY'                                                                  as check_type,
    t.total                                                                                  as records_checked,
    (t.missing_location + t.missing_vehicle)                                                 as records_failed,
    iff(t.total = 0, null, (t.total - (t.missing_location + t.missing_vehicle)) / t.total * 100) as pct_pass,
    object_construct(
      'layer','GOLD',
      'status', iff((t.missing_location + t.missing_vehicle) = 0, 'PASS', 'FAIL'),
      'severity', iff((t.missing_location + t.missing_vehicle) = 0, 'INFO', 'ERROR'),
      'missing_location_fk', t.missing_location,
      'missing_vehicle_fk', t.missing_vehicle
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      (select count(*) from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION)                            as total,
      (select count(*)
         from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
         left join EV_DEMO_CC.GOLD.DIM_LOCATION l
           on f.location_sk = l.location_sk
        where f.location_sk is not null and l.location_sk is null)                           as missing_location,
      (select count(*)
         from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
         left join EV_DEMO_CC.GOLD.DIM_VEHICLE v
           on f.vehicle_sk = v.vehicle_sk
        where f.vehicle_sk is not null and v.vehicle_sk is null)                             as missing_vehicle
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'GOLD_FACT_BUSINESS_RULES_NUMERIC_NONNEGATIVE'                                           as check_name,
    'EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION'                                                   as table_name,
    null                                                                                     as column_name,
    'BUSINESS_RULES'                                                                         as check_type,
    t.total                                                                                  as records_checked,
    t.failed                                                                                 as records_failed,
    iff(t.total = 0, null, (t.total - t.failed) / t.total * 100)                             as pct_pass,
    object_construct(
      'layer','GOLD',
      'status', iff(t.failed = 0, 'PASS', 'FAIL'),
      'severity', iff(t.failed = 0, 'INFO', 'ERROR'),
      'rule', 'electric_range_miles >= 0 AND base_msrp_usd >= 0'
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      count(*)                                                                              as total,
      count_if((electric_range_miles is not null and electric_range_miles < 0)
           or (base_msrp_usd is not null and base_msrp_usd < 0))                             as failed
    from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'FRESHNESS_BRONZE_RAW_EV_RECORDS'                                                        as check_name,
    'EV_DEMO_CC.BRONZE.RAW_EV_RECORDS'                                                       as table_name,
    'LOAD_TS'                                                                                as column_name,
    'FRESHNESS'                                                                              as check_type,
    1                                                                                         as records_checked,
    iff(t.max_ts is null, 1, 0) + iff(t.max_ts is not null and t.max_ts < dateadd('hour', -48, current_timestamp()), 1, 0) as records_failed,
    iff(t.max_ts is null, 0, iff(t.max_ts < dateadd('hour', -48, current_timestamp()), 0, 100)) as pct_pass,
    object_construct(
      'layer','BRONZE',
      'status', iff(t.max_ts is null, 'FAIL', iff(t.max_ts < dateadd('hour', -48, current_timestamp()), 'WARN', 'PASS')),
      'severity', iff(t.max_ts is null, 'ERROR', iff(t.max_ts < dateadd('hour', -48, current_timestamp()), 'WARN', 'INFO')),
      'max_load_ts', t.max_ts,
      'threshold_hours', 48
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select max(load_ts) as max_ts
    from EV_DEMO_CC.BRONZE.RAW_EV_RECORDS
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'FRESHNESS_GOLD_FACT'                                                                    as check_name,
    'EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION'                                                   as table_name,
    'REGISTRATION_LOAD_TS'                                                                   as column_name,
    'FRESHNESS'                                                                              as check_type,
    1                                                                                         as records_checked,
    iff(t.max_ts is null, 1, 0) + iff(t.max_ts is not null and t.max_ts < dateadd('hour', -48, current_timestamp()), 1, 0) as records_failed,
    iff(t.max_ts is null, 0, iff(t.max_ts < dateadd('hour', -48, current_timestamp()), 0, 100)) as pct_pass,
    object_construct(
      'layer','GOLD',
      'status', iff(t.max_ts is null, 'FAIL', iff(t.max_ts < dateadd('hour', -48, current_timestamp()), 'WARN', 'PASS')),
      'severity', iff(t.max_ts is null, 'ERROR', iff(t.max_ts < dateadd('hour', -48, current_timestamp()), 'WARN', 'INFO')),
      'max_registration_load_ts', t.max_ts,
      'threshold_hours', 48
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select max(registration_load_ts) as max_ts
    from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'RECONCILIATION_SILVER_CLEAN_VS_GOLD_FACT_COUNTS'                                         as check_name,
    'EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN vs EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION'        as table_name,
    null                                                                                     as column_name,
    'CROSS_LAYER_RECONCILIATION'                                                             as check_type,
    t.silver_clean                                                                           as records_checked,
    abs(t.silver_clean - t.gold_fact)                                                        as records_failed,
    iff(t.silver_clean = 0, null, (t.silver_clean - abs(t.silver_clean - t.gold_fact)) / t.silver_clean * 100) as pct_pass,
    object_construct(
      'layer','CROSS_LAYER',
      'status', iff(t.silver_clean = t.gold_fact, 'PASS', 'FAIL'),
      'severity', iff(t.silver_clean = t.gold_fact, 'INFO', 'ERROR'),
      'silver_clean_count', t.silver_clean,
      'gold_fact_count', t.gold_fact
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      (select count(*) from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN)                         as silver_clean,
      (select count(*) from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION)                             as gold_fact
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'RECONCILIATION_SILVER_STANDARDIZED_SPLIT'                                                as check_name,
    'EV_DEMO_CC.SILVER.EV_REGISTRATIONS_STANDARDIZED split'                                  as table_name,
    null                                                                                     as column_name,
    'CROSS_LAYER_RECONCILIATION'                                                             as check_type,
    t.standardized                                                                           as records_checked,
    abs(t.standardized - (t.clean + t.quarantine))                                            as records_failed,
    iff(t.standardized = 0, null, (t.standardized - abs(t.standardized - (t.clean + t.quarantine))) / t.standardized * 100) as pct_pass,
    object_construct(
      'layer','SILVER',
      'status', iff(t.standardized = (t.clean + t.quarantine), 'PASS', 'FAIL'),
      'severity', iff(t.standardized = (t.clean + t.quarantine), 'INFO', 'ERROR'),
      'standardized_count', t.standardized,
      'clean_count', t.clean,
      'quarantine_count', t.quarantine
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      (select count(*) from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_STANDARDIZED)                  as standardized,
      (select count(*) from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN)                         as clean,
      (select count(*) from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_QUARANTINE)                    as quarantine
  ) t;

  insert into EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
    (check_name, table_name, column_name, check_type, records_checked, records_failed, pct_pass, details, run_id)
  select
    'LINEAGE_FACT_TO_BRONZE_ROW_HASH_MATCH'                                                   as check_name,
    'EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION -> EV_DEMO_CC.BRONZE.RAW_EV_RECORDS'                as table_name,
    null                                                                                     as column_name,
    'LINEAGE_AUDITABILITY'                                                                   as check_type,
    t.total                                                                                  as records_checked,
    t.failed                                                                                 as records_failed,
    iff(t.total = 0, null, (t.total - t.failed) / t.total * 100)                             as pct_pass,
    object_construct(
      'layer','CROSS_LAYER',
      'status', iff(t.failed = 0, 'PASS', 'FAIL'),
      'severity', iff(t.failed = 0, 'INFO', 'ERROR'),
      'failed_reason', 'missing bronze record and/or row hash mismatch'
    )                                                                                        as details,
    :v_run_id                                                                                as run_id
  from (
    select
      (select count(*) from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION)                             as total,
      (select count(*)
         from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
         left join EV_DEMO_CC.BRONZE.RAW_EV_RECORDS b
           on f.bronze_record_id = b.record_id
        where b.record_id is null
           or coalesce(f.source_file, '<<NULL>>') <> coalesce(b.source_file, '<<NULL>>')
           or coalesce(f.bronze_row_hash, '<<NULL>>') <> coalesce(b.row_hash, '<<NULL>>')
      )                                                                                      as failed
  ) t;

  return object_construct('run_id', v_run_id);
end;
$$;

create or replace view EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_LATEST_V
as
select
  check_name,
  check_type,
  table_name,
  column_name,
  details:"layer"::string                                                                as layer,
  details:"status"::string                                                               as status,
  details:"severity"::string                                                             as severity,
  records_checked,
  records_failed,
  pct_pass,
  checked_at,
  run_id,
  details
from EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_RESULTS
qualify row_number() over (partition by check_name order by checked_at desc, dq_id desc) = 1;

create or replace alert EV_DEMO_CC.GOVERNANCE.ALERT_DQ_FAILED_OR_WARN
  warehouse = EV_DEMO_CC_WH
  schedule = '15 minutes'
  if (exists (
    select 1
    from EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_LATEST_V
    where status in ('FAIL','WARN')
      and checked_at >= dateadd('hour', -2, current_timestamp())
  ))
  then
    insert into EV_DEMO_CC.GOVERNANCE.PIPELINE_AUDIT
      (pipeline_name, step_name, status, rows_affected, error_message, completed_at)
    select
      'DATA_QUALITY'                                                                      as pipeline_name,
      'ALERT_DQ_FAILED_OR_WARN'                                                           as step_name,
      'TRIGGERED'                                                                         as status,
      (select count(*) from EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_LATEST_V where status in ('FAIL','WARN')) as rows_affected,
      (select listagg(check_name || ':' || status, ', ')
         from EV_DEMO_CC.GOVERNANCE.DATA_QUALITY_LATEST_V
        where status in ('FAIL','WARN'))                                                  as error_message,
      current_timestamp()                                                                  as completed_at;

-- To enable the alert:
-- alter alert EV_DEMO_CC.GOVERNANCE.ALERT_DQ_FAILED_OR_WARN resume;
