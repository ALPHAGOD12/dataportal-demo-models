{{ config(materialized='table') }}

SELECT
    account_id,
    customer_id,
    account_name,
    created_at,
    status,
    segment,
    raw_data
FROM {{ source('raw', 'accounts') }}
