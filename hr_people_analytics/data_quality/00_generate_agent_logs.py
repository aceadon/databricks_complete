# Databricks notebook source
# /// script
# [tool.databricks.environment]
# environment_version = "6"
# ///
# MAGIC %md
# MAGIC # Generate synthetic Tema Assist logs (Weeks 13 to 16)
# MAGIC
# MAGIC **Tema Assist** is Tema's company-wide AI agent. Employees ask it things in Slack, on the web and in the
# MAGIC mobile app. An **orchestrator** reads each request and routes it to a subagent: HR, IT, Finance, Workplace or
# MAGIC Knowledge. The **HR subagent** answers questions about time off, pay, benefits, leave and policy, and hands
# MAGIC anything it can't answer to a person by opening an HR case.
# MAGIC
# MAGIC The AI Platform team (engineering) owns the logging tables. HR combines them with employee and hierarchy
# MAGIC data from the HR warehouse to answer "who uses the HR assistant, and does it work?".
# MAGIC **Everything here is synthetic.** No real people, no real logs.
# MAGIC
# MAGIC ## What this notebook writes
# MAGIC
# MAGIC | Table | Owner (in the story) | Grain |
# MAGIC |---|---|---|
# MAGIC | `tema_agent_raw.orchestrator_requests` | AI Platform | One row per request, with the subagent it was routed to |
# MAGIC | `tema_agent_raw.hr_subagent_events` | AI Platform | One row per request the HR subagent handled: intent, outcome, latency, rating |
# MAGIC | `tema_agent_raw.platform_releases` | AI Platform | One row per deploy of an agent component, from the release tool |
# MAGIC | `tema_hr_raw.hr_cases` | HR Operations | One row per HR case, from the HR case system (including cases the agent hands off) |
# MAGIC
# MAGIC ## The story, and what goes wrong (don't read this if you want to find the issues yourself in Week 13)
# MAGIC
# MAGIC - **6 Jul 2026** pilot for Corporate and Product & Design. **3 Aug 2026** company-wide launch, adoption ramps through September.
# MAGIC - Frontline teams (Trust & Safety Operations, Advertiser Support, Workplace) lean on the HR subagent most, often from the mobile app.
# MAGIC - From **19 Oct**, benefits questions climb ahead of open enrollment (opens 2 Nov).
# MAGIC - Five upstream problems are planted in `hr_subagent_events`. The answer keys in `solutions/week-13-*` list them with dates.
# MAGIC
# MAGIC ## Widgets
# MAGIC
# MAGIC | Widget | Default | What it does |
# MAGIC |---|---|---|
# MAGIC | `catalog` | `workspace` | Catalog to write to. Needs `tema_hr_raw` from `00_generate_hr_data.py` first |
# MAGIC | `load_through` | *(empty)* | Empty loads everything. A timestamp such as `2026-10-02 12:00:00` loads only rows that had **arrived** by then (by `_ingested_at`), to replay the incident live in Week 15 |
# MAGIC | `mode` | `overwrite` | `overwrite` replaces the tables. `append_next` adds the rows that arrived in the next `step_hours` after what's already loaded (the replay job in Week 15) |
# MAGIC | `step_hours` | `24` | How far `append_next` moves the clock each run |
# MAGIC
# MAGIC It reads Tema's people from `tema_hr_raw`, so run it after `00_generate_hr_data.py` and rerun it whenever you regenerate HR data.
# MAGIC At 5,000 people it takes under a minute; at 70,000 a few minutes.

# COMMAND ----------

import numpy as np
import pandas as pd

PILOT_START = pd.Timestamp("2026-07-06")
LAUNCH = pd.Timestamp("2026-08-03")
LOG_START = pd.Timestamp("2026-06-01")          # HR cases start here, before the agent, for a baseline
LOG_END = pd.Timestamp("2026-10-31 23:59:59")
BENEFITS_PUSH = pd.Timestamp("2026-10-19")      # open enrollment comms go out; benefits questions climb

