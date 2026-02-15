{{ config(materialized='table') }}

SELECT
    subscription_id,
    customer_id,
    plan_name,
    status,
    start_date,
    end_date,
    mrr
FROM {{ ref('bronze_account') }}
