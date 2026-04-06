/*==========================================================================
  00_setup.sql
  Foundation objects for the EV Population Analytics project (EV_DEMO_CC)
  Safe to re-run.
==========================================================================*/

-- Run with a role that can create warehouses, databases, schemas, stages,
-- file formats, and governance tables.

create warehouse if not exists EV_DEMO_CC_WH
  warehouse_size = 'XSMALL'
  auto_suspend = 60
  auto_resume = true
  initially_suspended = true
  comment = 'Compute for EV_DEMO_CC pipelines, semantic analytics, and validation';

create database if not exists EV_DEMO_CC
  comment = 'EV Population Analytics demo built with Cortex Code in Snowsight';

use warehouse EV_DEMO_CC_WH;
use database EV_DEMO_CC;

create schema if not exists BRONZE
  comment = 'Raw ingestion layer preserving source fidelity and lineage';

create schema if not exists SILVER
  comment = 'Typed, validated, deduplicated, and quarantined records';

create schema if not exists GOLD
  comment = 'Business-ready dimensions, facts, and aggregate marts';

create schema if not exists GOVERNANCE
  comment = 'Pipeline audit and data quality monitoring objects';

create schema if not exists SEMANTIC
  comment = 'Semantic model assets for Cortex Analyst';

create file format if not exists BRONZE.JSON_DOC_FF
  type = json
  strip_outer_array = false
  compression = auto
  comment = 'Preserves raw JSON document structure for Bronze landing';

-- Storage integration must already exist before creating the external stage.
-- Replace the placeholders below with environment-specific values.
create or replace stage BRONZE.RAW_EV_STAGE
  url = 's3://my-ev-demo-bucket/raw/'
  storage_integration = S3_INT
  file_format = BRONZE.JSON_DOC_FF
  comment = 'External landing zone for raw EV population JSON files';

create stage if not exists SEMANTIC.MODEL_STAGE
  directory = (enable = true)
  comment = 'Stores semantic model YAML files for Cortex Analyst';

create or replace table GOVERNANCE.PIPELINE_AUDIT (
  audit_id number identity start 1 increment 1,
  pipeline_name string not null,
  step_name string not null,
  status string not null,
  rows_affected number,
  error_message string,
  started_at timestamp_ntz default current_timestamp() not null,
  completed_at timestamp_ntz,
  run_id string default uuid_string() not null
)
comment = 'Audit log for pipeline execution steps';

create or replace table GOVERNANCE.DATA_QUALITY_RESULTS (
  dq_id number identity start 1 increment 1,
  check_name string not null,
  table_name string not null,
  column_name string,
  check_type string not null,
  records_checked number,
  records_failed number,
  pct_pass float,
  details variant,
  checked_at timestamp_ntz default current_timestamp() not null,
  run_id string not null
)
comment = 'Centralized data quality check results across Bronze, Silver, and Gold';