PILOT_DIVISIONS = {"Corporate", "Product & Design"}
OPS_DEPTS = {403, 501, 605}                      # Advertiser Support, Trust & Safety Operations, Workplace & Facilities
SUBAGENTS = ["hr", "it", "finance", "workplace", "knowledge"]
HR_INTENTS = ["pto_balance", "payslip_question", "benefits", "leave_request", "policy_question",
              "org_lookup", "internal_mobility", "other"]
HR_INTENT_P = np.array([0.24, 0.16, 0.14, 0.12, 0.15, 0.08, 0.05, 0.06])
CASE_CATEGORY = {"pto_balance": "Time off", "payslip_question": "Pay", "benefits": "Benefits", "leave_request": "Leave",
                 "policy_question": "Policy", "org_lookup": "Employee data", "internal_mobility": "Careers",
                 "other": "Other"}

# --- The planted upstream problems (all times UTC) --------------------------------------------------------
# 1. Schema drift: HR subagent v2.12.0 renames the requester field; v2.12.1 puts it back.
DRIFT_START, DRIFT_END = pd.Timestamp("2026-09-16 10:00"), pd.Timestamp("2026-09-21 14:00")
# 2. Data gap: v2.14.0 (a Friday afternoon deploy) ships a new async telemetry exporter for the Slack and mobile
#    connectors. Its buffer silently drops most events. v2.14.1 fixes it a week later. Dropped events are lost for good;
#    the orchestrator and the HR case system still saw every request.
GAP_START, GAP_END = pd.Timestamp("2026-10-02 16:00"), pd.Timestamp("2026-10-09 18:00")
GAP_CHANNELS, GAP_DROP = {"slack", "mobile"}, 0.86
# 3. Value drift: v2.15.0 renames the outcome 'escalated' to 'handed_off' (and never changes it back).
VALUE_DRIFT_START = pd.Timestamp("2026-10-14 09:00")
# 4. Late data: the log pipeline's consumer stalls; three days of events arrive in one burst after the restart.
LATE_START, LATE_END = pd.Timestamp("2026-10-19 06:00"), pd.Timestamp("2026-10-21 12:00")
LATE_ARRIVE_FROM, LATE_ARRIVE_TO = pd.Timestamp("2026-10-22 15:00"), pd.Timestamp("2026-10-23 02:00")
# 5. Duplicates: mobile app 5.3.0 retries every HR request it already sent; 5.3.1 fixes it.
DUP_START, DUP_END = pd.Timestamp("2026-10-23 09:00"), pd.Timestamp("2026-10-27 20:00")
DUP_SHARE = 0.35

RELEASES = [
    # released_at, component, version, summary, touches_logging
    ("2026-06-29 17:00", "orchestrator", "1.0.0", "Tema Assist pilot build: orchestrator plus HR, IT and Knowledge subagents", True),
    ("2026-06-29 17:00", "hr_subagent", "2.9.0", "HR subagent for pilot: PTO, payslips, policy search, case hand-off", True),
    ("2026-07-20 16:00", "it_subagent", "1.4.0", "IT subagent: password reset flow", False),
    ("2026-07-30 18:00", "orchestrator", "1.1.0", "Company-wide launch build; adds Finance and Workplace subagents", True),
    ("2026-07-30 18:00", "hr_subagent", "2.10.0", "Benefits and leave intents; latency improvements", False),
    ("2026-08-18 16:00", "mobile_app", "5.1.0", "Tema Assist tab in the mobile app", False),
    ("2026-08-26 17:00", "hr_subagent", "2.11.0", "Org chart lookups through the HR API", False),
    ("2026-09-08 15:00", "knowledge_subagent", "1.6.0", "New search index for the policy library", False),
    ("2026-09-16 10:00", "hr_subagent", "2.12.0", "Telemetry schema v3: requester field renamed to requester_employee_id to match the platform schema", True),
    ("2026-09-21 14:00", "hr_subagent", "2.12.1", "Hotfix: restore employee_id in telemetry (downstream joins broke)", True),
    ("2026-09-29 16:00", "it_subagent", "1.5.0", "Laptop refresh requests", False),
    ("2026-10-02 16:00", "hr_subagent", "2.14.0", "New async telemetry exporter for Slack and mobile connectors (lower latency)", True),
    ("2026-10-07 15:00", "finance_subagent", "1.2.0", "Expense policy answers for travel", False),
    ("2026-10-09 18:00", "hr_subagent", "2.14.1", "Hotfix: exporter buffer overflow dropped telemetry events", True),
    ("2026-10-14 09:00", "hr_subagent", "2.15.0", "Outcome taxonomy v2: escalated is now handed_off", True),
    ("2026-10-22 14:30", "log_pipeline", "0.9.4", "Restart stalled event consumer and replay backlog from 19 Oct", True),
    ("2026-10-23 09:00", "mobile_app", "5.3.0", "Offline mode for Tema Assist; retries requests after reconnecting", True),
    ("2026-10-27 20:00", "mobile_app", "5.3.1", "Fix: retry sent duplicate requests even when the first one succeeded", True),
]


