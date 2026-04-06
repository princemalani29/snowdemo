import json
from typing import Any, Dict, List, Optional, Tuple

import _snowflake
import streamlit as st
from snowflake.snowpark.context import get_active_session

SEMANTIC_MODEL_FILE = "@EV_DEMO_CC.SEMANTIC.MODEL_STAGE/ev_population_semantic_model.yaml"

session = get_active_session()


def sql_to_pandas(sql: str):
    return session.sql(sql).to_pandas()


def get_latest_snapshot_date() -> Optional[str]:
    df = sql_to_pandas(
        "SELECT MAX(REGISTRATION_SNAPSHOT_DATE) AS SNAPSHOT_DATE FROM EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION",
    )
    if df.empty or df.loc[0, "SNAPSHOT_DATE"] is None:
        return None
    return str(df.loc[0, "SNAPSHOT_DATE"])


def repair_cte_sql(sql):
    r = sql.replace(
        "FROM ev_demo_cc.gold.fact_ev_registration",
        "FROM (SELECT * FROM ev_demo_cc.gold.fact_ev_registration)"
    )
    r = r.replace(
        "FROM ev_demo_cc.gold.dim_location",
        "FROM (SELECT * FROM ev_demo_cc.gold.dim_location)"
    )
    r = r.replace(
        "FROM ev_demo_cc.gold.dim_vehicle",
        "FROM (SELECT * FROM ev_demo_cc.gold.dim_vehicle)"
    )
    return r


def call_cortex_analyst(prompt, history):
    trimmed_history = history
    if (
        trimmed_history
        and trimmed_history[-1].get("role") == "user"
        and trimmed_history[-1].get("text") == prompt
    ):
        trimmed_history = trimmed_history[:-1]

    messages = []
    for m in trimmed_history[-10:]:
        if m.get("role") == "user":
            messages.append({"role": "user", "content": [{"type": "text", "text": m.get("text", "")}]})
        elif m.get("role") == "analyst":
            content = []
            if m.get("text"):
                content.append({"type": "text", "text": m["text"]})
            if m.get("sql"):
                content.append({"type": "sql", "statement": m["sql"]})
            if content:
                messages.append({"role": "analyst", "content": content})

    messages.append({"role": "user", "content": [{"type": "text", "text": prompt}]})

    request_body = {"messages": messages, "semantic_model_file": SEMANTIC_MODEL_FILE}

    resp = _snowflake.send_snow_api_request(
        "POST",
        "/api/v2/cortex/analyst/message",
        {},
        {},
        request_body,
        {},
        30000,
    )
    resp_status = resp.get("status", -1)
    resp_content = resp.get("content", "")
    if resp_status < 200 or resp_status >= 300:
        raise RuntimeError("Cortex Analyst error " + str(resp_status) + ": " + str(resp_content)[:500])
    return json.loads(resp_content)


def parse_analyst_response(response):
    message = response.get("message", {})
    content = message.get("content", [])

    text_parts = []
    sql_stmt = None
    suggestions = None

    for block in content:
        t = block.get("type")
        if t == "text" and block.get("text"):
            text_parts.append(block["text"])
        elif t == "sql" and block.get("statement"):
            sql_stmt = block["statement"]
        elif t == "suggestions" and block.get("suggestions"):
            suggestions = block["suggestions"]

    if sql_stmt:
        sql_stmt = repair_cte_sql(sql_stmt)

    joined = " ".join(text_parts).strip()
    return (joined if joined else "", sql_stmt, suggestions)


def _safe_int(value, default=0):
    try:
        if value is None:
            return default
        return int(value)
    except Exception:
        return default


def _safe_str(value, default=""):
    return default if value is None else str(value)


st.set_page_config(layout="wide")
st.title("EV Population Analytics")

if "chat_history" not in st.session_state:
    st.session_state.chat_history = []


tab_dashboard, tab_chat = st.tabs(["Dashboard", "Chat"])

