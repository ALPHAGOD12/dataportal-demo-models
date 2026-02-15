{{ config(materialized='table') }}

SELECT 
    c.customer_id,
    c.segment,
    c.country,
    c.signup_date,
    COALESCE(e.total_events, 0) as total_events,
    COALESCE(e.total_session_seconds, 0) as total_session_seconds,
    e.last_activity_date,
    CASE 
        WHEN e.last_activity_date IS NULL THEN 'never_active'
        WHEN e.last_activity_date >= CURRENT_DATE - 7 THEN 'active_7d'
        WHEN e.last_activity_date >= CURRENT_DATE - 30 THEN 'active_30d'
        ELSE 'inactive'
    END as activity_status,
    CASE 
        WHEN e.last_activity_date IS NOT NULL 
        THEN DATE_DIFF('day', e.last_activity_date, CURRENT_DATE)
        ELSE NULL
    END as days_since_last_activity

FROM {{ ref('silver_customers') }} c
LEFT JOIN (
    SELECT 
        customer_id,
        COUNT(*) as total_events,
        SUM(COALESCE(session_duration, 0)) as total_session_seconds,
        MAX(event_date) as last_activity_date
    FROM {{ ref('silver_events') }}
    GROUP BY customer_id
) e ON c.customer_id = e.customer_id

WHERE c.is_active = true