-- Social-determinants-of-health risk flags per patient, derived from the
-- SDOH-coded findings Synthea generates alongside clinical conditions
-- (employment status, housing, social isolation, exposure to violence).
-- This is the kind of mart population-health/value-based-care platforms
-- (Innovaccer, Health Catalyst) build to route patients to non-clinical
-- interventions, not just clinical ones.

select
    patient_key,
    count(*)                                                                          as sdoh_finding_count,
    bool_or(condition_display ilike '%isolation%')                                    as flag_social_isolation,
    bool_or(condition_display ilike '%unemploy%' or condition_display ilike '%not in labor force%') as flag_unemployment,
    bool_or(condition_display ilike '%housing%')                                      as flag_housing_insecurity,
    bool_or(condition_display ilike '%abuse%' or condition_display ilike '%violence%') as flag_violence_exposure
from {{ ref('deid_conditions') }}
where condition_category = 'sdoh'
group by 1
