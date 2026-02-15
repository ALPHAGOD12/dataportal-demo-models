{{ config(materialized='table') }}

SELECT
    customer_id,
    email,
    segment,
    country,
    signup_date,
    is_active,
    lifetime_value
FROM {{ ref('bronze_account') }}