def _hr_version(ts: pd.Series) -> pd.Series:
    rel = [(pd.Timestamp(r[0]), r[2]) for r in RELEASES if r[1] == "hr_subagent"]
    out = pd.Series(rel[0][1], index=ts.index, dtype=object)
    for when, ver in rel[1:]:
        out[ts >= when] = ver
    return out


def generate_agent_logs(employees: pd.DataFrame, job_history: pd.DataFrame, departments: pd.DataFrame,
                        locations: pd.DataFrame, seed: int = 42) -> dict:
    """Build the Tema Assist logs from Tema's people. Returns a dict of pandas DataFrames."""
    rng = np.random.default_rng(seed)
    emp = employees[["employee_id", "hire_date", "termination_date"]].copy()
    cur = (job_history.sort_values(["employee_id", "effective_from"]).groupby("employee_id").tail(1)
           [["employee_id", "department_id", "location_id"]])
    emp = emp.merge(cur, on="employee_id").merge(departments[["department_id", "division"]], on="department_id")
    emp = emp.merge(locations[["location_id", "region"]], on="location_id").sort_values("employee_id").reset_index(drop=True)
    n = len(emp)
    hire = emp.hire_date.values.astype("datetime64[D]")
    term = emp.termination_date.fillna(pd.Timestamp("2100-01-01")).values.astype("datetime64[D]")
    is_ops = emp.department_id.isin(OPS_DEPTS).to_numpy()
    is_pilot = emp.division.isin(PILOT_DIVISIONS).to_numpy()
    # Heavy-tailed use: most people ask now and then, a few ask every day
    propensity = rng.gamma(0.7, 1 / 0.7, n) * np.where(is_ops, 1.25, 1.0)
    hr_share = np.where(is_ops, 0.44, 0.28)
    region_peak = emp.region.map({"Americas": 17.5, "EMEA": 10.5, "APAC": 5.0}).to_numpy()

    def adoption(day):
        if day < PILOT_START:
            return np.zeros(n)
        pilot = np.where(is_pilot, 0.6 / (1 + np.exp(-((day - PILOT_START).days - 10) / 4)), 0.0)
        if day < LAUNCH:
            return pilot
        ga = 1 / (1 + np.exp(-((day - LAUNCH).days - 21) / 6))
        return np.maximum(pilot, ga)

    # --- Orchestrator requests: every request, every subagent --------------------------------------------------
    rows = []
    for day in pd.date_range(PILOT_START, LOG_END.normalize(), freq="D"):
        d64 = np.datetime64(day.date())
        active = (hire <= d64) & (term >= d64)
        lam = 0.42 * propensity * adoption(day) * (1.0 if day.weekday() < 5 else 0.12) * active
        k = rng.poisson(lam)
        idx = np.repeat(np.arange(n), k)
        if len(idx) == 0:
            continue
        hours = np.clip(rng.normal(region_peak[idx], 2.6), 0, 23.99)
        ts = day + pd.to_timedelta(hours * 3600 + rng.uniform(0, 59, len(idx)), unit="s")
        ops = is_ops[idx]
        u = rng.random(len(idx))
        p_hr = hr_share[idx]
        rest = (1 - p_hr)
        cut = np.stack([p_hr, p_hr + rest * 0.38, p_hr + rest * 0.55, p_hr + rest * 0.67], axis=1)
        sub = np.array(SUBAGENTS)[(u[:, None] > cut).sum(axis=1)]
        cu = rng.random(len(idx))
        mob = np.where(ops, 0.38, 0.12) if day >= pd.Timestamp("2026-08-18") else np.zeros(len(idx))
        channel = np.where(cu < mob, "mobile", np.where(cu < mob + np.where(ops, 0.42, 0.55), "slack", "web"))
        rows.append(pd.DataFrame(dict(employee_id=emp.employee_id.to_numpy()[idx], event_ts=ts, channel=channel,
                                      routed_subagent=sub)))
    orch = pd.concat(rows, ignore_index=True).sort_values("event_ts", kind="stable").reset_index(drop=True)
    orch["event_ts"] = orch.event_ts.dt.floor("ms")
    orch.insert(0, "request_id", [f"req-{i:09d}" for i in range(1, len(orch) + 1)])
    # sessions: a person's requests within 30 minutes on the same channel share a session
    o = orch.sort_values(["employee_id", "channel", "event_ts"])
    new_sess = (o.employee_id.ne(o.employee_id.shift()) | o.channel.ne(o.channel.shift())
                | (o.event_ts - o.event_ts.shift()).gt(pd.Timedelta("30min")))
    orch.loc[o.index, "session_id"] = [f"ses-{i:08d}" for i in new_sess.cumsum()]
    orch["orchestrator_version"] = np.where(orch.event_ts >= pd.Timestamp("2026-07-30 18:00"), "1.1.0", "1.0.0")
    orch["_ingested_at"] = (orch.event_ts + pd.to_timedelta(rng.lognormal(np.log(90), 0.5, len(orch)), unit="s")).dt.floor("ms")
    orch = orch[["request_id", "session_id", "employee_id", "event_ts", "channel", "routed_subagent",
                 "orchestrator_version", "_ingested_at"]]

    # --- HR subagent events: the true picture first ------------------------------------------------------------
    hr = orch[orch.routed_subagent == "hr"][["request_id", "employee_id", "event_ts", "channel"]].reset_index(drop=True)
    m = len(hr)
    p = np.tile(HR_INTENT_P, (m, 1))
    p[hr.event_ts.to_numpy() >= np.datetime64(BENEFITS_PUSH), 2] *= 3.0
    p = p / p.sum(axis=1, keepdims=True)
    hr["intent"] = np.array(HR_INTENTS)[(rng.random(m)[:, None] > p.cumsum(axis=1)).sum(axis=1).clip(0, len(HR_INTENTS) - 1)]
    hard = hr.intent.isin(["benefits", "leave_request", "internal_mobility", "other"]).to_numpy()
    u = rng.random(m)
    esc_p = np.where(hard, 0.19, 0.07)
    hr["outcome"] = np.where(u < esc_p, "escalated", np.where(u < esc_p + 0.10, "abandoned",
                             np.where(u < esc_p + 0.13, "error", "resolved")))
    hr["tool_calls"] = np.where(hr.outcome == "error", 0, rng.poisson(1.6, m) + 1).astype(int)
    hr["latency_ms"] = np.round(rng.lognormal(np.log(1700), 0.45, m) * (1 + 0.25 * (hr.tool_calls.to_numpy() - 1))).astype(int)
    hr["event_ts"] = (hr.event_ts + pd.to_timedelta(hr.latency_ms, unit="ms")).dt.floor("ms")
    rated = rng.random(m) < 0.38
    good = rng.random(m) < np.where(hr.outcome == "resolved", 0.86, 0.35)
    hr["csat"] = pd.array(np.where(rated, np.where(good, 1, -1), 0), dtype="Int64")
    hr.loc[~rated, "csat"] = pd.NA
    hr["event_id"] = [f"hre-{i:09d}" for i in range(1, m + 1)]
    hr["_ingested_at"] = hr.event_ts + pd.to_timedelta(rng.lognormal(np.log(150), 0.6, m), unit="s")

    # --- HR cases: the case system sees every hand-off, whatever the logs say ----------------------------------
    esc = hr[hr.outcome == "escalated"]
    agent_cases = pd.DataFrame(dict(employee_id=esc.employee_id.to_numpy(),
                                    opened_at=(esc.event_ts + pd.to_timedelta(rng.uniform(1, 20, len(esc)), unit="s")).to_numpy(),
                                    source="agent_handoff", category=esc.intent.map(CASE_CATEGORY).to_numpy(),
                                    agent_request_id=esc.request_id.to_numpy()))
    direct = []
    for day in pd.date_range(LOG_START, LOG_END.normalize(), freq="D"):
        if day.weekday() >= 5:
            continue
        d64 = np.datetime64(day.date())
        active = (hire <= d64) & (term >= d64)
        lam = 0.0045 * np.where(is_ops, 1.5, 1.0) * (1 - 0.32 * adoption(day)) * active
        k = rng.poisson(lam)
        idx = np.repeat(np.arange(n), k)
        if len(idx) == 0:
            continue
        hours = np.clip(rng.normal(region_peak[idx], 2.6), 0, 23.99)
        direct.append(pd.DataFrame(dict(
            employee_id=emp.employee_id.to_numpy()[idx],
            opened_at=(day + pd.to_timedelta(hours * 3600, unit="s")).to_numpy(),
            source=rng.choice(["hr_portal", "email", "phone"], len(idx), p=[0.55, 0.30, 0.15]),
            category=np.array([CASE_CATEGORY[i] for i in HR_INTENTS])[rng.choice(len(HR_INTENTS), len(idx), p=HR_INTENT_P)],
            agent_request_id=None)))
    cases = pd.concat([agent_cases] + direct, ignore_index=True)
    cases["opened_at"] = pd.to_datetime(cases.opened_at).dt.floor("s")
    cases = cases.sort_values("opened_at", kind="stable").reset_index(drop=True)
    cases.insert(0, "case_id", [f"HRC-{i:07d}" for i in range(100001, 100001 + len(cases))])
    close = cases.opened_at + pd.to_timedelta(rng.lognormal(np.log(30), 0.9, len(cases)), unit="h")
    cases["status"] = np.where(close <= LOG_END, "Closed", "Open")
    cases["closed_at"] = close.dt.floor("s").where(close <= LOG_END)
    hr = hr.merge(cases.loc[cases.source == "agent_handoff", ["agent_request_id", "case_id"]],
                  left_on="request_id", right_on="agent_request_id", how="left").drop(columns="agent_request_id")

    # --- Now break the logs the way production breaks them -----------------------------------------------------
    ts = hr.event_ts
    hr["subagent_version"] = _hr_version(ts)
    # 1. schema drift
    drift = (ts >= DRIFT_START) & (ts < DRIFT_END)
    hr["requester_employee_id"] = pd.array([pd.NA] * m, dtype="Int64")
    hr.loc[drift, "requester_employee_id"] = hr.loc[drift, "employee_id"]
    hr["employee_id"] = hr.employee_id.astype("Int64")
    hr.loc[drift, "employee_id"] = pd.NA
    # 3. value drift
    hr.loc[(ts >= VALUE_DRIFT_START) & (hr.outcome == "escalated"), "outcome"] = "handed_off"
    # 4. late data
    late = (ts >= LATE_START) & (ts < LATE_END)
    span = (LATE_ARRIVE_TO - LATE_ARRIVE_FROM).total_seconds()
    hr.loc[late, "_ingested_at"] = LATE_ARRIVE_FROM + pd.to_timedelta(rng.uniform(0, span, late.sum()), unit="s")
    # 2. data gap (decided per event, so a few still get through)
    gap = (ts >= GAP_START) & (ts < GAP_END) & hr.channel.isin(GAP_CHANNELS) & (rng.random(m) < GAP_DROP)
    hr = hr[~gap.to_numpy()]
    # 5. duplicates: same event_id, sent again seconds to minutes later
    dup_src = hr[(hr.event_ts >= DUP_START) & (hr.event_ts < DUP_END) & (hr.channel == "mobile")]
    dup_src = dup_src[rng.random(len(dup_src)) < DUP_SHARE]
    copies = dup_src.loc[dup_src.index.repeat(rng.choice([1, 1, 1, 2], len(dup_src)))].copy()
    copies["_ingested_at"] = copies._ingested_at + pd.to_timedelta(rng.uniform(5, 600, len(copies)), unit="s")
    hr = pd.concat([hr, copies]).sort_values(["_ingested_at", "event_id"], kind="stable").reset_index(drop=True)
    hr["_ingested_at"] = hr._ingested_at.dt.floor("ms")
    hr = hr[["event_id", "request_id", "employee_id", "requester_employee_id", "event_ts", "channel", "intent",
             "tool_calls", "latency_ms", "outcome", "case_id", "csat", "subagent_version", "_ingested_at"]]

    releases = pd.DataFrame(RELEASES, columns=["released_at", "component", "version", "change_summary", "touches_logging"])
    releases["released_at"] = pd.to_datetime(releases.released_at)
    releases.insert(0, "release_id", np.arange(5001, 5001 + len(releases)))
    releases["owner_team"] = np.where(releases.component == "mobile_app", "Mobile Apps", "AI Platform")

    return {"orchestrator_requests": orch, "hr_subagent_events": hr, "platform_releases": releases, "hr_cases": cases}


