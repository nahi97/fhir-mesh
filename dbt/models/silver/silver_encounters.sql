select
    encounter_id,
    patient_id,
    status,
    class_code,
    encounter_type,
    start_at,
    end_at,
    date_diff('minute', start_at, end_at) as duration_minutes
from {{ ref('stg_encounters') }}
where patient_id is not null
