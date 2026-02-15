{{ config(materialized='table') }}

WITH customer_subscription_data AS (
  SELECT 
    c.customer_id,
    c.segment,
    c.country,
    c.signup_date,
    s.plan_name,
    s.mrr,
    s.start_date as subscription_start_date,
    DATEDIFF('day', c.signup_date, CURRENT_DATE()) as days_since_signup,
    DATEDIFF('day', s.start_date, CURRENT_DATE()) as subscription_age_days
  FROM {{ ref('silver_customers') }} c
  INNER JOIN {{ ref('silver_subscriptions') }} s 
    ON c.customer_id = s.customer_id 
    AND s.status = 'active'
),

health_scoring AS (
  SELECT 
    *,
    -- Base MRR score (0-40 points)
    CASE 
      WHEN mrr >= 500 THEN 40
      WHEN mrr >= 200 THEN 35
      WHEN mrr >= 100 THEN 30
      WHEN mrr >= 50 THEN 25
      WHEN mrr >= 25 THEN 20
      ELSE 15
    END as mrr_score,
    
    -- Plan tier score (0-25 points)
    CASE 
      WHEN plan_name = 'enterprise' THEN 25
      WHEN plan_name = 'pro' THEN 20
      WHEN plan_name = 'basic' THEN 15
      ELSE 10
    END as plan_score,
    
    -- Tenure score (0-20 points)
    CASE 
      WHEN days_since_signup >= 365 THEN 20
      WHEN days_since_signup >= 180 THEN 15
      WHEN days_since_signup >= 90 THEN 12
      WHEN days_since_signup >= 30 THEN 8
      ELSE 5
    END as tenure_score,
    
    -- Segment bonus (0-15 points)
    CASE 
      WHEN segment = 'enterprise' THEN 15
      WHEN segment = 'mid-market' THEN 10
      WHEN segment = 'smb' THEN 5
      ELSE 0
    END as segment_score
  FROM customer_subscription_data
)

SELECT 
  customer_id,
  segment,
  plan_name,
  mrr,
  country,
  signup_date,
  subscription_start_date,
  days_since_signup,
  subscription_age_days,
  
  -- Calculate final health score
  LEAST(100, mrr_score + plan_score + tenure_score + segment_score) as health_score,
  
  -- Determine churn risk category
  CASE 
    WHEN LEAST(100, mrr_score + plan_score + tenure_score + segment_score) >= 70 THEN 'healthy'
    WHEN LEAST(100, mrr_score + plan_score + tenure_score + segment_score) >= 50 THEN 'watchlist'
    ELSE 'at_risk'
  END as churn_risk,
  
  CURRENT_DATE() as scoring_date
  
FROM health_scoring