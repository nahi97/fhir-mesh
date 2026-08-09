select
    {{ pseudonymize_id('observation_id') }}        as observation_key,
    {{ pseudonymize_id('patient_id') }}            as patient_key,
    {{ pseudonymize_id('encounter_id') }}          as encounter_key,
    loinc_code,
    observation_display,
    {{ shift_date('effective_at', 'patient_id') }} as effective_at_shifted,
    value_numeric,
    value_unit,
    value_text
from {{ ref('silver_observations') }}
