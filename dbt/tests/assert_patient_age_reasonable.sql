-- Singular test: fails (returns rows) if any patient's computed age falls
-- outside a plausible human range. Written as plain SQL rather than a
-- dbt_utils.accepted_range test so this project has zero external package
-- dependencies -- `dbt deps` is never required to run it.

select patient_id, age_years
from {{ ref('silver_patients') }}
where age_years < 0 or age_years > 120
