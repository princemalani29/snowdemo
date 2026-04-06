-- 03_gold_model.sql
-- Gold layer: dimensional marts and business-ready aggregates for BI + sharing.

use database EV_DEMO_CC;
use schema   GOLD;

-----------------------------------------------------------------------
-- 1. DIM_LOCATION — one row per unique reporting location
-----------------------------------------------------------------------
create or replace dynamic table EV_DEMO_CC.GOLD.DIM_LOCATION
    target_lag   = '60 minutes'
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'Location dimension (state/county/city/postal and related attributes)'
as
select distinct
    sha2(
        coalesce(state, '')
        || '|' || coalesce(county, '')
        || '|' || coalesce(city, '')
        || '|' || coalesce(postal_code, '')
        || '|' || coalesce(legislative_district, '')
        || '|' || coalesce(census_tract_2020, '')
        || '|' || coalesce(electric_utility, '')
        || '|' || coalesce(vehicle_location, ''),
        256
    )                                                       as location_sk,

    state                                                   as state,
    county                                                  as county,
    city                                                    as city,
    postal_code                                             as postal_code,
    legislative_district                                    as legislative_district,
    census_tract_2020                                       as census_tract_2020,
    electric_utility                                        as electric_utility,
    vehicle_location                                        as vehicle_location

from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN;

-----------------------------------------------------------------------
-- 2. DIM_VEHICLE — one row per unique vehicle description
-----------------------------------------------------------------------
create or replace dynamic table EV_DEMO_CC.GOLD.DIM_VEHICLE
    target_lag   = '60 minutes'
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'Vehicle dimension (model year/make/model/EV type)'
as
select distinct
    sha2(
        coalesce(to_varchar(model_year), '')
        || '|' || coalesce(make, '')
        || '|' || coalesce(model, '')
        || '|' || coalesce(ev_type, ''),
        256
    )                                                       as vehicle_sk,

    model_year                                              as model_year,
    make                                                    as make,
    model                                                   as model,
    ev_type                                                 as ev_type,
    is_bev                                                  as is_bev,
    is_phev                                                 as is_phev

from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN;

-----------------------------------------------------------------------
-- 3. FACT_EV_REGISTRATION — one row per (VIN prefix + DOL vehicle id)
-----------------------------------------------------------------------
create or replace dynamic table EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION
    target_lag   = '60 minutes'
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'EV registration fact. Grain: 1 row per deduplicated registered vehicle (VIN prefix + DOL vehicle id) after Silver DQ filters.'
as
select
    registration_business_key                               as registration_sk,

    sha2(
        coalesce(state, '')
        || '|' || coalesce(county, '')
        || '|' || coalesce(city, '')
        || '|' || coalesce(postal_code, '')
        || '|' || coalesce(legislative_district, '')
        || '|' || coalesce(census_tract_2020, '')
        || '|' || coalesce(electric_utility, '')
        || '|' || coalesce(vehicle_location, ''),
        256
    )                                                       as location_sk,

    sha2(
        coalesce(to_varchar(model_year), '')
        || '|' || coalesce(make, '')
        || '|' || coalesce(model, '')
        || '|' || coalesce(ev_type, ''),
        256
    )                                                       as vehicle_sk,

    vin_prefix                                              as vin_prefix,
    dol_vehicle_id                                          as dol_vehicle_id,

    bronze_record_id                                        as bronze_record_id,
    source_file                                             as source_file,
    bronze_row_hash                                         as bronze_row_hash,

    bronze_load_ts                                          as registration_load_ts,
    to_date(bronze_load_ts)                                 as registration_snapshot_date,

    cafv_eligibility                                        as cafv_eligibility,

    electric_range                                          as electric_range_miles,
    base_msrp                                               as base_msrp_usd,

    1                                                       as registered_vehicle_count

from EV_DEMO_CC.SILVER.EV_REGISTRATIONS_CLEAN;

-----------------------------------------------------------------------
-- 4. AGGREGATES — lightweight marts for common dashboard questions
-----------------------------------------------------------------------

