{{ config(materialized='table') }}

SELECT
    c.customer_id,
    e.event_date AS activity_date,
    COUNT(DISTINCT e.event_id) AS total_events,
    SUM(e.session_duration) AS total_session_seconds
FROM {{ ref('silver_customers') }} c
LEFT JOIN {{ ref('silver_events') }} e
    ON c.customer_id = e.customer_id
WHERE c.is_active = TRUE
GROUP BY c.customer_id, e.event_date