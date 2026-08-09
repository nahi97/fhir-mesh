-- Social-determinants-of-health risk flags per patient, derived from the
-- SDOH-coded findings Synthea generates alongside clinical conditions
-- (employment status, housing, social isolation, exposure to violence).
-- This is the kind of mart population-health/value-based-care platforms
-- (Innovaccer, Health Catalyst) build to route patients to non-clinical
-- interventions, not just clinical ones.

-- max() over a boolean expression is a portable OR-aggregate (DuckDB's
-- bool_or / BigQuery's logical_or aren't the same function name, but MAX on
-- a boolean works identically on both -- avoids a target.type branch here).
-- lower()+like replaces ilike for the same reason: BigQuery has no ILIKE.
select
    patient_key,
    count(*)                                                                                    as sdoh_finding_count,
    max(lower(condition_display) like '%isolation%')                                             as flag_social_isolation,
    max(lower(condition_display) like '%unemploy%' or lower(condition_display) like '%not in labor force%') as flag_unemployment,
    max(lower(condition_display) like '%housing%')                                                as flag_housing_insecurity,
    max(lower(condition_display) like '%abuse%' or lower(condition_display) like '%violence%')    as flag_violence_exposure
from {{ ref('deid_conditions') }}
where condition_category = 'sdoh'
group by 1
