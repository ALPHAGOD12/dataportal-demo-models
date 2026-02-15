{{ config(materialized='table') }}

SELECT
    a.customer_id,
    c.segment,
    c.country,
    s.plan_name,
    s.status AS subscription_status,
    s.mrr,
    a.activity_date AS snapshot_date,
    a.total_events,
    a.login_count,
    a.total_session_seconds,
    a.distinct_devices,
    -- Health score: weighted combination of activity signals
    LEAST(100, GREATEST(0,
        (a.login_count * 15) +
        (LEAST(a.total_events, 20) * 2) +
        (CASE WHEN a.total_session_seconds > 1800 THEN 20 ELSE a.total_session_seconds / 90 END) +
        (CASE WHEN s.status = 'active' THEN 20 ELSE 0 END)
    )) AS health_score,
    CASE
        WHEN a.login_count = 0 THEN 'critical'
        WHEN a.login_count <= 2 AND a.total_events < 5 THEN 'at_risk'
        WHEN a.login_count <= 4 THEN 'moderate'
        ELSE 'healthy'
    END AS churn_risk_category
FROM {{ ref('int_customer_daily_activity') }} a
JOIN {{ ref('silver_customers') }} c ON a.customer_id = c.customer_id
LEFT JOIN {{ ref('silver_subscriptions') }} s ON c.customer_id = s.customer_id
