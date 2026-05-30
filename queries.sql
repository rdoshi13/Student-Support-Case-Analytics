-- Student Support Case Analytics
-- Portfolio queries for operational reporting, data quality, and root-cause analysis.

-- 1. SLA hit rate by team, category, and day of week.
SELECT
    t.team_name,
    c.category,
    TO_CHAR(c.created_at, 'Dy') AS day_of_week,
    COUNT(*) AS case_count,
    ROUND(100.0 * AVG((c.first_response_at <= c.created_at + (sp.first_response_hours || ' hours')::INTERVAL)::INT), 1) AS first_response_sla_hit_pct,
    ROUND(100.0 * AVG((c.resolved_at <= c.created_at + (sp.resolution_hours || ' hours')::INTERVAL)::INT), 1) AS resolution_sla_hit_pct
FROM cases c
JOIN teams t ON t.team_id = c.team_id
JOIN sla_policies sp ON sp.sla_policy_id = c.sla_policy_id
WHERE c.first_response_at IS NOT NULL
  AND c.resolved_at IS NOT NULL
GROUP BY t.team_name, c.category, TO_CHAR(c.created_at, 'Dy'), EXTRACT(DOW FROM c.created_at)
ORDER BY t.team_name, c.category, EXTRACT(DOW FROM c.created_at);

-- 2. Median time to first response by team.
SELECT
    t.team_name,
    COUNT(*) FILTER (WHERE c.first_response_at IS NOT NULL) AS cases_with_response,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (c.first_response_at - c.created_at)) / 3600)::NUMERIC, 1) AS median_first_response_hours
FROM cases c
JOIN teams t ON t.team_id = c.team_id
WHERE c.first_response_at IS NOT NULL
GROUP BY t.team_name
ORDER BY median_first_response_hours DESC;

-- 3. Median time to resolution by priority.
SELECT
    c.priority,
    COUNT(*) AS resolved_cases,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (c.resolved_at - c.created_at)) / 3600)::NUMERIC, 1) AS median_resolution_hours
FROM cases c
WHERE c.resolved_at IS NOT NULL
GROUP BY c.priority
ORDER BY CASE c.priority WHEN 'Urgent' THEN 1 WHEN 'High' THEN 2 WHEN 'Normal' THEN 3 ELSE 4 END;

-- 4. Backlog aging buckets for currently open work.
SELECT
    t.team_name,
    CASE
        WHEN DATE '2026-04-10' - c.created_at::DATE BETWEEN 0 AND 2 THEN '0-2 days'
        WHEN DATE '2026-04-10' - c.created_at::DATE BETWEEN 3 AND 7 THEN '3-7 days'
        WHEN DATE '2026-04-10' - c.created_at::DATE BETWEEN 8 AND 14 THEN '8-14 days'
        ELSE '15+ days'
    END AS aging_bucket,
    COUNT(*) AS open_cases
FROM cases c
JOIN teams t ON t.team_id = c.team_id
WHERE c.status IN ('New', 'Waiting on Student', 'In Progress', 'Escalated')
GROUP BY t.team_name, aging_bucket
ORDER BY t.team_name, MIN(DATE '2026-04-10' - c.created_at::DATE);

-- 5. Reopen rate by team and category.
SELECT
    t.team_name,
    c.category,
    COUNT(*) AS case_count,
    SUM((c.reopened_count > 0)::INT) AS reopened_cases,
    ROUND(100.0 * AVG((c.reopened_count > 0)::INT), 1) AS reopen_rate_pct
FROM cases c
JOIN teams t ON t.team_id = c.team_id
GROUP BY t.team_name, c.category
HAVING COUNT(*) >= 10
ORDER BY reopen_rate_pct DESC, case_count DESC;

-- 6. Top tags associated with reopened cases.
SELECT
    tg.tag_name,
    COUNT(*) AS reopened_cases
FROM cases c
JOIN case_tags ct ON ct.case_id = c.case_id
JOIN tags tg ON tg.tag_id = ct.tag_id
WHERE c.reopened_count > 0
GROUP BY tg.tag_name
ORDER BY reopened_cases DESC, tg.tag_name
LIMIT 10;

