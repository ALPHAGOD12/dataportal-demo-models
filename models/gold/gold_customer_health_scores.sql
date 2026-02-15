{{ config(materialized='table') }}

WITH customer_subscription_metrics AS (
  SELECT
    c.customer_id,
    c.segment,
    c.country,
    c.signup_date,
    c.is_active,
    c.lifetime_value,
    s.subscription_id,
    s.plan_name,
    s.status as subscription_status,
    s.start_date as subscription_start_date,
    s.end_date as subscription_end_date,
    s.mrr,
    DATEDIFF('day', s.start_date, CURRENT_DATE()) as days_since_subscription_start,
    CASE 
      WHEN s.end_date IS NOT NULL THEN DATEDIFF('day', s.end_date, CURRENT_DATE())
      ELSE NULL 
    END as days_since_subscription_end
  FROM {{ ref('silver_customers') }} c
  LEFT JOIN {{ ref('silver_subscriptions') }} s ON c.customer_id = s.customer_id
),

recent_activity_metrics AS (
  SELECT
    customer_id,
    COUNT(*) as total_events_30d,
    COUNT(DISTINCT event_date) as active_days_30d,
    MAX(event_date) as last_activity_date,
    DATEDIFF('day', MAX(event_date), CURRENT_DATE()) as days_since_last_activity,
    SUM(CASE WHEN event_type = 'login' THEN 1 ELSE 0 END) as login_events_30d,
    AVG(session_duration) as avg_session_duration_30d,
    COUNT(DISTINCT device_type) as distinct_devices_30d
  FROM {{ ref('silver_events') }}
  WHERE event_date >= DATEADD('day', -30, CURRENT_DATE())
  GROUP BY customer_id
),

health_score_calculation AS (
  SELECT
    csm.*,
    ram.total_events_30d,
    ram.active_days_30d,
    ram.last_activity_date,
    ram.days_since_last_activity,
    ram.login_events_30d,
    ram.avg_session_duration_30d,
    ram.distinct_devices_30d,
    
    -- Health score components (0-100 scale)
    CASE 
      WHEN csm.subscription_status = 'active' THEN 30
      WHEN csm.subscription_status = 'trialing' THEN 20
      WHEN csm.subscription_status = 'past_due' THEN 10
      ELSE 0
    END as subscription_score,
    
    CASE 
      WHEN ram.days_since_last_activity <= 3 THEN 25
      WHEN ram.days_since_last_activity <= 7 THEN 20
      WHEN ram.days_since_last_activity <= 14 THEN 15
      WHEN ram.days_since_last_activity <= 30 THEN 10
      ELSE 0
    END as recency_score,
    
    CASE 
      WHEN ram.active_days_30d >= 20 THEN 25
      WHEN ram.active_days_30d >= 15 THEN 20
      WHEN ram.active_days_30d >= 10 THEN 15
      WHEN ram.active_days_30d >= 5 THEN 10
      ELSE 5
    END as frequency_score,
    
    CASE 
      WHEN ram.login_events_30d >= 30 THEN 20
      WHEN ram.login_events_30d >= 20 THEN 15
      WHEN ram.login_events_30d >= 10 THEN 10
      WHEN ram.login_events_30d >= 5 THEN 5
      ELSE 0
    END as engagement_score
    
  FROM customer_subscription_metrics csm
  LEFT JOIN recent_activity_metrics ram ON csm.customer_id = ram.customer_id
)

SELECT
  customer_id,
  segment,
  country,
  plan_name,
  subscription_status,
  mrr,
  signup_date,
  subscription_start_date,
  last_activity_date,
  days_since_last_activity,
  total_events_30d,
  active_days_30d,
  login_events_30d,
  avg_session_duration_30d,
  distinct_devices_30d,
  
  -- Final health score calculation
  COALESCE(subscription_score, 0) + 
  COALESCE(recency_score, 0) + 
  COALESCE(frequency_score, 0) + 
  COALESCE(engagement_score, 0) as health_score,
  
  -- Risk categorization
  CASE 
    WHEN (COALESCE(subscription_score, 0) + COALESCE(recency_score, 0) + COALESCE(frequency_score, 0) + COALESCE(engagement_score, 0)) >= 70 THEN 'healthy'
    WHEN (COALESCE(subscription_score, 0) + COALESCE(recency_score, 0) + COALESCE(frequency_score, 0) + COALESCE(engagement_score, 0)) >= 50 THEN 'moderate'
    WHEN (COALESCE(subscription_score, 0) + COALESCE(recency_score, 0) + COALESCE(frequency_score, 0) + COALESCE(engagement_score, 0)) >= 30 THEN 'at_risk'
    ELSE 'critical'
  END as churn_risk_category,
  
  CURRENT_DATE() as snapshot_date
  
FROM health_score_calculation