# When each table's rows become visible (for load_through and the replay job)
ARRIVAL_COLUMN = {"orchestrator_requests": "_ingested_at", "hr_subagent_events": "_ingested_at",
                  "platform_releases": "released_at", "hr_cases": "opened_at"}
SCHEMA_OF = {"orchestrator_requests": "tema_agent_raw", "hr_subagent_events": "tema_agent_raw",
             "platform_releases": "tema_agent_raw", "hr_cases": "tema_hr_raw"}
COMMENTS = {
    "orchestrator_requests": "SYNTHETIC DATA. Tema Assist orchestrator log: one row per employee request and the subagent it was routed to. Owner: AI Platform (engineering). Event time is event_ts; arrival time is _ingested_at (UTC).",
    "hr_subagent_events": "SYNTHETIC DATA. Tema Assist HR subagent telemetry: one row per request the HR subagent handled, with intent, outcome, latency and rating. Owner: AI Platform (engineering). Raw as delivered: may contain duplicates, late rows and schema changes.",
    "platform_releases": "SYNTHETIC DATA. Deploys of Tema Assist components from the release tool. touches_logging marks releases that change telemetry. Owner: AI Platform.",
    "hr_cases": "SYNTHETIC DATA. HR case system: one row per case opened with HR Operations, including cases the HR subagent handed off (source = agent_handoff). Owner: HR Operations.",
}

