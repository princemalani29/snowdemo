/*==========================================================================
  01_bronze_ingest.sql
  Bronze layer: raw document landing and row-level flattening with lineage.

  Design notes
  ─────────────
  • Two tables keep document-level and row-level raw data separate:
      RAW_EV_DOCUMENTS  – one row per loaded source document payload
      RAW_EV_RECORDS    – one row per raw business row, still stored as VARIANT

  • Socrata JSON exports wrap business rows inside an outer array.
    The ingest procedure stores the full source payload first; the flatten
    procedure then uses LATERAL FLATTEN to explode each payload into
    individual source rows.

  • Lineage columns (source_file, load_ts, doc_hash / row_hash) appear in
    Bronze so downstream data can be traced back to its origin file.

  • Rerun safety:
      – Ingest uses COPY INTO with Snowflake load-history behavior to avoid
        reloading previously processed files under normal staged-load patterns.
      – Flatten uses MERGE on (doc_id, row_index) so repeat runs do not
        duplicate raw rows.

  Prerequisite: run 00_setup.sql first and create BRONZE.RAW_EV_STAGE.
==========================================================================*/

use database EV_DEMO_CC;
use schema BRONZE;

create table if not exists RAW_EV_DOCUMENTS (
    doc_id        number autoincrement comment 'Surrogate key for the loaded source payload',
    source_file   string               comment 'Stage path of the source file',
    load_ts       timestamp_ntz default current_timestamp()
                                    comment 'When the source payload was loaded',
    file_row_num  number               comment 'Row number reported by staged file metadata',
    raw_doc       variant              comment 'Original JSON payload stored as received',
    doc_hash      string               comment 'SHA-256 hash of the raw payload'
)
comment = 'Document-level raw landing table for EV population source payloads';

create table if not exists RAW_EV_RECORDS (
    record_id     number autoincrement comment 'Surrogate key for each raw row',
    doc_id        number               comment 'Logical parent key to RAW_EV_DOCUMENTS',
    row_index     number               comment 'Position of this row within the outer array',
    source_file   string               comment 'Inherited source file path',
    load_ts       timestamp_ntz default current_timestamp()
                                    comment 'When the raw row was materialized',
    raw_record    variant              comment 'Single raw source row stored as VARIANT',
    row_hash      string               comment 'SHA-256 hash of the raw row'
)
comment = 'Row-level raw EV records flattened from document-level source payloads';

create or replace procedure SP_INGEST_RAW_DOCUMENTS()
returns string
language sql
execute as caller
as
$$
begin
    copy into EV_DEMO_CC.BRONZE.RAW_EV_DOCUMENTS (
        source_file,
        file_row_num,
        raw_doc,
        doc_hash
    )
    from (
        select
            metadata$filename::string,
            metadata$file_row_number::number,
            $1,
            sha2(to_varchar($1), 256)
        from @EV_DEMO_CC.BRONZE.RAW_EV_STAGE
    )
    file_format = (format_name = 'EV_DEMO_CC.BRONZE.JSON_DOC_FF')
    on_error = 'CONTINUE';

    let rows_loaded number := sqlrowcount;

    insert into EV_DEMO_CC.GOVERNANCE.PIPELINE_AUDIT (
        pipeline_name,
        step_name,
        step_status,
        row_count,
        details
    )
    values (
        'EV_POPULATION_PIPELINE',
        'BRONZE_INGEST_RAW_DOCUMENTS',
        iff(:rows_loaded > 0, 'SUCCEEDED', 'NO_NEW_FILES'),
        :rows_loaded,
        object_construct(
            'target_table', 'EV_DEMO_CC.BRONZE.RAW_EV_DOCUMENTS',
            'stage_name', 'EV_DEMO_CC.BRONZE.RAW_EV_STAGE'
        )
    );

    return 'Documents ingested: ' || :rows_loaded::string;
end;
$$;

create or replace procedure SP_FLATTEN_RAW_RECORDS()
returns string
language sql
execute as caller
as
$$
begin
    merge into EV_DEMO_CC.BRONZE.RAW_EV_RECORDS as tgt
    using (
        select
            d.doc_id,
            f.index::number as row_index,
            d.source_file,
            f.value as raw_record,
            sha2(to_varchar(f.value), 256) as row_hash
        from EV_DEMO_CC.BRONZE.RAW_EV_DOCUMENTS d,
             lateral flatten(input => d.raw_doc) f
    ) as src
    on  tgt.doc_id = src.doc_id
    and tgt.row_index = src.row_index
    when not matched then insert (
        doc_id,
        row_index,
        source_file,
        raw_record,
        row_hash
    )
    values (
        src.doc_id,
        src.row_index,
        src.source_file,
        src.raw_record,
        src.row_hash
    );

    let rows_merged number := sqlrowcount;

    insert into EV_DEMO_CC.GOVERNANCE.PIPELINE_AUDIT (
        pipeline_name,
        step_name,
        step_status,
        row_count,
        details
    )
    values (
        'EV_POPULATION_PIPELINE',
        'BRONZE_FLATTEN_RAW_RECORDS',
        iff(:rows_merged > 0, 'SUCCEEDED', 'NO_NEW_RECORDS'),
        :rows_merged,
        object_construct(
            'target_table', 'EV_DEMO_CC.BRONZE.RAW_EV_RECORDS',
            'source_table', 'EV_DEMO_CC.BRONZE.RAW_EV_DOCUMENTS'
        )
    );

    return 'Records flattened/merged: ' || :rows_merged::string;
end;
$$;
