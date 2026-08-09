select
    {{ pseudonymize_id('encounter_id') }}          as encounter_key,
    {{ pseudonymize_id('patient_id') }}            as patient_key,
    status,
    class_code,
    encounter_type,
    {{ shift_date('start_at', 'patient_id') }}     as start_at_shifted,
    {{ shift_date('end_at', 'patient_id') }}       as end_at_shifted,
    duration_minutes
from {{ ref('silver_encounters') }}
