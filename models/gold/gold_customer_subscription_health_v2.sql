{{ config(materialized='table') }}

WITH customer_subscription_base AS (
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
    CURRENT_DATE as snapshot_date
  FROM {{ ref('silver_customers') }} c
  LEFT JOIN {{ ref('silver_subscriptions') }} s
    ON c.customer_id = s.customer_id
),

customer_event_metrics AS (
  SELECT 
    customer_id,
    COUNT(*) as total_events_30d,
    COUNT(DISTINCT event_date) as active_days_30d,
    COUNT(CASE WHEN event_type = 'login' THEN 1 END) as login_events_30d,
    AVG(session_duration) as avg_session_duration_30d,
    COUNT(DISTINCT device_type) as distinct_devices_30d,
    MAX(event_date) as last_activity_date
  FROM {{ ref('silver_events') }}
  WHERE event_date >= CURRENT_DATE - 30
  GROUP BY customer_id
),

health_score_calculation AS (
  SELECT 
    csb.*,
    COALESCE(cem.total_events_30d, 0) as total_events_30d,
    COALESCE(cem.active_days_30d, 0) as active_days_30d,
    COALESCE(cem.login_events_30d, 0) as login_events_30d,
    COALESCE(cem.avg_session_duration_30d, 0) as avg_session_duration_30d,
    COALESCE(cem.distinct_devices_30d, 0) as distinct_devices_30d,
    cem.last_activity_date,
    COALESCE(DATEDIFF('day', cem.last_activity_date, CURRENT_DATE), 999) as days_since_last_activity,
    
    -- Health score components (0-100 scale)
    CASE 
      WHEN csb.subscription_status = 'active' THEN 40
      WHEN csb.subscription_status = 'trialing' THEN 30
      WHEN csb.subscription_status = 'past_due' THEN 10
      ELSE 0
    END as subscription_health_score,
    
    LEAST(30, COALESCE(cem.active_days_30d, 0) * 1.0) as usage_frequency_score,
    
    CASE 
      WHEN COALESCE(cem.total_events_30d, 0) >= 100 THEN 20
      WHEN COALESCE(cem.total_events_30d, 0) >= 50 THEN 15
      WHEN COALESCE(cem.total_events_30d, 0) >= 20 THEN 10
      WHEN COALESCE(cem.total_events_30d, 0) >= 5 THEN 5
      ELSE 0
    END as engagement_score,
    
    CASE 
      WHEN COALESCE(DATEDIFF('day', cem.last_activity_date, CURRENT_DATE), 999) <= 7 THEN 10
      WHEN COALESCE(DATEDIFF('day', cem.last_activity_date, CURRENT_DATE), 999) <= 14 THEN 5
      ELSE 0
    END as recency_score
    
  FROM customer_subscription_base csb
  LEFT JOIN customer_event_metrics cem
    ON csb.customer_id = cem.customer_id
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
  
  -- Calculate final health score
  (subscription_health_score + usage_frequency_score + engagement_score + recency_score) as health_score,
  
  -- Risk categorization
  CASE 
    WHEN (subscription_health_score + usage_frequency_score + engagement_score + recency_score) >= 80 THEN 'healthy'
    WHEN (subscription_health_score + usage_frequency_score + engagement_score + recency_score) >= 60 THEN 'moderate'
    WHEN (subscription_health_score + usage_frequency_score + engagement_score + recency_score) >= 30 THEN 'at_risk'
    ELSE 'critical'
  END as churn_risk_category,
  
  snapshot_date
  
FROM health_score_calculation
WHERE customer_id IS NOT NULL