# COMMAND ----------

def _to_spark_ready(df: pd.DataFrame) -> pd.DataFrame:
    out = df.copy()
    for c in out.columns:
        if pd.api.types.is_datetime64_any_dtype(out[c]):
            out[c] = out[c].astype(object).where(out[c].notna(), None)
            out[c] = [None if v is None else v.to_pydatetime() for v in out[c]]
        elif pd.api.types.is_extension_array_dtype(out[c]) or not (
                pd.api.types.is_numeric_dtype(out[c]) or pd.api.types.is_bool_dtype(out[c])):
            out[c] = pd.Series([None if pd.isna(v) else (v.item() if hasattr(v, "item") else v)
                                for v in out[c]], index=out.index, dtype=object)
    return out


SPARK_SCHEMA = {
    "orchestrator_requests": "request_id STRING, session_id STRING, employee_id BIGINT, event_ts TIMESTAMP, channel STRING, "
                             "routed_subagent STRING, orchestrator_version STRING, _ingested_at TIMESTAMP",
    "hr_subagent_events": "event_id STRING, request_id STRING, employee_id BIGINT, requester_employee_id BIGINT, event_ts TIMESTAMP, "
                          "channel STRING, intent STRING, tool_calls INT, latency_ms INT, outcome STRING, case_id STRING, "
                          "csat INT, subagent_version STRING, _ingested_at TIMESTAMP",
    "platform_releases": "release_id BIGINT, released_at TIMESTAMP, component STRING, version STRING, change_summary STRING, "
                         "touches_logging BOOLEAN, owner_team STRING",
    "hr_cases": "case_id STRING, employee_id BIGINT, opened_at TIMESTAMP, source STRING, category STRING, "
                "agent_request_id STRING, status STRING, closed_at TIMESTAMP",
}


