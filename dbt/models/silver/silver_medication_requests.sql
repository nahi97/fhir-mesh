{{ config(materialized='incremental', unique_key='medication_request_id') }}

select
    medication_request_id,
    patient_id,
    encounter_id,
    status,
    intent,
    rxnorm_code,
    medication_display,
    authored_at
from {{ ref('stg_medication_requests') }}
where patient_id is not null
