-- Normalized patient dimension. Still carries direct identifiers (name, SSN,
-- phone, full address) -- this is the last stop before the de-id gate, and
-- deliberately not exposed to gold/ dashboard consumers.

select
    patient_id,
    gender,
    birth_date,
    date_diff('year', birth_date, coalesce(deceased_at::date, current_date)) as age_years,
    deceased_at is not null                as is_deceased,
    family_name,
    given_name,
    ssn,
    phone,
    city,
    state,
    postal_code,
    country
from {{ ref('stg_patients') }}
where patient_id is not null
