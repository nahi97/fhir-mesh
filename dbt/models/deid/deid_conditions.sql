select
    {{ pseudonymize_id('condition_id') }}              as condition_key,
    {{ pseudonymize_id('patient_id') }}                as patient_key,
    {{ pseudonymize_id('encounter_id') }}              as encounter_key,
    clinical_status,
    snomed_code,
    condition_display,
    condition_category,
    sdoh_risk_domain,
    {{ shift_date('onset_at', 'patient_id') }}         as onset_at_shifted,
    {{ shift_date('abatement_at', 'patient_id') }}     as abatement_at_shifted,
    is_active
from {{ ref('silver_conditions') }}
