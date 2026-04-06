-- 06_open_formats_and_sharing.sql
-- Secure views, data sharing configuration, and open table format templates.

use database EV_DEMO_CC;
use schema   GOLD;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_DIM_LOCATION_V as
select *
from EV_DEMO_CC.GOLD.DIM_LOCATION;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_DIM_VEHICLE_V as
select *
from EV_DEMO_CC.GOLD.DIM_VEHICLE;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_FACT_EV_REGISTRATION_V as
select *
from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_AGG_EV_POPULATION_BY_MODEL_YEAR_V as
select *
from EV_DEMO_CC.GOLD.AGG_EV_POPULATION_BY_MODEL_YEAR;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_AGG_EV_REGISTRATIONS_BY_SNAPSHOT_V as
select *
from EV_DEMO_CC.GOLD.AGG_EV_REGISTRATIONS_BY_SNAPSHOT;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_AGG_EV_ADOPTION_BY_REGION_V as
select *
from EV_DEMO_CC.GOLD.AGG_EV_ADOPTION_BY_REGION;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_AGG_MAKE_MARKET_SHARE_V as
select *
from EV_DEMO_CC.GOLD.AGG_MAKE_MARKET_SHARE;

create or replace secure view EV_DEMO_CC.GOLD.SHARE_AGG_CAFV_ELIGIBILITY_SUMMARY_V as
select *
from EV_DEMO_CC.GOLD.AGG_CAFV_ELIGIBILITY_SUMMARY;

create database role if not exists EV_DEMO_CC.DBR_GOLD_SHARING;

grant usage on database EV_DEMO_CC to database role EV_DEMO_CC.DBR_GOLD_SHARING;
grant usage on schema EV_DEMO_CC.GOLD to database role EV_DEMO_CC.DBR_GOLD_SHARING;

grant select on view EV_DEMO_CC.GOLD.SHARE_DIM_LOCATION_V to database role EV_DEMO_CC.DBR_GOLD_SHARING;
grant select on view EV_DEMO_CC.GOLD.SHARE_DIM_VEHICLE_V to database role EV_DEMO_CC.DBR_GOLD_SHARING;
grant select on view EV_DEMO_CC.GOLD.SHARE_AGG_EV_POPULATION_BY_MODEL_YEAR_V to database role EV_DEMO_CC.DBR_GOLD_SHARING;
grant select on view EV_DEMO_CC.GOLD.SHARE_AGG_EV_REGISTRATIONS_BY_SNAPSHOT_V to database role EV_DEMO_CC.DBR_GOLD_SHARING;
grant select on view EV_DEMO_CC.GOLD.SHARE_AGG_EV_ADOPTION_BY_REGION_V to database role EV_DEMO_CC.DBR_GOLD_SHARING;
grant select on view EV_DEMO_CC.GOLD.SHARE_AGG_MAKE_MARKET_SHARE_V to database role EV_DEMO_CC.DBR_GOLD_SHARING;
grant select on view EV_DEMO_CC.GOLD.SHARE_AGG_CAFV_ELIGIBILITY_SUMMARY_V to database role EV_DEMO_CC.DBR_GOLD_SHARING;

-- Optional: enable detailed (row-level) fact access only for approved consumers
-- create database role if not exists EV_DEMO_CC.DBR_GOLD_FACT_SHARING;
-- grant usage on database EV_DEMO_CC to database role EV_DEMO_CC.DBR_GOLD_FACT_SHARING;
-- grant usage on schema EV_DEMO_CC.GOLD to database role EV_DEMO_CC.DBR_GOLD_FACT_SHARING;
-- grant select on view EV_DEMO_CC.GOLD.SHARE_FACT_EV_REGISTRATION_V to database role EV_DEMO_CC.DBR_GOLD_FACT_SHARING;
-- grant database role EV_DEMO_CC.DBR_GOLD_FACT_SHARING to share EV_DEMO_CC_GOLD_SHARE;

create share if not exists EV_DEMO_CC_GOLD_SHARE;

grant usage on database EV_DEMO_CC to share EV_DEMO_CC_GOLD_SHARE;
grant usage on schema EV_DEMO_CC.GOLD to share EV_DEMO_CC_GOLD_SHARE;


grant database role EV_DEMO_CC.DBR_GOLD_SHARING to share EV_DEMO_CC_GOLD_SHARE;

-- Consumer onboarding (replace placeholders)
-- alter share EV_DEMO_CC_GOLD_SHARE add accounts = (<CONSUMER_ACCOUNT_1>, <CONSUMER_ACCOUNT_2>);
-- alter share EV_DEMO_CC_GOLD_SHARE set comment = '<consumer-specific purpose / contract reference>';

-- Open table format (Iceberg) templates (environment-specific setup required)
-- 1) Create an EXTERNAL VOLUME and (optionally) a CATALOG INTEGRATION per your cloud + governance.
-- 2) Publish curated GOLD tables (recommended) instead of SILVER/BRONZE:
--    GOLD is typed, deduplicated, and business-grained, which is stable for cross-platform consumers.
--
-- Example (template): create a Snowflake-managed Iceberg table from the Gold fact
-- create or replace schema EV_DEMO_CC.GOLD_OPEN;
--
-- create or replace iceberg table EV_DEMO_CC.GOLD_OPEN.FACT_EV_REGISTRATION_ICEBERG (
--   registration_sk text,
--   location_sk text,
--   vehicle_sk text,
--   vin_prefix text,
--   dol_vehicle_id text,
--   bronze_record_id number,
--   source_file text,
--   bronze_row_hash text,
--   registration_load_ts timestamp_ntz,
--   registration_snapshot_date date,
--   cafv_eligibility text,
--   electric_range_miles number,
--   base_msrp_usd number(12,2),
--   registered_vehicle_count number
-- )
-- external_volume = '<EXTERNAL_VOLUME_NAME>'
-- base_location = '<BASE_LOCATION_PATH>'
-- as
-- select
--   registration_sk,
--   location_sk,
--   vehicle_sk,
--   vin_prefix,
--   dol_vehicle_id,
--   bronze_record_id,
--   source_file,
--   bronze_row_hash,
--   registration_load_ts,
--   registration_snapshot_date,
--   cafv_eligibility,
--   electric_range_miles,
--   base_msrp_usd,
--   registered_vehicle_count
-- from EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION;
