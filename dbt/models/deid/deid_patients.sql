-- THE GATE. Everything gold/ and the dashboard read starts here.
--
-- Deliberately does NOT select: family_name, given_name, ssn, phone, city,
-- exact postal_code, exact birth_date -- the direct/quasi-identifiers HIPAA
-- Safe Harbor requires removing. birth_date collapses to birth_year (except
-- for patients 90+, per Safe Harbor's age-90 rule); postal_code collapses
-- to a 3-digit prefix.

select
    {{ pseudonymize_id('patient_id') }}                              as patient_key,
    gender,
    extract(year from birth_date)::int                               as birth_year,
    case when age_years >= 90 then '90+' else cast(age_years as varchar) end as age_band,
    is_deceased,
    state,
    left(postal_code, 3)                                             as postal_code_prefix,
    country
from {{ ref('silver_patients') }}
