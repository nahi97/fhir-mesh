-- Privacy-gate regression guard for Safe Harbor's age rule: a birth year 90+
-- years back is itself an identifier (it reveals an age over 89), so
-- deid_patients must suppress it. Fails (returns rows) if one gets through.

select patient_key, birth_year, age_band
from {{ ref('deid_patients') }}
where birth_year is not null
  and (age_band = '90+' or extract(year from current_date) - birth_year >= 90)
