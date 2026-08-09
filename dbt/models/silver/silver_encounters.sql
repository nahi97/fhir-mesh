{{ config(materialized='incremental', unique_key='encounter_id') }}

select
    encounter_id,
    patient_id,
    status,
    class_code,
    encounter_type,
    start_at,
    end_at,
    {% if target.type == 'bigquery' %}
    -- TIMESTAMP_DIFF, not DATE_DIFF, since start_at/end_at are timestamps;
    -- argument order is (later, earlier, part).
    timestamp_diff(end_at, start_at, minute) as duration_minutes
    {% else %}
    date_diff('minute', start_at, end_at) as duration_minutes
    {% endif %}
from {{ ref('stg_encounters') }}
where patient_id is not null
