{{ config(materialized='table') }}

SELECT
    event_id,
    customer_id,
    event_type,
    event_ts,
    device_type,
    raw_data
FROM {{ source('raw', 'events') }}
