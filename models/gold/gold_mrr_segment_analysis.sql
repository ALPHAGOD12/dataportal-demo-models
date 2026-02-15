{{ config(materialized='table') }}

WITH current_month_data AS (
  SELECT 
    month_year,
    segment,
    plan_name,
    SUM(active_customers) AS total_customers,
    SUM(active_subscriptions) AS total_subscriptions,
    SUM(total_mrr) AS segment_plan_mrr,
    ROUND(AVG(avg_mrr_per_customer), 2) AS avg_customer_value,
    COUNT(DISTINCT country) AS countries_served
  FROM {{ ref('int_monthly_subscription_metrics') }}
  GROUP BY month_year, segment, plan_name
),

previous_month_data AS (
  SELECT 
    month_year,
    segment,
    plan_name,
    segment_plan_mrr AS prev_mrr,
    total_customers AS prev_customers
  FROM current_month_data
),

growth_calculations AS (
  SELECT 
    curr.month_year,
    curr.segment,
    curr.plan_name,
    curr.total_customers,
    curr.total_subscriptions,
    curr.segment_plan_mrr,
    curr.avg_customer_value,
    curr.countries_served,
    prev.prev_mrr,
    prev.prev_customers,
    CASE 
      WHEN prev.prev_mrr IS NULL OR prev.prev_mrr = 0 THEN NULL
      ELSE ROUND(((curr.segment_plan_mrr - prev.prev_mrr) / prev.prev_mrr) * 100, 2)
    END AS mrr_growth_rate_pct,
    CASE 
      WHEN prev.prev_customers IS NULL OR prev.prev_customers = 0 THEN NULL
      ELSE ROUND(((curr.total_customers - prev.prev_customers) / prev.prev_customers) * 100, 2)
    END AS customer_growth_rate_pct,
    curr.segment_plan_mrr - COALESCE(prev.prev_mrr, 0) AS mrr_change_amount
  FROM current_month_data curr
  LEFT JOIN previous_month_data prev ON (
    prev.month_year = ADD_MONTHS(curr.month_year, -1)
    AND prev.segment = curr.segment
    AND prev.plan_name = curr.plan_name
  )
)

SELECT 
  month_year,
  segment,
  plan_name,
  total_customers,
  total_subscriptions,
  segment_plan_mrr,
  avg_customer_value,
  countries_served,
  prev_mrr AS previous_month_mrr,
  mrr_growth_rate_pct,
  customer_growth_rate_pct,
  mrr_change_amount,
  CASE 
    WHEN mrr_growth_rate_pct IS NULL THEN 'New Segment/Plan'
    WHEN mrr_growth_rate_pct >= 20 THEN 'High Growth'
    WHEN mrr_growth_rate_pct >= 5 THEN 'Steady Growth'
    WHEN mrr_growth_rate_pct >= -5 THEN 'Stable'
    WHEN mrr_growth_rate_pct >= -15 THEN 'Declining'
    ELSE 'Critical Decline'
  END AS growth_category,
  ROW_NUMBER() OVER (PARTITION BY month_year ORDER BY segment_plan_mrr DESC) AS mrr_rank_within_month
FROM growth_calculations
ORDER BY month_year DESC, segment_plan_mrr DESC