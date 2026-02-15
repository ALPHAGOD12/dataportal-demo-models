{{ config(materialized='table') }}

WITH monthly_spine AS (
  SELECT DISTINCT
    DATE_TRUNC('month', start_date) AS month_year
  FROM {{ ref('silver_subscriptions') }}
  WHERE start_date >= '2020-01-01'
),

active_subscriptions AS (
  SELECT 
    s.subscription_id,
    s.customer_id,
    s.plan_name,
    s.status,
    s.mrr,
    c.segment,
    c.country,
    DATE_TRUNC('month', s.start_date) AS start_month,
    DATE_TRUNC('month', COALESCE(s.end_date, CURRENT_DATE())) AS end_month
  FROM {{ ref('silver_subscriptions') }} s
  JOIN {{ ref('silver_customers') }} c ON s.customer_id = c.customer_id
)

SELECT 
  ms.month_year,
  asub.segment,
  asub.plan_name,
  asub.country,
  COUNT(DISTINCT asub.customer_id) AS active_customers,
  COUNT(DISTINCT asub.subscription_id) AS active_subscriptions,
  SUM(asub.mrr) AS total_mrr,
  AVG(asub.mrr) AS avg_mrr_per_customer,
  MIN(asub.mrr) AS min_mrr,
  MAX(asub.mrr) AS max_mrr
FROM monthly_spine ms
JOIN active_subscriptions asub ON (
  ms.month_year >= asub.start_month 
  AND ms.month_year < asub.end_month
)
GROUP BY 
  ms.month_year,
  asub.segment,
  asub.plan_name,
  asub.country
ORDER BY ms.month_year, asub.segment, asub.plan_name