with tab_dashboard:
    snapshot_date = get_latest_snapshot_date()
    if snapshot_date is None:
        st.warning("No Gold data found yet. Run the pipeline to populate EV_DEMO_CC.GOLD.")
    else:
        kpi_sql = (
            "SELECT"
            " MAX(f.registration_snapshot_date) AS snapshot_date,"
            " SUM(f.registered_vehicle_count) AS registered_vehicles,"
            " SUM(IFF(v.is_bev, f.registered_vehicle_count, 0)) AS bev_registrations,"
            " SUM(IFF(v.is_phev, f.registered_vehicle_count, 0)) AS phev_registrations,"
            " ROUND(AVG(f.electric_range_miles), 1) AS avg_electric_range_miles"
            " FROM EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f"
            " LEFT JOIN EV_DEMO_CC.GOLD.DIM_VEHICLE v ON f.vehicle_sk = v.vehicle_sk"
            " WHERE f.registration_snapshot_date = TO_DATE('" + snapshot_date + "')"
        )
        kpis = sql_to_pandas(kpi_sql)

        c1, c2, c3, c4 = st.columns(4)
        if kpis.empty:
            c1.metric("Snapshot date", snapshot_date)
            c2.metric("Registered vehicles", 0)
            c3.metric("BEV registrations", 0)
            c4.metric("PHEV registrations", 0)
        else:
            row0 = kpis.iloc[0]
            c1.metric("Snapshot date", _safe_str(row0.get("SNAPSHOT_DATE"), snapshot_date))
            c2.metric("Registered vehicles", _safe_int(row0.get("REGISTERED_VEHICLES")))
            c3.metric("BEV registrations", _safe_int(row0.get("BEV_REGISTRATIONS")))
            c4.metric("PHEV registrations", _safe_int(row0.get("PHEV_REGISTRATIONS")))

        col_left, col_right = st.columns(2)

        with col_left:
            yr_sql = (
                "SELECT v.model_year,"
                " SUM(f.registered_vehicle_count) AS registered_vehicles"
                " FROM EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f"
                " LEFT JOIN EV_DEMO_CC.GOLD.DIM_VEHICLE v ON f.vehicle_sk = v.vehicle_sk"
                " WHERE f.registration_snapshot_date = TO_DATE('" + snapshot_date + "')"
                " AND v.model_year IS NOT NULL"
                " GROUP BY v.model_year ORDER BY v.model_year"
            )
            by_year = sql_to_pandas(yr_sql)
            st.subheader("Registrations by model year")
            st.bar_chart(by_year.set_index("MODEL_YEAR")["REGISTERED_VEHICLES"])

        with col_right:
            mk_sql = (
                "SELECT v.make,"
                " SUM(f.registered_vehicle_count) AS registered_vehicles"
                " FROM EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f"
                " LEFT JOIN EV_DEMO_CC.GOLD.DIM_VEHICLE v ON f.vehicle_sk = v.vehicle_sk"
                " WHERE f.registration_snapshot_date = TO_DATE('" + snapshot_date + "')"
                " AND v.make IS NOT NULL"
                " GROUP BY v.make ORDER BY registered_vehicles DESC LIMIT 10"
            )
            top_makes = sql_to_pandas(mk_sql)
            st.subheader("Top makes (registered vehicles)")
            st.bar_chart(top_makes.set_index("MAKE")["REGISTERED_VEHICLES"])

        st.subheader("Adoption by county (top 20)")
        ad_sql = (
            "SELECT l.state, l.county,"
            " SUM(f.registered_vehicle_count) AS registered_vehicles,"
            " SUM(IFF(v.is_bev, f.registered_vehicle_count, 0)) AS bev_registrations,"
            " SUM(IFF(v.is_phev, f.registered_vehicle_count, 0)) AS phev_registrations"
            " FROM EV_DEMO_CC.GOLD.FACT_EV_REGISTRATION f"
            " LEFT JOIN EV_DEMO_CC.GOLD.DIM_LOCATION l ON f.location_sk = l.location_sk"
            " LEFT JOIN EV_DEMO_CC.GOLD.DIM_VEHICLE v ON f.vehicle_sk = v.vehicle_sk"
            " WHERE f.registration_snapshot_date = TO_DATE('" + snapshot_date + "')"
            " GROUP BY l.state, l.county ORDER BY registered_vehicles DESC LIMIT 20"
        )
        adoption = sql_to_pandas(ad_sql)
        st.dataframe(adoption, use_container_width=True)

with tab_chat:
    st.caption("Semantic model: " + SEMANTIC_MODEL_FILE)

    for m in st.session_state.chat_history:
        if m.get("role") == "user":
            st.markdown("**You:** " + m.get("text", ""))
        elif m.get("role") == "analyst":
            st.markdown("**Analyst:**")
            if m.get("text"):
                st.write(m["text"])
            if m.get("sql"):
                st.code(m["sql"], language="sql")
            if m.get("data") is not None:
                st.dataframe(m["data"], use_container_width=True)
            if m.get("suggestions"):
                st.write("Suggestions:")
                for s in m["suggestions"]:
                    st.markdown("- " + s)
        st.markdown("---")

    with st.form(key="chat_form", clear_on_submit=True):
        prompt = st.text_input("Ask a question about EV registrations, adoption, makes, model years...")
        submitted = st.form_submit_button("Ask")
    if submitted and prompt:
        st.session_state.chat_history.append({"role": "user", "text": prompt})
        try:
            resp = call_cortex_analyst(prompt, st.session_state.chat_history)
            text, sql_stmt, suggestions = parse_analyst_response(resp)

            if text:
                st.markdown("**Analyst:**")
                st.write(text)

            result_df = None
            if sql_stmt:
                st.code(sql_stmt, language="sql")
                try:
                    result_df = sql_to_pandas(sql_stmt)
                    st.dataframe(result_df, use_container_width=True)
                except Exception as sql_err:
                    st.warning("Query failed: " + str(sql_err))

            if suggestions:
                st.write("Suggestions:")
                for s in suggestions:
                    st.markdown("- " + s)

            st.session_state.chat_history.append(
                {
                    "role": "analyst",
                    "text": text,
                    "sql": sql_stmt,
                    "data": result_df,
                    "suggestions": suggestions,
                }
            )

        except Exception as e:
            st.error(str(e))
            st.session_state.chat_history.append(
                {"role": "analyst", "text": str(e)}
            )
