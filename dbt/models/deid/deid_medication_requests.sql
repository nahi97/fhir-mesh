select
    {{ pseudonymize_id('medication_request_id') }} as medication_request_key,
    {{ pseudonymize_id('patient_id') }}            as patient_key,
    {{ pseudonymize_id('encounter_id') }}          as encounter_key,
    status,
    intent,
    rxnorm_code,
    medication_display,
    {{ shift_date('authored_at', 'patient_id') }}  as authored_at_shifted
from {{ ref('silver_medication_requests') }}
