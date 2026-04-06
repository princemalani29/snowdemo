/*==========================================================================
  02_silver_transform.sql
  Silver layer: three Dynamic Tables that progressively refine Bronze data.

  Design
  ──────
  1. SILVER.EV_REGISTRATIONS_STANDARDIZED  (DT — DOWNSTREAM lag)
     Parses the VARIANT raw_record into typed columns, trims and upper-cases
     text fields, and tags every row with an ARRAY of data-quality issues
     found during parsing.  No rows are dropped here — all records survive.

  2. SILVER.EV_REGISTRATIONS_CLEAN  (DT — 60 min lag, drives the chain)
     Keeps only rows with zero quality issues and deduplicates on the
     natural business key (VIN + DOL_VEHICLE_ID) using QUALIFY ROW_NUMBER,
     preferring the most-recently-loaded record.

  3. SILVER.EV_REGISTRATIONS_QUARANTINE  (DT — DOWNSTREAM lag)
     Captures every row that had at least one quality issue, along with the
     issue descriptions, for review and remediation.

  Positional field mapping
  ────────────────────────
  Bronze raw_record is a Socrata-style JSON *array*, not an object.
  Socrata row arrays begin with system metadata columns (sid, id, position,
  created_at, … ) in positions 0-8, followed by the business columns.
  The mapping below assumes the WA DOL EV Population dataset layout:

    Index  Column
    ─────  ────────────────────────────────────────────
      0    sid  (Socrata internal — ignored)
      1    id   (Socrata internal — ignored)
      2    position (Socrata internal — ignored)
      3    created_at (Socrata — ignored)
      4    created_meta (Socrata — ignored)
      5    updated_at (Socrata — ignored)
      6    updated_meta (Socrata — ignored)
      7    meta (Socrata — ignored)
      8    VIN (1-10)
      9    County
     10    City
     11    State
     12    Postal Code
     13    Model Year
     14    Make
     15    Model
     16    Electric Vehicle Type
     17    CAFV Eligibility
     18    Electric Range
     19    Base MSRP
     20    Legislative District
     21    DOL Vehicle ID
     22    Vehicle Location
     23    Electric Utility
     24    2020 Census Tract

  If the actual file layout differs, adjust the index constants below.

  Prerequisite: 00_setup.sql and 01_bronze_ingest.sql.
==========================================================================*/

use database EV_DEMO_CC;
use schema   SILVER;

-----------------------------------------------------------------------
-- 1. STANDARDIZED — parse, type, normalize, tag quality issues
--    TARGET_LAG = DOWNSTREAM so it refreshes only when the clean or
--    quarantine tables downstream need data.
-----------------------------------------------------------------------
create or replace dynamic table EV_DEMO_CC.SILVER.EV_REGISTRATIONS_STANDARDIZED
    target_lag = DOWNSTREAM
    warehouse  = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'Typed and standardized EV registrations with row-level DQ flags'
