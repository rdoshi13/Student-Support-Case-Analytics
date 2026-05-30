DROP TABLE IF EXISTS staging_case_import;
DROP TABLE IF EXISTS case_tags;
DROP TABLE IF EXISTS case_events;
DROP TABLE IF EXISTS tags;
DROP TABLE IF EXISTS cases;
DROP TABLE IF EXISTS sla_policies;
DROP TABLE IF EXISTS agents;
DROP TABLE IF EXISTS teams;
DROP TABLE IF EXISTS students;

CREATE TABLE students (
    student_id INTEGER PRIMARY KEY,
    student_number TEXT NOT NULL UNIQUE,
    student_level TEXT NOT NULL CHECK (student_level IN ('First Year', 'Sophomore', 'Junior', 'Senior', 'Graduate')),
    college TEXT NOT NULL,
    enrollment_status TEXT NOT NULL CHECK (enrollment_status IN ('Enrolled', 'Leave', 'Recently Admitted')),
    created_at TIMESTAMP NOT NULL
);

CREATE TABLE teams (
    team_id INTEGER PRIMARY KEY,
    team_name TEXT NOT NULL UNIQUE,
    service_area TEXT NOT NULL
);

CREATE TABLE agents (
    agent_id INTEGER PRIMARY KEY,
    team_id INTEGER NOT NULL REFERENCES teams(team_id),
    agent_name TEXT NOT NULL,
    role_title TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE sla_policies (
    sla_policy_id INTEGER PRIMARY KEY,
    team_id INTEGER NOT NULL REFERENCES teams(team_id),
    category TEXT NOT NULL,
    priority TEXT NOT NULL CHECK (priority IN ('Low', 'Normal', 'High', 'Urgent')),
    first_response_hours INTEGER NOT NULL CHECK (first_response_hours > 0),
    resolution_hours INTEGER NOT NULL CHECK (resolution_hours > 0),
    UNIQUE (team_id, category, priority)
);

CREATE TABLE cases (
    case_id INTEGER PRIMARY KEY,
    case_number TEXT NOT NULL UNIQUE,
    student_id INTEGER NOT NULL REFERENCES students(student_id),
    team_id INTEGER NOT NULL REFERENCES teams(team_id),
    owner_agent_id INTEGER REFERENCES agents(agent_id),
    sla_policy_id INTEGER REFERENCES sla_policies(sla_policy_id),
    category TEXT NOT NULL,
    priority TEXT NOT NULL CHECK (priority IN ('Low', 'Normal', 'High', 'Urgent')),
    status TEXT NOT NULL CHECK (status IN ('New', 'Waiting on Student', 'In Progress', 'Escalated', 'Resolved', 'Closed')),
    channel TEXT NOT NULL CHECK (channel IN ('Portal', 'Email', 'Phone', 'Chat', 'Walk-in')),
    subject TEXT NOT NULL,
    created_at TIMESTAMP NOT NULL,
    first_response_at TIMESTAMP,
    resolved_at TIMESTAMP,
    closed_at TIMESTAMP,
    reopened_count INTEGER NOT NULL DEFAULT 0 CHECK (reopened_count >= 0),
    escalated BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE case_events (
    event_id INTEGER PRIMARY KEY,
    case_id INTEGER NOT NULL REFERENCES cases(case_id),
    event_type TEXT NOT NULL CHECK (
        event_type IN (
            'created',
            'assigned',
            'first_response',
            'status_change',
            'tag_added',
            'reassigned',
            'escalated',
            'reopened',
            'resolved',
            'closed',
            'student_reply'
        )
    ),
    event_at TIMESTAMP NOT NULL,
    agent_id INTEGER REFERENCES agents(agent_id),
    from_team_id INTEGER REFERENCES teams(team_id),
    to_team_id INTEGER REFERENCES teams(team_id),
    from_status TEXT,
    to_status TEXT,
    notes TEXT
);

CREATE TABLE tags (
    tag_id INTEGER PRIMARY KEY,
    tag_name TEXT NOT NULL UNIQUE,
    tag_group TEXT NOT NULL
);

CREATE TABLE case_tags (
    case_id INTEGER NOT NULL REFERENCES cases(case_id),
    tag_id INTEGER NOT NULL REFERENCES tags(tag_id),
    tagged_at TIMESTAMP NOT NULL,
    PRIMARY KEY (case_id, tag_id)
);

-- Landing/staging rows intentionally allow broken keys to show data-quality checks.
CREATE TABLE staging_case_import (
    import_row_id INTEGER PRIMARY KEY,
    source_case_number TEXT NOT NULL,
    source_student_number TEXT,
    source_team_name TEXT,
    source_owner_name TEXT,
    source_category TEXT,
    source_priority TEXT,
    source_created_at TIMESTAMP,
    source_resolved_at TIMESTAMP,
    import_note TEXT
);

CREATE INDEX idx_cases_team_created ON cases(team_id, created_at);
CREATE INDEX idx_cases_status_created ON cases(status, created_at);
CREATE INDEX idx_cases_sla_policy ON cases(sla_policy_id);
CREATE INDEX idx_cases_owner_status ON cases(owner_agent_id, status);
CREATE INDEX idx_case_events_case_time ON case_events(case_id, event_at);
CREATE INDEX idx_case_events_type_time ON case_events(event_type, event_at);
CREATE INDEX idx_case_tags_tag ON case_tags(tag_id, case_id);
