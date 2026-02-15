{{ config(materialized='table') }}

SELECT
    event_id,
    customer_id,
    event_type,
    CAST(event_ts AS DATE) AS event_date,
    device_type,
    session_duration
FROM {{ ref('bronze_events') }}
WHERE event_type IS NOT NULL