as
with parsed as (
    select
        r.record_id                                              as bronze_record_id,
        r.doc_id,
        r.source_file,
        r.load_ts                                                as bronze_load_ts,

        sha2(coalesce(trim(r.raw_record[8]::string), '')
            || '|' || coalesce(trim(r.raw_record[21]::string), ''), 256)  as registration_business_key,

        array_size(r.raw_record)                                     as source_array_length,

        -- ── Positional extraction (business columns start at index 8) ──
        nullif(trim(r.raw_record[8]::string), '')                as vin_prefix,
        nullif(trim(r.raw_record[9]::string), '')                as county,
        nullif(trim(r.raw_record[10]::string), '')               as city,
        upper(nullif(trim(r.raw_record[11]::string), ''))        as state,
        nullif(trim(r.raw_record[12]::string), '')               as postal_code,
        try_cast(r.raw_record[13]::string as int)                as model_year,
        upper(nullif(trim(r.raw_record[14]::string), ''))        as make,
        upper(nullif(trim(r.raw_record[15]::string), ''))        as model,
        upper(nullif(trim(r.raw_record[16]::string), ''))        as ev_type,
        upper(nullif(trim(r.raw_record[17]::string), ''))        as cafv_eligibility,
        try_cast(r.raw_record[18]::string as int)                as electric_range,
        try_cast(r.raw_record[19]::string as number(12,2))       as base_msrp,
        nullif(trim(r.raw_record[20]::string), '')               as legislative_district,
        nullif(trim(r.raw_record[21]::string), '')               as dol_vehicle_id,
        nullif(trim(r.raw_record[22]::string), '')               as vehicle_location,
        nullif(trim(r.raw_record[23]::string), '')               as electric_utility,
        nullif(trim(r.raw_record[24]::string), '')               as census_tract_2020,

        -- ── EV type indicator flags ──
        iff(upper(nullif(trim(r.raw_record[16]::string), '')) = 'BATTERY ELECTRIC VEHICLE (BEV)',
            true, false)                                           as is_bev,
        iff(upper(nullif(trim(r.raw_record[16]::string), '')) = 'PLUG-IN HYBRID ELECTRIC VEHICLE (PHEV)',
            true, false)                                           as is_phev,

        r.row_hash                                               as bronze_row_hash
    from EV_DEMO_CC.BRONZE.RAW_EV_RECORDS r
)
select
    *,

    -- ── Per-row data quality issues (empty array = clean) ─────
    array_compact(array_construct(
        iff(source_array_length < 25,
            'SHORT_SOURCE_ROW', null),
        iff(vin_prefix is null or length(vin_prefix) < 3,
            'MISSING_OR_SHORT_VIN', null),
        iff(dol_vehicle_id is null,
            'MISSING_DOL_VEHICLE_ID', null),
        iff(model_year is null,
            'INVALID_MODEL_YEAR', null),
        iff(model_year is not null and (model_year < 1990 or model_year > year(current_date()) + 2),
            'MODEL_YEAR_OUT_OF_RANGE', null),
        iff(make is null,
            'MISSING_MAKE', null),
        iff(model is null,
            'MISSING_MODEL', null),
        iff(state is null,
            'MISSING_STATE', null),
        iff(ev_type is null,
            'MISSING_EV_TYPE', null),
        iff(ev_type is not null
            and ev_type not in ('BATTERY ELECTRIC VEHICLE (BEV)',
                               'PLUG-IN HYBRID ELECTRIC VEHICLE (PHEV)'),
            'INVALID_EV_TYPE', null),
        iff(electric_range is not null and electric_range < 0,
            'NEGATIVE_ELECTRIC_RANGE', null),
        iff(base_msrp is not null and base_msrp < 0,
            'NEGATIVE_BASE_MSRP', null)
    )) as dq_issues,

    array_size(array_compact(array_construct(
        iff(source_array_length < 25,
            'SHORT_SOURCE_ROW', null),
        iff(vin_prefix is null or length(vin_prefix) < 3,
            'MISSING_OR_SHORT_VIN', null),
        iff(dol_vehicle_id is null,
            'MISSING_DOL_VEHICLE_ID', null),
        iff(model_year is null,
            'INVALID_MODEL_YEAR', null),
        iff(model_year is not null and (model_year < 1990 or model_year > year(current_date()) + 2),
            'MODEL_YEAR_OUT_OF_RANGE', null),
        iff(make is null,
            'MISSING_MAKE', null),
        iff(model is null,
            'MISSING_MODEL', null),
        iff(state is null,
            'MISSING_STATE', null),
        iff(ev_type is null,
            'MISSING_EV_TYPE', null),
        iff(ev_type is not null
            and ev_type not in ('BATTERY ELECTRIC VEHICLE (BEV)',
                               'PLUG-IN HYBRID ELECTRIC VEHICLE (PHEV)'),
            'INVALID_EV_TYPE', null),
        iff(electric_range is not null and electric_range < 0,
            'NEGATIVE_ELECTRIC_RANGE', null),
        iff(base_msrp is not null and base_msrp < 0,
            'NEGATIVE_BASE_MSRP', null)
    ))) as dq_issue_count

from parsed;

-----------------------------------------------------------------------
-- 2. CLEAN — rows with zero DQ issues, deduplicated
--    Dedup rule: per (vin_prefix, dol_vehicle_id) keep the latest
--    Bronze load.  This is the main table downstream Gold reads.
-----------------------------------------------------------------------
create or replace dynamic table EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN
    target_lag   = '60 minutes'
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'Clean, deduplicated EV registrations ready for Gold modeling'
as
select *
from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_STANDARDIZED
where dq_issue_count = 0
qualify row_number() over (
    partition by vin_prefix, dol_vehicle_id
    order by bronze_load_ts desc, bronze_record_id desc
) = 1;

-----------------------------------------------------------------------
-- 3. QUARANTINE — rows that failed at least one quality check
--    Analysts / ops can query this to triage bad records.
-----------------------------------------------------------------------
create or replace dynamic table EV_DEMO_CC.SILVER.EV_REGISTRATIONS_QUARANTINE
    target_lag = DOWNSTREAM
    warehouse  = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'EV registrations that failed one or more data quality checks'
as
select *
from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_STANDARDIZED
where dq_issue_count > 0;