-- 7. Case volume trend by week.
SELECT
    DATE_TRUNC('week', c.created_at)::DATE AS week_start,
    COUNT(*) AS opened_cases,
    COUNT(*) FILTER (WHERE c.priority IN ('High', 'Urgent')) AS high_urgency_cases
FROM cases c
GROUP BY week_start
ORDER BY week_start;

-- 8. Assignment handoff count by owning team.
SELECT
    t.team_name,
    COUNT(DISTINCT c.case_id) AS cases_with_reassignment,
    COUNT(*) AS reassignment_events
FROM case_events ce
JOIN cases c ON c.case_id = ce.case_id
JOIN teams t ON t.team_id = c.team_id
WHERE ce.event_type = 'reassigned'
GROUP BY t.team_name
ORDER BY reassignment_events DESC;

-- 9. Cases breaching first-response SLA.
SELECT
    c.case_number,
    t.team_name,
    c.category,
    c.priority,
    ROUND(EXTRACT(EPOCH FROM (c.first_response_at - c.created_at)) / 3600, 1) AS first_response_hours,
    sp.first_response_hours AS target_hours
FROM cases c
JOIN teams t ON t.team_id = c.team_id
JOIN sla_policies sp ON sp.sla_policy_id = c.sla_policy_id
WHERE c.first_response_at > c.created_at + (sp.first_response_hours || ' hours')::INTERVAL
ORDER BY first_response_hours - sp.first_response_hours DESC
LIMIT 25;

-- 10. Cases breaching resolution SLA.
SELECT
    c.case_number,
    t.team_name,
    c.category,
    c.priority,
    ROUND(EXTRACT(EPOCH FROM (c.resolved_at - c.created_at)) / 3600, 1) AS resolution_hours,
    sp.resolution_hours AS target_hours
FROM cases c
JOIN teams t ON t.team_id = c.team_id
JOIN sla_policies sp ON sp.sla_policy_id = c.sla_policy_id
WHERE c.resolved_at > c.created_at + (sp.resolution_hours || ' hours')::INTERVAL
ORDER BY resolution_hours - sp.resolution_hours DESC
LIMIT 25;

-- 11. Agent workload and open case counts.
SELECT
    t.team_name,
    a.agent_name,
    COUNT(c.case_id) AS assigned_cases,
    COUNT(*) FILTER (WHERE c.status IN ('New', 'Waiting on Student', 'In Progress', 'Escalated')) AS open_cases,
    COUNT(*) FILTER (WHERE c.status = 'Escalated') AS escalated_cases
FROM agents a
JOIN teams t ON t.team_id = a.team_id
LEFT JOIN cases c ON c.owner_agent_id = a.agent_id
GROUP BY t.team_name, a.agent_name
ORDER BY open_cases DESC, assigned_cases DESC;

-- 12. Categories with the highest escalation rate.
SELECT
    t.team_name,
    c.category,
    COUNT(*) AS case_count,
    ROUND(100.0 * AVG(c.escalated::INT), 1) AS escalation_rate_pct
FROM cases c
JOIN teams t ON t.team_id = c.team_id
GROUP BY t.team_name, c.category
HAVING COUNT(*) >= 10
ORDER BY escalation_rate_pct DESC, case_count DESC;

-- 13. Data-quality check: null critical fields.
SELECT
    'cases.owner_agent_id' AS issue,
    COUNT(*) AS issue_count
FROM cases
WHERE owner_agent_id IS NULL
UNION ALL
SELECT
    'cases.sla_policy_id' AS issue,
    COUNT(*) AS issue_count
FROM cases
WHERE sla_policy_id IS NULL
UNION ALL
SELECT
    'cases.first_response_at for non-new case' AS issue,
    COUNT(*) AS issue_count
FROM cases
WHERE first_response_at IS NULL
  AND status <> 'New';

-- 14. Data-quality check: impossible timestamps.
SELECT
    case_number,
    created_at,
    first_response_at,
    resolved_at,
    closed_at,
    CASE
        WHEN first_response_at < created_at THEN 'first_response_before_created'
        WHEN resolved_at < created_at THEN 'resolved_before_created'
        WHEN closed_at < resolved_at THEN 'closed_before_resolved'
        ELSE 'unknown'
    END AS issue
