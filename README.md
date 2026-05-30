# Student Support Case Analytics

PostgreSQL mini-project that simulates a university student support case workflow and uses SQL to answer operational questions: SLA performance, backlog aging, reopen drivers, workload, and data-quality issues.

The project is designed for a Systems Analyst / data analyst portfolio. It shows how to model a messy process, validate the data behind reports, and investigate why a workflow is not performing as expected.

> Note: the dataset is synthetic and generated locally. It does not use ASU data, real student records, or any production helpdesk export.

## Project Snapshot

**Business scenario:** A university support organization wants to understand why student cases are missing SLA targets and where the case workflow is breaking down.

**Main finding:** Financial Aid first-response SLA performance drops sharply on Mondays. The SQL investigation points to a spike in `Document Verification` cases, frequent reassignment, and missing/incomplete documentation tags.

**Tech used:** PostgreSQL, Docker Compose, Python standard library.

**What this demonstrates:**

- Relational schema design for a workflow with current state and event history.
- SQL analytics using joins, aggregates, filtered counts, date logic, percentiles, and CTE-friendly investigation queries.
- Data-quality checks for nulls, impossible timestamps, missing SLA policies, and bad staging records.
- Business communication: converting query results into an operational root-cause summary.

## Repository Contents

```text
.
├── docker-compose.yml       # Local PostgreSQL container
├── schema.sql               # Tables, constraints, indexes
├── load.py                  # Synthetic data generator and database loader
├── queries.sql              # Portfolio analysis queries
├── outputs/                 # Saved CSV results from verified queries
└── README.md
```

`load.py` generates `data/seed.sql` when it runs. That file is reproducible and intentionally ignored by git.

## Data Model

The schema separates the current case record from the workflow history:

| Table | Purpose |
|---|---|
| `students` | Synthetic student/requester records |
| `teams` | Support teams such as Financial Aid, Advising, IT Help Desk, Registrar, Housing |
| `agents` | Staff assigned to support teams |
| `sla_policies` | First-response and resolution targets by team/category/priority |
| `cases` | Current case state, owner, priority, timestamps, SLA policy |
| `case_events` | Event history: created, assigned, first response, reassigned, reopened, resolved |
| `tags` | Normalized issue labels |
| `case_tags` | Many-to-many case/tag relationship |
| `staging_case_import` | Loose import table used for source-system validation checks |

Generated dataset size:

| Table | Rows |
|---|---:|
| `students` | 250 |
| `teams` | 5 |
| `agents` | 35 |
| `sla_policies` | 100 |
| `cases` | 1,200 |
| `case_events` | 7,298 |
| `case_tags` | 1,959 |
| `staging_case_import` | 5 |

## How to Run

Prerequisites:

- Docker Desktop
- Python 3

Start PostgreSQL:

```bash
docker compose up -d
```

Create the schema and load synthetic data:

```bash
python3 load.py --execute
```

Run all analysis queries:

```bash
docker compose exec -T db psql -U analyst -d student_support -f /dev/stdin < queries.sql
```

Open a SQL shell:

```bash
docker compose exec db psql -U analyst -d student_support
```

Stop the database:

```bash
docker compose down
```

## Analysis Questions

The main analysis file is [`queries.sql`](queries.sql). It answers:

1. SLA hit rate by team, category, and day of week.
2. Median time to first response by team.
3. Median time to resolution by priority.
4. Backlog aging by team.
5. Reopen rate by team and category.
6. Tags most associated with reopened cases.
7. Weekly case volume trend.
8. Assignment handoff count by team.
9. Cases breaching first-response SLA.
10. Cases breaching resolution SLA.
11. Agent workload and open cases.
12. Categories with the highest escalation rate.
13. Null critical-field checks.
14. Impossible timestamp checks.
15. Missing SLA policy and invalid staging relationship checks.

The file also includes root-cause queries that drill into the Financial Aid Monday SLA dip.

## Sample Results

Saved outputs are in [`outputs/`](outputs/).

### Financial Aid First-Response SLA by Day

| Day | Cases | First-response SLA hit rate |
|---|---:|---:|
| Sun | 45 | 64.4% |
| Mon | 160 | 18.8% |
| Tue | 47 | 74.5% |
| Wed | 41 | 85.4% |
| Thu | 40 | 82.5% |
| Fri | 42 | 21.4% |
| Sat | 33 | 18.2% |

### Backlog Aging

| Team | 3-7 days | 8-14 days | 15+ days |
|---|---:|---:|---:|
| Academic Advising | 6 | 10 | 65 |
| Financial Aid | 17 | 24 | 121 |
| Housing | 1 | 5 | 33 |
| IT Help Desk | 2 | 9 | 90 |
| Registrar | 2 | 5 | 40 |

### Reopen Drivers

| Tag | Reopened cases |
|---|---:|
| `missing_form` | 43 |
| `reassignment_needed` | 36 |
| `policy_exception` | 23 |
| `student_followup_needed` | 21 |
| `login_issue` | 18 |
| `document_verification` | 14 |

### Data-Quality Findings

| Issue | Count |
|---|---:|
| Missing case owner | 3 |
| Missing SLA policy | 2 |
| Missing first response on non-new case | 1 |

These issues are intentionally seeded. The point is to show how an analyst would detect records that could make an SLA dashboard inaccurate.

## Root-Cause Walkthrough

**Problem:** Financial Aid has weak first-response SLA performance on Mondays.

**Step 1: Confirm the pattern.**  
Financial Aid Monday SLA hit rate is only **18.8%**, with **160 Monday cases**.

**Step 2: Find the category driving volume.**

| Category | Monday cases | Avg first-response hours |
|---|---:|---:|
| Document Verification | 138 | 45.2 |
| Payment Plan | 8 | 14.9 |
| Refund | 6 | 17.7 |
| FAFSA | 4 | 15.9 |
| Scholarship | 4 | 18.8 |

**Step 3: Check operational drivers.**  
Monday Financial Aid cases are heavily tagged with workflow and intake issues:

- `reassignment_needed`
- `missing_form`
- `document_verification`
- `student_followup_needed`

**Conclusion:** The bottleneck appears before first response. The likely process issue is intake/routing for Financial Aid document-verification cases, especially cases that require reassignment or arrive with missing documents.

**Business recommendation:** Review Monday intake staffing, document-verification triage rules, and routing criteria for cases tagged `missing_form` or `reassignment_needed`.

## Design Decisions

- **Synthetic data instead of a public dataset:** Faster to ship and safer for a student-support domain. The generator creates realistic workflow messiness on purpose.
- **`cases` plus `case_events`:** `cases` gives current reporting state; `case_events` allows investigation into how the case moved through the process.
- **Nullable reporting fields:** Some nullable fields are allowed so SQL checks can surface realistic data defects.
- **Staging table:** `staging_case_import` represents the kind of raw import data analysts often validate before loading into clean reporting tables.
- **Indexes:** Added around common reporting paths: team/date, status/date, SLA policy, owner/status, event timeline, and tag analysis.

## Verification

This project was verified locally with Docker PostgreSQL:

- Schema created successfully from `schema.sql`.
- Data loaded successfully with `python3 load.py --execute`.
- All queries in `queries.sql` ran successfully.
- Representative CSV outputs were saved in `outputs/`.

The loaded database contained 1,200 cases, 7,298 case events, and 1,959 case-tag rows.
