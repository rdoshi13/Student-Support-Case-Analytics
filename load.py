#!/usr/bin/env python3
"""Generate deterministic synthetic support-case data for PostgreSQL.

Usage:
  python3 load.py
  python3 load.py --execute
"""

from __future__ import annotations

import argparse
import random
import subprocess
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DATA_DIR = ROOT / "data"
SEED_SQL = DATA_DIR / "seed.sql"
RANDOM_SEED = 42

TEAMS = [
    (1, "Financial Aid", "Student Financial Services"),
    (2, "Academic Advising", "Academic Support"),
    (3, "IT Help Desk", "Technology Support"),
    (4, "Registrar", "Enrollment Services"),
    (5, "Housing", "Campus Life"),
]

CATEGORIES = {
    "Financial Aid": ["Document Verification", "Scholarship", "Payment Plan", "FAFSA", "Refund"],
    "Academic Advising": ["Degree Audit", "Transfer Credit", "Enrollment Hold", "Class Registration", "Program Change"],
    "IT Help Desk": ["Login Issue", "Learning Management", "Device Support", "Email Access", "MFA Reset"],
    "Registrar": ["Transcript", "Residency", "Graduation Application", "Name Change", "Enrollment Verification"],
    "Housing": ["Room Assignment", "Meal Plan", "Maintenance", "Move-in", "Roommate Request"],
}

TAG_GROUPS = {
    "document_verification": "financial_aid",
    "missing_form": "data_gap",
    "payment_plan": "billing",
    "fafsa_delay": "external_dependency",
    "transfer_credit": "academic_record",
    "degree_audit": "academic_record",
    "enrollment_hold": "student_record",
    "login_issue": "technology",
    "mfa_reset": "technology",
    "lms_access": "technology",
    "transcript_request": "registrar",
    "residency_review": "registrar",
    "housing_assignment": "housing",
    "maintenance": "housing",
    "reassignment_needed": "workflow",
    "student_followup_needed": "workflow",
    "policy_exception": "workflow",
}

TAG_BY_CATEGORY = {
    "Document Verification": ["document_verification", "missing_form", "student_followup_needed"],
    "Scholarship": ["policy_exception", "missing_form"],
    "Payment Plan": ["payment_plan", "student_followup_needed"],
    "FAFSA": ["fafsa_delay", "missing_form"],
    "Refund": ["payment_plan", "policy_exception"],
    "Degree Audit": ["degree_audit", "student_followup_needed"],
    "Transfer Credit": ["transfer_credit", "policy_exception"],
    "Enrollment Hold": ["enrollment_hold", "missing_form"],
    "Class Registration": ["enrollment_hold", "student_followup_needed"],
    "Program Change": ["degree_audit", "policy_exception"],
    "Login Issue": ["login_issue", "mfa_reset"],
    "Learning Management": ["lms_access", "login_issue"],
    "Device Support": ["login_issue"],
    "Email Access": ["login_issue", "mfa_reset"],
    "MFA Reset": ["mfa_reset", "login_issue"],
    "Transcript": ["transcript_request"],
    "Residency": ["residency_review", "missing_form"],
    "Graduation Application": ["degree_audit", "missing_form"],
    "Name Change": ["missing_form"],
    "Enrollment Verification": ["transcript_request"],
    "Room Assignment": ["housing_assignment"],
    "Meal Plan": ["housing_assignment", "payment_plan"],
    "Maintenance": ["maintenance"],
    "Move-in": ["housing_assignment", "student_followup_needed"],
    "Roommate Request": ["housing_assignment", "policy_exception"],
}

COLLEGES = [
    "Liberal Arts and Sciences",
    "Engineering",
    "Business",
    "Health Solutions",
    "Education",
    "Public Service",
    "Design and the Arts",
]

LEVELS = ["First Year", "Sophomore", "Junior", "Senior", "Graduate"]
CHANNELS = ["Portal", "Email", "Phone", "Chat", "Walk-in"]
PRIORITIES = ["Low", "Normal", "High", "Urgent"]
OPEN_STATUSES = ["New", "Waiting on Student", "In Progress", "Escalated"]


