# EV_DEMO_CC Architecture (Interview-Ready)

## Business goal and dataset shape

**Business goal:** Deliver a Snowflake-native EV population analytics solution that turns semi-structured registration data into trusted, business-ready insights (adoption trends, market share by make, CAFV eligibility) and makes them available via dashboards, secure sharing, and natural-language querying (Cortex Analyst).

**Dataset shape:** The source is a Socrata-style JSON export where each business row is a **positional array** (not an object). That drives two key design choices:
- Bronze preserves raw payloads and row arrays in `VARIANT` for replayability.
- Silver uses an explicit positional mapping (`raw_record[index]`) to type and standardize columns.

## Target architecture and end-to-end data flow

```
External Stage (JSON)
  → BRONZE.RAW_EV_DOCUMENTS  (raw payload per source file row)
  → BRONZE.RAW_EV_RECORDS    (row-level VARIANT arrays + SHA2 hashes)
  → SILVER.EV_REGISTRATIONS_STANDARDIZED (typed + DQ issues per row)
  → SILVER.EV_REGISTRATIONS_CLEAN        (DQ-passed + deduplicated)
  → GOLD star schema (DIM_LOCATION, DIM_VEHICLE, FACT_EV_REGISTRATION)
  → GOLD aggregate marts (AGG_*)
  → SEMANTIC staged YAML model (MODEL_STAGE) → Cortex Analyst → Streamlit Chat
  → Secure share over curated secure views (+ optional open table formats)
```

### Schema responsibilities

| Schema | Responsibility | Key objects (examples) |
|---|---|---|
| BRONZE | Preserve raw source fidelity + lineage | `RAW_EV_DOCUMENTS`, `RAW_EV_RECORDS` |
| SILVER | Standardize, type, validate, deduplicate, quarantine | `EV_REGISTRATIONS_STANDARDIZED`, `EV_REGISTRATIONS_CLEAN`, `EV_REGISTRATIONS_QUARANTINE` |
| GOLD | Business-ready star schema + aggregate marts | `DIM_LOCATION`, `DIM_VEHICLE`, `FACT_EV_REGISTRATION`, `AGG_*` |
| GOVERNANCE | Pipeline audit + centralized data quality monitoring | `PIPELINE_AUDIT`, `DATA_QUALITY_RESULTS`, `DATA_QUALITY_LATEST_V`, `RUN_DATA_QUALITY_CHECKS` |
| SEMANTIC | Staged Cortex Analyst YAML + semantic access pattern | `MODEL_STAGE` (YAML in stage), helper SQL for listing/validation |

## Why Snowflake-native features were chosen

- **VARIANT (Bronze):** retains source fidelity and supports replay/debugging without early schema lock-in.
- **SQL stored procedures (Bronze/Governance):** compact deployment unit for ingest/flatten and centralized DQ execution.
- **Dynamic Tables (Silver/Gold):** declarative transformation layer with managed refresh and dependency chaining.
- **Tasks (Orchestration):** simple scheduling and downstream dependency wiring around ingest → refresh → DQ.
- **Secure views + Secure Data Sharing:** least-privilege, contract-friendly sharing boundary over curated Gold outputs.
- **Cortex Analyst semantic model (YAML staged in Snowflake):** business-friendly text-to-SQL layer for the Gold star schema.
- **Streamlit in Snowflake:** UI runs where the data and auth context live; easy demo and operationalization.

## Alternatives and trade-offs considered

- **Dynamic Tables vs Tasks-only ELT:**
  - Dynamic Tables reduce orchestration complexity and keep transformations declarative.
  - Tasks-only ELT offers maximum control but increases operational overhead and maintenance.

- **Share tables vs share secure views:**
  - Secure views are better for contracts, column allowlists, and stable interfaces.
  - Sharing base tables is simpler but harder to govern and evolve safely.

