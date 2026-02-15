{{ config(materialized='table') }}

WITH churn_scoring AS (
  SELECT 
    *,
    -- Activity risk scoring (0-30 points)
    CASE 
      WHEN events_last_30d = 0 THEN 30
      WHEN events_last_30d < 5 THEN 25
      WHEN events_last_30d < 15 THEN 15
      WHEN events_last_30d < 30 THEN 8
      ELSE 0
    END as activity_risk_score,
    
    -- Engagement decline risk (0-25 points)
    CASE 
      WHEN activity_decline_pct <= -80 THEN 25
      WHEN activity_decline_pct <= -60 THEN 20
      WHEN activity_decline_pct <= -40 THEN 15
      WHEN activity_decline_pct <= -20 THEN 10
      WHEN activity_decline_pct <= 0 THEN 5
      ELSE 0
    END as decline_risk_score,
    
    -- Recency risk scoring (0-20 points)
    CASE 
      WHEN days_since_last_event >= 21 THEN 20
      WHEN days_since_last_event >= 14 THEN 15
      WHEN days_since_last_event >= 7 THEN 10
      WHEN days_since_last_event >= 3 THEN 5
      ELSE 0
    END as recency_risk_score,
    
    -- Payment/subscription risk (0-15 points)
    CASE 
      WHEN is_past_due = 1 THEN 15
      WHEN is_on_hold = 1 THEN 12
      WHEN subscription_status = 'trialing' AND subscription_age_days > 14 THEN 8
      ELSE 0
    END as payment_risk_score,
    
    -- Session quality risk (0-10 points)
    CASE 
      WHEN avg_session_duration_30d = 0 THEN 10
      WHEN avg_session_duration_30d < 60 THEN 8
      WHEN avg_session_duration_30d < 180 THEN 5
      WHEN session_duration_decline_pct <= -50 THEN 7
      WHEN session_duration_decline_pct <= -25 THEN 3
      ELSE 0
    END as session_quality_risk_score
  FROM {{ ref('int_customer_churn_signals') }}
),

final_scoring AS (
  SELECT 
    *,
    (activity_risk_score + decline_risk_score + recency_risk_score + payment_risk_score + session_quality_risk_score) as total_risk_score,
    
    -- Convert to probability (risk score 0-100 maps to churn probability 0-95%)
    LEAST(95, (activity_risk_score + decline_risk_score + recency_risk_score + payment_risk_score + session_quality_risk_score) * 0.95) as churn_probability_30d
  FROM churn_scoring
)

SELECT 
  customer_id,
  segment,
  country,
  plan_name,
  subscription_status,
  mrr,
  days_since_signup,
  subscription_age_days,
  events_last_30d,
  logins_last_30d,
  active_days_last_30d,
  days_since_last_event,
  activity_decline_pct,
  session_duration_decline_pct,
  total_risk_score,
  churn_probability_30d,
  CASE 
    WHEN churn_probability_30d >= 75 THEN 'critical'
    WHEN churn_probability_30d >= 50 THEN 'high_risk'
    WHEN churn_probability_30d >= 25 THEN 'moderate_risk'
    WHEN churn_probability_30d >= 10 THEN 'low_risk'
    ELSE 'healthy'
  END as risk_category,
  
  CASE 
    WHEN churn_probability_30d >= 75 THEN 'Immediate intervention required'
    WHEN churn_probability_30d >= 50 THEN 'Proactive outreach recommended'
    WHEN churn_probability_30d >= 25 THEN 'Monitor closely'
    WHEN churn_probability_30d >= 10 THEN 'Standard monitoring'
    ELSE 'No action needed'
  END as recommended_action,
  
  -- Risk factor breakdown for transparency
  activity_risk_score,
  decline_risk_score,
  recency_risk_score,
  payment_risk_score,
  session_quality_risk_score,
  
  -- Revenue at risk calculation
  mrr * (churn_probability_30d / 100) as revenue_at_risk,
  
  signal_date as forecast_date
FROM final_scoring
ORDER BY churn_probability_30d DESC, mrr DESC