def sql(value: object) -> str:
    if value is None:
        return "NULL"
    if isinstance(value, bool):
        return "TRUE" if value else "FALSE"
    if isinstance(value, datetime):
        return "'" + value.strftime("%Y-%m-%d %H:%M:%S") + "'"
    if isinstance(value, str):
        return "'" + value.replace("'", "''") + "'"
    return str(value)


def insert(table: str, columns: list[str], rows: list[tuple[object, ...]]) -> str:
    lines = [f"INSERT INTO {table} ({', '.join(columns)}) VALUES"]
    values = []
    for row in rows:
        values.append("    (" + ", ".join(sql(value) for value in row) + ")")
    return "\n".join(lines) + "\n" + ",\n".join(values) + ";\n"


def weighted_choice(items: list[str], weights: list[int]) -> str:
    return random.choices(items, weights=weights, k=1)[0]


def business_delay(hours: float, created_at: datetime) -> datetime:
    result = created_at + timedelta(hours=hours)
    if result.weekday() == 5:
        result += timedelta(days=2)
    elif result.weekday() == 6:
        result += timedelta(days=1)
    return result


def build_seed() -> str:
    random.seed(RANDOM_SEED)
    start = datetime(2026, 1, 6, 8, 0, 0)

    students = []
    for student_id in range(1, 251):
        students.append(
            (
                student_id,
                f"S{20260000 + student_id}",
                random.choice(LEVELS),
                random.choice(COLLEGES),
                weighted_choice(["Enrolled", "Leave", "Recently Admitted"], [84, 5, 11]),
                start - timedelta(days=random.randint(10, 600)),
            )
        )

    agents = []
    agent_id = 1
    for team_id, team_name, _ in TEAMS:
        for index in range(1, 8):
            agents.append((agent_id, team_id, f"{team_name} Agent {index}", "Support Specialist", True))
            agent_id += 1

    policies = []
    policy_id = 1
    policy_map = {}
    for team_id, team_name, _ in TEAMS:
        for category in CATEGORIES[team_name]:
            for priority in PRIORITIES:
                first_response = {"Low": 48, "Normal": 24, "High": 8, "Urgent": 4}[priority]
                resolution = {"Low": 168, "Normal": 96, "High": 48, "Urgent": 24}[priority]
                if team_name == "Financial Aid" and category == "Document Verification":
                    resolution += 24
                policies.append((policy_id, team_id, category, priority, first_response, resolution))
                policy_map[(team_id, category, priority)] = policy_id
                policy_id += 1

    tags = [(idx, name, group) for idx, (name, group) in enumerate(TAG_GROUPS.items(), start=1)]
    tag_id_by_name = {name: idx for idx, name, _ in tags}

    team_id_by_name = {name: team_id for team_id, name, _ in TEAMS}
    agents_by_team = {
        team_id: [row[0] for row in agents if row[1] == team_id]
        for team_id, _, _ in TEAMS
    }

    cases = []
    events = []
    case_tags = []
    event_id = 1

    for case_id in range(1, 1201):
        is_monday_spike = 760 <= case_id <= 890
        if is_monday_spike:
            team_name = "Financial Aid"
            category = "Document Verification"
            created_at = datetime(2026, 3, 16, 8, 30) + timedelta(
                days=random.choice([0, 7, 14, 21]), hours=random.randint(0, 7), minutes=random.randint(0, 59)
            )
        else:
            team_name = weighted_choice([team[1] for team in TEAMS], [27, 23, 22, 16, 12])
            category = random.choice(CATEGORIES[team_name])
            created_at = start + timedelta(
                days=random.randint(0, 89), hours=random.randint(0, 9), minutes=random.randint(0, 59)
            )

        team_id = team_id_by_name[team_name]
        priority = weighted_choice(PRIORITIES, [15, 62, 18, 5])
        owner_agent_id = random.choice(agents_by_team[team_id])
        sla_policy_id = policy_map[(team_id, category, priority)]
        channel = weighted_choice(CHANNELS, [42, 28, 14, 10, 6])

        fr_base = {"Low": 20, "Normal": 10, "High": 4, "Urgent": 2}[priority]
        res_base = {"Low": 96, "Normal": 54, "High": 28, "Urgent": 14}[priority]
        if is_monday_spike:
            fr_base += random.randint(20, 42)
            res_base += random.randint(24, 60)

        first_response_at = business_delay(fr_base + random.random() * 10, created_at)
        resolved_at = business_delay(res_base + random.random() * 36, created_at)

        reopened_count = 1 if random.random() < (0.18 if category in ["Document Verification", "Transfer Credit", "Residency"] else 0.08) else 0
        escalated = random.random() < (0.22 if priority in ["High", "Urgent"] else 0.08)

        status = weighted_choice(["Closed", "Resolved", *OPEN_STATUSES], [48, 18, 7, 7, 16, 4])
        closed_at = None
        if status == "Closed":
            closed_at = resolved_at + timedelta(hours=random.randint(6, 48))
        elif status in OPEN_STATUSES:
            resolved_at = None
            closed_at = None

        if case_id in {37, 414, 915}:
            owner_agent_id = None
        if case_id in {88, 531}:
            sla_policy_id = None
        if case_id == 222:
            first_response_at = None
        if case_id == 333:
            resolved_at = created_at - timedelta(hours=3)
            status = "Resolved"
        if case_id == 444:
            first_response_at = created_at - timedelta(hours=2)

        subject = f"{category} support request"
        cases.append(
            (
                case_id,
                f"CASE-{case_id:05d}",
                random.randint(1, 250),
                team_id,
                owner_agent_id,
                sla_policy_id,
                category,
                priority,
                status,
                channel,
                subject,
                created_at,
                first_response_at,
                resolved_at,
                closed_at,
                reopened_count,
                escalated,
            )
        )

        events.append((event_id, case_id, "created", created_at, None, None, team_id, None, "New", "Case created"))
        event_id += 1
        events.append((event_id, case_id, "assigned", created_at + timedelta(minutes=random.randint(5, 120)), owner_agent_id, None, team_id, None, "In Progress", "Initial assignment"))
        event_id += 1

        selected_tags = set(random.sample(TAG_BY_CATEGORY[category], k=min(len(TAG_BY_CATEGORY[category]), random.randint(1, 2))))
        if is_monday_spike or random.random() < 0.12:
            selected_tags.add("reassignment_needed")
        for tag_name in selected_tags:
            tag_id = tag_id_by_name[tag_name]
            tagged_at = created_at + timedelta(hours=random.randint(1, 12))
            case_tags.append((case_id, tag_id, tagged_at))
            events.append((event_id, case_id, "tag_added", tagged_at, owner_agent_id, None, team_id, None, None, f"Tag added: {tag_name}"))
            event_id += 1

        if first_response_at is not None:
            events.append((event_id, case_id, "first_response", first_response_at, owner_agent_id, None, team_id, None, "In Progress", "First staff response sent"))
            event_id += 1

        if random.random() < (0.35 if is_monday_spike else 0.12):
            new_team_id = random.choice([team[0] for team in TEAMS if team[0] != team_id])
            events.append((event_id, case_id, "reassigned", created_at + timedelta(hours=random.randint(8, 36)), owner_agent_id, team_id, new_team_id, "In Progress", "In Progress", "Case reassigned for specialist review"))
            event_id += 1

        if escalated:
            events.append((event_id, case_id, "escalated", created_at + timedelta(hours=random.randint(10, 60)), owner_agent_id, team_id, team_id, "In Progress", "Escalated", "Escalated for supervisor review"))
            event_id += 1

        if reopened_count:
            reopen_at = (resolved_at or created_at + timedelta(days=7)) + timedelta(hours=random.randint(8, 72))
            events.append((event_id, case_id, "reopened", reopen_at, owner_agent_id, team_id, team_id, "Resolved", "In Progress", "Student reopened after follow-up"))
            event_id += 1

        if resolved_at is not None:
            events.append((event_id, case_id, "resolved", resolved_at, owner_agent_id, team_id, team_id, "In Progress", "Resolved", "Case resolved"))
            event_id += 1
        if closed_at is not None:
            events.append((event_id, case_id, "closed", closed_at, owner_agent_id, team_id, team_id, "Resolved", "Closed", "Case closed"))
            event_id += 1

    staging_rows = [
        (1, "LEGACY-1001", "S20260017", "Financial Aid", "Unknown Agent", "Document Verification", "Normal", datetime(2026, 3, 18, 9), datetime(2026, 3, 17, 9), "Resolved before created in source export"),
        (2, "LEGACY-1002", "S99999999", "Registrar", "Registrar Agent 2", "Transcript", "Normal", datetime(2026, 2, 4, 11), datetime(2026, 2, 8, 13), "Student number not found"),
        (3, "LEGACY-1003", "S20260044", "Financial Wellness", "Financial Aid Agent 1", "Payment Plan", "High", datetime(2026, 3, 1, 10), None, "Team name does not map to active team"),
        (4, "LEGACY-1004", "S20260083", "IT Help Desk", None, "Login Issue", "Urgent", datetime(2026, 1, 19, 8), datetime(2026, 1, 19, 12), "Missing owner in source export"),
        (5, "LEGACY-1005", None, "Housing", "Housing Agent 3", "Move-in", "Low", datetime(2026, 2, 15, 15), None, "Missing student number"),
    ]

    parts = [
        "-- Generated by load.py. Synthetic data only; no real student records.\n",
        "BEGIN;\n",
        "TRUNCATE staging_case_import, case_tags, case_events, tags, cases, sla_policies, agents, teams, students RESTART IDENTITY CASCADE;\n",
        insert("students", ["student_id", "student_number", "student_level", "college", "enrollment_status", "created_at"], students),
        insert("teams", ["team_id", "team_name", "service_area"], TEAMS),
        insert("agents", ["agent_id", "team_id", "agent_name", "role_title", "active"], agents),
        insert("sla_policies", ["sla_policy_id", "team_id", "category", "priority", "first_response_hours", "resolution_hours"], policies),
        insert("tags", ["tag_id", "tag_name", "tag_group"], tags),
        insert(
            "cases",
            [
                "case_id",
                "case_number",
                "student_id",
                "team_id",
                "owner_agent_id",
                "sla_policy_id",
                "category",
                "priority",
                "status",
                "channel",
                "subject",
                "created_at",
                "first_response_at",
                "resolved_at",
                "closed_at",
                "reopened_count",
                "escalated",
            ],
            cases,
        ),
        insert("case_events", ["event_id", "case_id", "event_type", "event_at", "agent_id", "from_team_id", "to_team_id", "from_status", "to_status", "notes"], events),
        insert("case_tags", ["case_id", "tag_id", "tagged_at"], case_tags),
        insert(
            "staging_case_import",
            [
                "import_row_id",
                "source_case_number",
                "source_student_number",
                "source_team_name",
                "source_owner_name",
                "source_category",
                "source_priority",
                "source_created_at",
                "source_resolved_at",
                "import_note",
            ],
            staging_rows,
        ),
        "COMMIT;\n",
    ]
    return "\n".join(parts)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--execute", action="store_true", help="Load schema.sql and generated data into the Docker Postgres database.")
    args = parser.parse_args()

    DATA_DIR.mkdir(exist_ok=True)
    SEED_SQL.write_text(build_seed(), encoding="utf-8")
    print(f"Wrote {SEED_SQL}")

    if args.execute:
        schema = ROOT / "schema.sql"
        subprocess.run(["docker", "compose", "exec", "-T", "db", "psql", "-U", "analyst", "-d", "student_support"], input=schema.read_bytes(), check=True)
        subprocess.run(["docker", "compose", "exec", "-T", "db", "psql", "-U", "analyst", "-d", "student_support"], input=SEED_SQL.read_bytes(), check=True)
        print("Loaded schema and synthetic data into Postgres.")


if __name__ == "__main__":
    main()