FROM cases
WHERE first_response_at < created_at
   OR resolved_at < created_at
   OR closed_at < resolved_at
ORDER BY case_number;

-- 15. Data-quality check: missing policy or invalid source relationships from staging.
SELECT
    'case_missing_sla_policy' AS issue,
    c.case_number AS record_key,
    c.category || ' / ' || c.priority AS detail
FROM cases c
WHERE c.sla_policy_id IS NULL
UNION ALL
SELECT
    'staging_unknown_student' AS issue,
    s.source_case_number AS record_key,
    COALESCE(s.source_student_number, '<null>') AS detail
FROM staging_case_import s
LEFT JOIN students st ON st.student_number = s.source_student_number
WHERE st.student_id IS NULL
UNION ALL
SELECT
    'staging_unknown_team' AS issue,
    s.source_case_number AS record_key,
    COALESCE(s.source_team_name, '<null>') AS detail
FROM staging_case_import s
LEFT JOIN teams t ON t.team_name = s.source_team_name
WHERE t.team_id IS NULL
ORDER BY issue, record_key;

-- Root cause A. Confirm where SLA performance dipped.
SELECT
    t.team_name,
    TO_CHAR(c.created_at, 'Dy') AS day_of_week,
    COUNT(*) AS case_count,
    ROUND(100.0 * AVG((c.first_response_at <= c.created_at + (sp.first_response_hours || ' hours')::INTERVAL)::INT), 1) AS first_response_sla_hit_pct
FROM cases c
JOIN teams t ON t.team_id = c.team_id
JOIN sla_policies sp ON sp.sla_policy_id = c.sla_policy_id
WHERE t.team_name = 'Financial Aid'
  AND c.first_response_at IS NOT NULL
GROUP BY t.team_name, TO_CHAR(c.created_at, 'Dy'), EXTRACT(DOW FROM c.created_at)
ORDER BY EXTRACT(DOW FROM c.created_at);

-- Root cause B. Check whether Monday volume is concentrated in one category.
SELECT
    c.category,
    COUNT(*) AS monday_cases,
    ROUND(AVG(EXTRACT(EPOCH FROM (c.first_response_at - c.created_at)) / 3600)::NUMERIC, 1) AS avg_first_response_hours
FROM cases c
JOIN teams t ON t.team_id = c.team_id
WHERE t.team_name = 'Financial Aid'
  AND EXTRACT(DOW FROM c.created_at) = 1
GROUP BY c.category
ORDER BY monday_cases DESC;

-- Root cause C. Check tags tied to the Monday Financial Aid spike.
SELECT
    tg.tag_name,
    COUNT(*) AS tagged_cases
FROM cases c
JOIN teams t ON t.team_id = c.team_id
JOIN case_tags ct ON ct.case_id = c.case_id
JOIN tags tg ON tg.tag_id = ct.tag_id
WHERE t.team_name = 'Financial Aid'
  AND EXTRACT(DOW FROM c.created_at) = 1
GROUP BY tg.tag_name
ORDER BY tagged_cases DESC;

-- Root cause D. Check whether reassignment is slowing first response.
SELECT
    CASE WHEN re.case_id IS NULL THEN 'no_reassignment' ELSE 'reassigned' END AS reassignment_group,
    COUNT(*) AS cases,
    ROUND(AVG(EXTRACT(EPOCH FROM (c.first_response_at - c.created_at)) / 3600)::NUMERIC, 1) AS avg_first_response_hours
FROM cases c
JOIN teams t ON t.team_id = c.team_id
LEFT JOIN (
    SELECT DISTINCT case_id
    FROM case_events
    WHERE event_type = 'reassigned'
) re ON re.case_id = c.case_id
WHERE t.team_name = 'Financial Aid'
  AND EXTRACT(DOW FROM c.created_at) = 1
  AND c.first_response_at IS NOT NULL
GROUP BY reassignment_group
ORDER BY avg_first_response_hours DESC;
