{{ config(materialized='table') }}

SELECT
    a.customer_id,
    c.segment,
    s.mrr,
    a.total_events,
    LEAST(100, GREATEST(0, (a.total_events * 2) + 20)) AS health_score
FROM {{ ref('int_customer_daily_activity') }} a
JOIN {{ ref('silver_customers') }} c ON a.customer_id = c.customer_id
LEFT JOIN {{ ref('silver_subscriptions') }} s ON c.customer_id = s.customer_id