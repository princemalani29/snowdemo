# Cortex Code Workflow

## Purpose

This project was developed primarily in **Snowsight Workspaces** using **Cortex Code** as the day-to-day coding assistant to design, generate, validate, and iteratively refine a Snowflake-native EV population analytics solution (EV_DEMO_CC) using a medallion architecture (Bronze → Silver → Gold) plus Governance and Semantic layers.

## Workspace setup

- Created a Snowsight **Workspace** with a clear folder layout:
  - `/sql/` for layer SQL scripts (setup, ingest, transforms, marts, governance, orchestration, sharing, semantic helpers)
  - `/semantic_model/` for the Cortex Analyst YAML semantic model
  - `/streamlit_app/` for the Streamlit in Snowflake app
  - `/docs/` for architecture and workflow documentation
- Used a single Snowflake execution context (role/warehouse) for iterative development, relying on **fully qualified object names** (e.g., `EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION`) to keep scripts rerunnable.

## How Cortex Code was used (the loop)

1. **Generate** an initial, runnable version of a layer (SQL or Python).
2. **Validate** early and often:
   - SQL was validated incrementally before full execution, and object definitions were checked before broader pipeline runs..
   - Table schemas verified with `DESCRIBE TABLE` / `INFORMATION_SCHEMA` instead of assumptions.
3. **Refine** based on concrete feedback:
   - Snowsight query errors
   - unexpected schemas/column names
   - “does this match the business grain?” sanity checks
4. **Harden** for production-minded demos:
   - idempotent DDL patterns
   - lineage columns
   - DQ checks + alert pattern
   - secure sharing posture

## Layer-by-layer scaffolding and refinement

### 00_setup.sql (foundation)
Cortex Code scaffolded the database/warehouse/schemas. Human review was required to ensure:
- naming consistency across the project
- governance tables matched how later procedures and tasks would write audit/DQ results

### 01_bronze_ingest.sql (raw ingestion)
Cortex Code helped establish a Snowflake-native Bronze pattern:
- raw document landing + row-level flattening into `VARIANT`
- lineage (`source_file`, timestamps, `sha2` hashes)

### 02_silver_transform.sql (standardize/clean/quarantine)
Cortex Code was most effective at iterating on:
- typed parsing from array-style JSON (`raw_record[index]`)
- row-level DQ tagging via an issues array + issue count
- deduplication using `QUALIFY ROW_NUMBER()`

### 03_gold_model.sql (star schema + aggregates)
Cortex Code accelerated the first-pass model creation and subsequent “interview-friendly” cleanup:
- clearer grains (lean fact + conformed dimensions)
- aggregates updated to join dims after the fact was made lean

### 04_quality_checks.sql (centralized DQ)
Cortex Code helped implement a centralized DQ procedure and monitoring view, then align it with the project’s governance schema.
- Added coverage for schema/type, completeness, uniqueness, RI, business rules, freshness, reconciliation, and lineage.
- Added `severity` in `details` for monitoring.

### 05_orchestration.sql (tasks + refresh procedure)
Cortex Code scaffolded a Snowflake-native task chain and a serving-layer refresh procedure.
Human review ensured:
- task scheduling and dependency semantics were correct
- tasks stayed **suspended by default** until manually validated

### 06_open_formats_and_sharing.sql (secure sharing + OTF templates)
Cortex Code produced secure view + share scaffolding quickly.
Human review was crucial for:
- deciding what **not** to share by default (e.g., excluding the base fact view)
- avoiding `SELECT *` for real contracts (production should whitelist columns)

### 07_semantic_model.sql + semantic_model YAML (Cortex Analyst)
Cortex Code was effective at:
- mapping Gold fact/dims to a business-friendly semantic model
- adding synonyms and relationships for natural questions
- creating lightweight staging helpers for `SEMANTIC.MODEL_STAGE`

### Streamlit app
Cortex Code produced the first working dashboard + chat experience quickly.
Human review focused on:
- correctness and safety of the Analyst request/response handling
- avoiding duplicated prompts in the payload
- defensive UI rendering (empty dataframes, error handling)

## Where Cortex Code was especially effective

- **Boilerplate acceleration**: dynamic table patterns, DQ insert templates, task skeletons, secure share scaffolding.
- **Fast iteration**: taking concrete errors (“column doesn’t exist”, “task syntax”) and producing tight fixes.
- **Consistency**: applying naming/structure patterns across many files.

## Where human review was needed

- **Business grain decisions** (what a “registration” means; when to aggregate vs. dimension).
- **Security posture** (what to share by default; avoiding sensitive join keys; contract-based column allowlists).
- **Governance schema alignment** (ensuring setup tables matched what procedures/tasks write).
- **Operational semantics** (task scheduling details, dependency wiring, and what to suspend by default).

## Examples of real corrections/refinements made

- Replaced `md5` with `sha2(..., 256)` for consistent hashing.
- Added shape validation for array-style Bronze rows (short row detection).
- Corrected Silver parsing from object-style JSON access to positional array parsing once the Socrata export structure was validated.
- Adjusted Gold aggregates to join dimensions after the fact was made lean.
- Fixed governance schema drift by aligning `00_setup.sql` tables with `04_quality_checks.sql` usage.
- Improved orchestration by switching to a UTC cron schedule and fully qualified `AFTER` dependencies.
- Tightened sharing so the base fact view was **not shared by default**.
- Streamlit refinements: host normalization, prompt de-duplication, and cleaner suggestion rendering.

## Translating this workflow to real-world data engineering

This Cortex Code workflow maps well to production work when combined with standard controls:

- **Source control + CI**: treat Workspace files as a working copy; promote through Git PRs with SQL linting and compilation checks.
- **Environment promotion**: parameterize account-specific values (warehouses, integrations, external volumes), and promote through dev → test → prod.
- **Testing**: keep DQ checks as executable “tests” (plus unit tests where appropriate) and fail fast on regressions.
- **Review gates**: require human review for security, privacy, sharing contracts, and semantic model changes.
- **Operational readiness**: add monitoring, runbooks, alert routing, and cost controls once the pipeline moves beyond demo scale.