def _write(df, table, schema, mode="overwrite", chunk=400_000):
    for i in range(0, max(len(df), 1), chunk):
        w = spark.createDataFrame(_to_spark_ready(df.iloc[i:i + chunk]), schema=schema).write.mode(mode if i == 0 else "append")
        if mode == "overwrite" and i == 0:
            w = w.option("overwriteSchema", "true")
        w.saveAsTable(table)


if __name__ == "__main__" and "dbutils" in globals():
    dbutils.widgets.text("catalog", "workspace")
    dbutils.widgets.text("load_through", "")
    dbutils.widgets.dropdown("mode", "overwrite", ["overwrite", "append_next"])
    dbutils.widgets.text("step_hours", "24")
    catalog = dbutils.widgets.get("catalog").strip()
    mode = dbutils.widgets.get("mode")
    spark.sql(f"USE CATALOG `{catalog}`")
    spark.sql("CREATE SCHEMA IF NOT EXISTS tema_agent_raw COMMENT 'SYNTHETIC DATA. Tema Assist (fictional AI agent) "
              "logs as engineering delivers them. Owner: AI Platform. Not real people.'")
    hr_tables = {t: spark.table(f"tema_hr_raw.{t}").toPandas() for t in ["employees", "job_history", "departments", "locations"]}
    for t in ("employees",):
        for c in ("hire_date", "termination_date"):
            hr_tables[t][c] = pd.to_datetime(hr_tables[t][c])
    hr_tables["job_history"]["effective_from"] = pd.to_datetime(hr_tables["job_history"]["effective_from"])
    logs = generate_agent_logs(**hr_tables)

    if mode == "append_next":
        loaded = spark.sql("SELECT max(_ingested_at) AS t FROM tema_agent_raw.hr_subagent_events").first().t
        start = pd.Timestamp(loaded)
        end = start + pd.Timedelta(hours=int(dbutils.widgets.get("step_hours")))
        print(f"Appending rows that arrived after {start} up to {end}")
    else:
        through = dbutils.widgets.get("load_through").strip()
        start, end = None, (pd.Timestamp(through) if through else None)
    for name, df in logs.items():
        col = ARRIVAL_COLUMN[name]
        keep = pd.Series(True, index=df.index)
        if end is not None:
            keep &= df[col] <= end
        if start is not None:
            keep &= df[col] > start
        part = df[keep]
        table = f"`{catalog}`.`{SCHEMA_OF[name]}`.`{name}`"
        if mode == "append_next" and len(part) == 0:
            print(f"{table}: nothing new"); continue
        _write(part, table, SPARK_SCHEMA[name], "append" if mode == "append_next" else "overwrite")
        if mode == "overwrite":
            spark.sql(f"COMMENT ON TABLE {table} IS '{COMMENTS[name]}'")
            spark.sql(f"ALTER TABLE {table} SET TBLPROPERTIES ('synthetic_data' = 'true')")
        print(f"{table}: {len(part):,} rows {'appended' if mode == 'append_next' else 'written'}")
