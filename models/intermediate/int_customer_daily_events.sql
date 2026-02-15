{{ config(materialized='table') }}

WITH daily_events AS (
  SELECT 
    customer_id,
    event_date,
    COUNT(*) as total_events,
    SUM(CASE WHEN event_type = 'login' THEN 1 ELSE 0 END) as login_events,
    SUM(CASE WHEN event_type = 'page_view' THEN 1 ELSE 0 END) as page_view_events,
    SUM(CASE WHEN event_type = 'feature_use' THEN 1 ELSE 0 END) as feature_use_events,
    COUNT(DISTINCT device_type) as distinct_devices,
    SUM(COALESCE(session_duration, 0)) as total_session_seconds,
    AVG(COALESCE(session_duration, 0)) as avg_session_seconds,
    MAX(session_duration) as max_session_seconds
  FROM {{ ref('silver_events') }}
  WHERE event_date >= CURRENT_DATE - INTERVAL '90 days'
  GROUP BY customer_id, event_date
),

customer_context AS (
  SELECT 
    customer_id,
    segment,
    country,
    signup_date
  FROM {{ ref('silver_customers') }}
)

SELECT 
  de.customer_id,
  de.event_date,
  cc.segment,
  cc.country,
  cc.signup_date,
  DATEDIFF('day', cc.signup_date, de.event_date) as days_since_signup,
  de.total_events,
  de.login_events,
  de.page_view_events,
  de.feature_use_events,
  de.distinct_devices,
  de.total_session_seconds,
  de.avg_session_seconds,
  de.max_session_seconds,
  CASE 
    WHEN de.total_events >= 50 THEN 'high_activity'
    WHEN de.total_events >= 20 THEN 'medium_activity'
    WHEN de.total_events >= 5 THEN 'low_activity'
    ELSE 'minimal_activity'
  END as activity_level
FROM daily_events de
JOIN customer_context cc ON de.customer_id = cc.customer_id