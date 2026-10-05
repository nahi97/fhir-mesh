-- THE GATE. Everything gold/ and the dashboard read starts here.
--
-- Deliberately does NOT select: family_name, given_name, ssn, phone, city,
-- exact postal_code, exact birth_date -- the direct/quasi-identifiers HIPAA
-- Safe Harbor requires removing. postal_code collapses to a 3-digit prefix.
--
-- birth_date collapses to birth_year, and age to a band. Safe Harbor's age
-- rule covers the year too ("all elements of dates (including year)
-- indicative of such age"), so birth_year is suppressed for anyone born 90+
-- years ago -- including deceased patients whose age at death was lower,
-- since the birth year alone would still reveal it. Bands rather than exact
-- age is DSGVO-style data minimisation: nothing downstream needs single-year
-- age, and the band labels sort correctly as text.

select
    {{ pseudonymize_id('patient_id') }}                              as patient_key,
    gender,
    case
        when extract(year from current_date) - extract(year from birth_date) >= 90 then null
        else extract(year from birth_date)
    end                                                              as birth_year,
    case
        when age_years >= 90 then '90+'
        when age_years >= 80 then '80-89'
        when age_years >= 65 then '65-79'
        when age_years >= 50 then '50-64'
        when age_years >= 40 then '40-49'
        when age_years >= 30 then '30-39'
        when age_years >= 18 then '18-29'
        else '0-17'
    end                                                              as age_band,
    is_deceased,
    state,
    left(postal_code, 3)                                             as postal_code_prefix,
    country
from {{ ref('silver_patients') }}
