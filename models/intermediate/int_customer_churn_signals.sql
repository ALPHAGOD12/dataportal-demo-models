{{ config(materialized='table') }}

WITH customer_base AS (
  SELECT 
    customer_id,
    segment,
    country,
    signup_date,
    DATEDIFF('day', signup_date, CURRENT_DATE) as days_since_signup
  FROM {{ ref('silver_customers') }}
  WHERE is_active = TRUE
),

recent_activity AS (
  SELECT 
    customer_id,
    COUNT(*) as events_last_30d,
    COUNT(*) FILTER (WHERE event_type = 'login') as logins_last_30d,
    AVG(session_duration) as avg_session_duration_30d,
    MAX(event_date) as last_event_date,
    DATEDIFF('day', MAX(event_date), CURRENT_DATE) as days_since_last_event,
    COUNT(DISTINCT event_date) as active_days_last_30d,
    COUNT(DISTINCT device_type) as unique_devices_30d
  FROM {{ ref('silver_events') }}
  WHERE event_date >= DATEADD('day', -30, CURRENT_DATE)
  GROUP BY customer_id
),

prior_activity AS (
  SELECT 
    customer_id,
    COUNT(*) as events_prior_30d,
    AVG(session_duration) as avg_session_duration_prior_30d
  FROM {{ ref('silver_events') }}
  WHERE event_date >= DATEADD('day', -60, CURRENT_DATE)
    AND event_date < DATEADD('day', -30, CURRENT_DATE)
  GROUP BY customer_id
),

subscription_signals AS (
  SELECT 
    customer_id,
    plan_name,
    status as subscription_status,
    mrr,
    DATEDIFF('day', start_date, CURRENT_DATE) as subscription_age_days,
    CASE WHEN status = 'past_due' THEN 1 ELSE 0 END as is_past_due,
    CASE WHEN status = 'on_hold' THEN 1 ELSE 0 END as is_on_hold,
    ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY start_date DESC) as rn
  FROM {{ ref('silver_subscriptions') }}
)

SELECT 
  cb.customer_id,
  cb.segment,
  cb.country,
  cb.signup_date,
  cb.days_since_signup,
  ss.plan_name,
  ss.subscription_status,
  ss.mrr,
  ss.subscription_age_days,
  ss.is_past_due,
  ss.is_on_hold,
  COALESCE(ra.events_last_30d, 0) as events_last_30d,
  COALESCE(ra.logins_last_30d, 0) as logins_last_30d,
  COALESCE(ra.avg_session_duration_30d, 0) as avg_session_duration_30d,
  ra.last_event_date,
  COALESCE(ra.days_since_last_event, 999) as days_since_last_event,
  COALESCE(ra.active_days_last_30d, 0) as active_days_last_30d,
  COALESCE(ra.unique_devices_30d, 0) as unique_devices_30d,
  COALESCE(pa.events_prior_30d, 0) as events_prior_30d,
  COALESCE(pa.avg_session_duration_prior_30d, 0) as avg_session_duration_prior_30d,
  CASE 
    WHEN pa.events_prior_30d = 0 THEN 0
    ELSE ((ra.events_last_30d - pa.events_prior_30d) * 100.0 / pa.events_prior_30d)
  END as activity_decline_pct,
  CASE 
    WHEN pa.avg_session_duration_prior_30d = 0 THEN 0
    ELSE ((ra.avg_session_duration_30d - pa.avg_session_duration_prior_30d) * 100.0 / pa.avg_session_duration_prior_30d)
  END as session_duration_decline_pct,
  CURRENT_DATE as signal_date
FROM customer_base cb
LEFT JOIN recent_activity ra ON cb.customer_id = ra.customer_id
LEFT JOIN prior_activity pa ON cb.customer_id = pa.customer_id
LEFT JOIN subscription_signals ss ON cb.customer_id = ss.customer_id AND ss.rn = 1