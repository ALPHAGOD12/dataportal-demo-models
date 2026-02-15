{{ config(materialized='table') }}

WITH customer_activity_trends AS (
  SELECT 
    customer_id,
    segment,
    country,
    signup_date,
    -- Last 7 days metrics
    SUM(CASE WHEN event_date >= CURRENT_DATE - 7 THEN total_events ELSE 0 END) as events_7d,
    SUM(CASE WHEN event_date >= CURRENT_DATE - 7 THEN login_events ELSE 0 END) as logins_7d,
    SUM(CASE WHEN event_date >= CURRENT_DATE - 7 THEN total_session_seconds ELSE 0 END) as session_time_7d,
    COUNT(DISTINCT CASE WHEN event_date >= CURRENT_DATE - 7 THEN event_date END) as active_days_7d,
    -- Last 30 days metrics
    SUM(CASE WHEN event_date >= CURRENT_DATE - 30 THEN total_events ELSE 0 END) as events_30d,
    SUM(CASE WHEN event_date >= CURRENT_DATE - 30 THEN login_events ELSE 0 END) as logins_30d,
    SUM(CASE WHEN event_date >= CURRENT_DATE - 30 THEN total_session_seconds ELSE 0 END) as session_time_30d,
    COUNT(DISTINCT CASE WHEN event_date >= CURRENT_DATE - 30 THEN event_date END) as active_days_30d,
    MAX(event_date) as last_activity_date
  FROM {{ ref('int_customer_daily_events') }}
  WHERE event_date >= CURRENT_DATE - 90
  GROUP BY customer_id, segment, country, signup_date
),

subscription_health AS (
  SELECT 
    customer_id,
    plan_name,
    status as subscription_status,
    start_date as subscription_start_date,
    mrr,
    DATEDIFF('day', start_date, CURRENT_DATE) as subscription_age_days
  FROM {{ ref('silver_subscriptions') }}
  WHERE status = 'active'
),

churn_risk_scoring AS (
  SELECT 
    cat.*,
    sh.plan_name,
    sh.subscription_status,
    sh.subscription_start_date,
    sh.mrr,
    sh.subscription_age_days,
    DATEDIFF('day', cat.last_activity_date, CURRENT_DATE) as days_since_last_activity,
    
    -- Calculate churn risk score (0-100, higher = more risk)
    CASE 
      WHEN cat.last_activity_date IS NULL THEN 100
      WHEN DATEDIFF('day', cat.last_activity_date, CURRENT_DATE) >= 14 THEN 90
      WHEN DATEDIFF('day', cat.last_activity_date, CURRENT_DATE) >= 7 THEN 70
      WHEN cat.events_7d = 0 THEN 80
      WHEN cat.logins_7d = 0 THEN 75
      ELSE LEAST(100, 20 + 
        (CASE WHEN cat.events_30d < 10 THEN 30 ELSE 0 END) +
        (CASE WHEN cat.active_days_30d < 5 THEN 25 ELSE 0 END) +
        (CASE WHEN cat.session_time_30d < 1800 THEN 20 ELSE 0 END) +
        (CASE WHEN sh.subscription_age_days < 30 THEN 15 ELSE 0 END)
      )
    END as churn_risk_score
  FROM customer_activity_trends cat
  LEFT JOIN subscription_health sh ON cat.customer_id = sh.customer_id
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
  subscription_age_days,
  last_activity_date,
  days_since_last_activity,
  events_7d,
  logins_7d,
  session_time_7d,
  active_days_7d,
  events_30d,
  logins_30d,
  session_time_30d,
  active_days_30d,
  churn_risk_score,
  CASE 
    WHEN churn_risk_score >= 85 THEN 'critical'
    WHEN churn_risk_score >= 65 THEN 'high_risk'
    WHEN churn_risk_score >= 45 THEN 'moderate_risk'
    WHEN churn_risk_score >= 25 THEN 'low_risk'
    ELSE 'healthy'
  END as churn_risk_category,
  CASE 
    WHEN subscription_status != 'active' THEN 'inactive_subscription'
    WHEN days_since_last_activity >= 14 THEN 'dormant'
    WHEN days_since_last_activity >= 7 THEN 'declining'
    WHEN events_7d = 0 THEN 'no_recent_activity'
    WHEN active_days_7d >= 5 THEN 'engaged'
    ELSE 'moderate_engagement'
  END as engagement_status,
  CURRENT_DATE as assessment_date
FROM churn_risk_scoring
WHERE customer_id IS NOT NULL