- **Expose Silver vs Gold externally:**
  - Silver contains technical artifacts (DQ fields, quarantine patterns) and is not a stable business contract.
  - Gold is the intended consumer boundary (clear grain, business-friendly naming).

## Data quality strategy

DQ is implemented in two complementary ways:

1) **Row-level DQ tagging in Silver** (`SILVER.EV_REGISTRATIONS_STANDARDIZED`)
- Type validation via `TRY_CAST`.
- Completeness and business rule checks.
- Shape check for short source arrays.
- Domain validation (e.g., invalid EV type).
- Output fields: `DQ_ISSUES` (ARRAY) and `DQ_ISSUE_COUNT`.

2) **Centralized DQ procedure in Governance** (`GOVERNANCE.RUN_DATA_QUALITY_CHECKS`)
- Writes standardized results into `GOVERNANCE.DATA_QUALITY_RESULTS` (with `status`/`severity` in `details`).
- Monitored via `GOVERNANCE.DATA_QUALITY_LATEST_V` and an alert pattern (`ALERT_DQ_FAILED_OR_WARN`).
- Coverage includes:
  - schema/type validation
  - completeness
  - uniqueness
  - referential integrity (Gold fact → dims)
  - business rules
  - freshness
  - cross-layer reconciliation
  - lineage/auditability validation

## Orchestration approach

Orchestration is Snowflake-native using **Tasks** and **SQL procedures**:

- Root ingest task on a 6-hour UTC cron schedule calls `BRONZE.SP_INGEST_RAW_DOCUMENTS()`.
- Downstream tasks:
  - Bronze flatten: `BRONZE.SP_FLATTEN_RAW_RECORDS()`
  - Serving refresh: `GOVERNANCE.SP_REFRESH_SERVING_LAYER()` (refreshes key Silver and Gold dynamic tables in order and logs one audit row per run)
  - DQ run: `call EV_DEMO_CC.GOVERNANCE.RUN_DATA_QUALITY_CHECKS(null);`

Tasks are intentionally **left suspended by default** until manual validation.

## Open table format strategy

**Recommendation:** Publish **Gold** through open table formats (e.g., Iceberg) when interoperability is required.

Why Gold:
- Gold is typed, deduplicated, and business-grained (stable contract).
- Bronze/Silver include raw arrays and technical artifacts that are not consumer-friendly.

Implementation is environment-specific (external volume, base location, catalog strategy). The project provides templates and placeholders rather than hard-coding cloud-specific configuration.

## Secure sharing approach

- Create **secure views** over curated Gold objects (dims + aggregates by default).
- Grant access via a **database role** (least privilege).
- Attach the database role to a **Snowflake share** and add consumer accounts per contract.

A deliberate default is to avoid sharing the detailed row-level fact view unless explicitly approved (separate contract role/view definitions).

## Cost considerations

Primary cost drivers:
- Warehouse compute for task execution and dynamic table refresh.
- Refresh cadence (target lag) and refresh mode.
- Dashboard query patterns (pre-aggregates reduce repeated heavy queries).

Practical controls:
- right-size the warehouse (dev vs prod)
- tune dynamic table lags
- prefer pre-aggregated marts for common dashboards

## CI/CD considerations

A production translation would:
- store `/sql`, `/semantic_model`, and `/streamlit_app` in Git
- run SQL compilation checks and automated DQ checks in CI
- promote through dev → test → prod with parameterized environment values
- version semantic model YAML and shared views as contract artifacts

## Production hardening roadmap

1) **Incremental performance improvements**
- enable change tracking where appropriate
- optimize dynamic table refresh behavior and query patterns

2) **Contract hardening for sharing**
- replace `SELECT *` in shared views with explicit allowlists
- create per-consumer roles/shares and versioned view contracts

3) **Operational maturity**
- integrate alert routing (email/webhook) and runbooks
- define SLOs for freshness and DQ severity

4) **Interoperability**
- formalize Iceberg publishing cadence, retention, and governance
- publish only curated Gold contract tables for cross-platform use
