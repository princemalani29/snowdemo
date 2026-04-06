# AGENTS.md

## Project Overview

Build an end-to-end Snowflake-native EV population analytics solution from semi-structured JSON using a medallion architecture with Bronze, Silver, Gold, Governance, and Semantic layers.

## Working Approach

Prefer Snowflake-native patterns:
- external stages
- VARIANT
- SQL stored procedures
- Dynamic Tables
- Tasks
- secure views and shares
- Cortex Analyst
- Streamlit in Snowflake

Default to SQL unless Python is clearly needed for the Streamlit app.

## Layer Expectations

- `BRONZE`: preserve raw JSON, file lineage, and replayability
- `SILVER`: standardize, type, validate, deduplicate, and quarantine bad records
- `GOLD`: publish business-ready dimensions, facts, and aggregates
- `GOVERNANCE`: store audit history and data quality results
- `SEMANTIC`: support Cortex Analyst with semantic model assets

## Project Requirements

Keep generated work aligned to these requirements:
- end-to-end Bronze, Silver, Gold pipeline
- data quality checks for schema/type, completeness, uniqueness, referential integrity, business rules, freshness, reconciliation, and auditability
- orchestration with dependencies and safe reruns
- secure sharing and open table format strategy
- semantic model and Streamlit chat app
- architecture documentation with trade-offs, cost, CI/CD considerations, and production roadmap

## Coding Preferences

- use consistent object naming
- keep SQL readable and rerunnable
- parameterize account-specific values
- favor business-friendly names in Gold and the semantic model
- explain trade-offs briefly when relevant
- flag missing requirement coverage instead of silently skipping it