create or replace dynamic table EV_DEMO_CC.GOLD.AGG_EV_POPULATION_BY_MODEL_YEAR
    target_lag   = DOWNSTREAM
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'EV population by model year (by state)'
as
select
    f.registration_snapshot_date                            as snapshot_date,
    l.state                                                 as state,
    v.model_year                                            as model_year,

    sum(f.registered_vehicle_count)                         as registered_vehicles,
    sum(iff(v.is_bev, f.registered_vehicle_count, 0))       as bev_registrations,
    sum(iff(v.is_phev, f.registered_vehicle_count, 0))      as phev_registrations

from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
join EV_DEMO_CC.GOLD.DIM_LOCATION l
  on f.location_sk = l.location_sk
join EV_DEMO_CC.GOLD.DIM_VEHICLE v
  on f.vehicle_sk = v.vehicle_sk
group by 1, 2, 3;

create or replace dynamic table EV_DEMO_CC.GOLD.AGG_EV_REGISTRATIONS_BY_SNAPSHOT
    target_lag   = DOWNSTREAM
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'Registrations by ingestion snapshot date (by state)'
as
select
    f.registration_snapshot_date                            as snapshot_date,
    l.state                                                 as state,

    sum(f.registered_vehicle_count)                         as registered_vehicles,
    sum(iff(v.is_bev, f.registered_vehicle_count, 0))       as bev_registrations,
    sum(iff(v.is_phev, f.registered_vehicle_count, 0))      as phev_registrations

from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
join EV_DEMO_CC.GOLD.DIM_LOCATION l
  on f.location_sk = l.location_sk
join EV_DEMO_CC.GOLD.DIM_VEHICLE v
  on f.vehicle_sk = v.vehicle_sk
group by 1, 2;

create or replace dynamic table EV_DEMO_CC.GOLD.AGG_EV_ADOPTION_BY_REGION
    target_lag   = DOWNSTREAM
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'Adoption by region (state/county)'
as
select
    f.registration_snapshot_date                            as snapshot_date,
    l.state                                                 as state,
    l.county                                                as county,

    sum(f.registered_vehicle_count)                         as registered_vehicles,
    sum(iff(v.is_bev, f.registered_vehicle_count, 0))       as bev_registrations,
    sum(iff(v.is_phev, f.registered_vehicle_count, 0))      as phev_registrations,
    avg(f.electric_range_miles)                             as avg_electric_range_miles

from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
join EV_DEMO_CC.GOLD.DIM_LOCATION l
  on f.location_sk = l.location_sk
join EV_DEMO_CC.GOLD.DIM_VEHICLE v
  on f.vehicle_sk = v.vehicle_sk
group by 1, 2, 3;

create or replace dynamic table EV_DEMO_CC.GOLD.AGG_MAKE_MARKET_SHARE
    target_lag   = DOWNSTREAM
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'Market share by make (within state)'
as
select
    f.registration_snapshot_date                            as snapshot_date,
    l.state                                                 as state,
    v.make                                                  as make,

    sum(f.registered_vehicle_count)                         as registered_vehicles,
    round(
        sum(f.registered_vehicle_count)
        / nullif(sum(sum(f.registered_vehicle_count)) over (partition by f.registration_snapshot_date, l.state), 0)
        * 100,
        2
    )                                                       as market_share_pct

from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
join EV_DEMO_CC.GOLD.DIM_LOCATION l
  on f.location_sk = l.location_sk
join EV_DEMO_CC.GOLD.DIM_VEHICLE v
  on f.vehicle_sk = v.vehicle_sk
group by 1, 2, 3;

create or replace dynamic table EV_DEMO_CC.GOLD.AGG_CAFV_ELIGIBILITY_SUMMARY
    target_lag   = DOWNSTREAM
    warehouse    = EV_DEMO_CC_WH
    refresh_mode = auto
    initialize   = on_create
    comment = 'CAFV eligibility summary (distribution by state)'
as
select
    f.registration_snapshot_date                            as snapshot_date,
    l.state                                                 as state,
    f.cafv_eligibility                                      as cafv_eligibility,

    sum(f.registered_vehicle_count)                         as registered_vehicles,
    round(
        sum(f.registered_vehicle_count)
        / nullif(sum(sum(f.registered_vehicle_count)) over (partition by f.registration_snapshot_date, l.state), 0)
        * 100,
        2
    )                                                       as pct_of_state

from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f
join EV_DEMO_CC.GOLD.DIM_LOCATION l
  on f.location_sk = l.location_sk
group by 1, 2, 3;
