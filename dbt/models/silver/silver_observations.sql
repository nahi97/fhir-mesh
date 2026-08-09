{{ config(materialized='incremental', unique_key='observation_id') }}

select
    observation_id,
    patient_id,
    encounter_id,
    loinc_code,
    observation_display,
    effective_at,
    value_numeric,
    value_unit,
    value_text
from {{ ref('stg_observations') }}
where patient_id is not null
