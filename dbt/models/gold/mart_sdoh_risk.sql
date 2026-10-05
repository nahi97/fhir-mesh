-- Social-determinants-of-health risk flags, one row per screened patient
-- (at least one SDOH finding on record). Each flag is a social-need domain
-- from the vocabulary seed that is still active at the end of the patient's
-- record -- an unresolved need, which is what population-health/value-based-
-- care platforms (Innovaccer, Health Catalyst) route to non-clinical
-- interventions.
--
-- Deliberately not a count of SDOH findings: Synthea re-records findings at
-- every screening visit, so a row count tracks visit volume rather than
-- social risk, and the sdoh category also holds protective findings
-- (employment, education) that carry no risk domain.

-- max() over a boolean expression is a portable OR-aggregate (DuckDB's
-- bool_or / BigQuery's logical_or aren't the same function name, but MAX on
-- a boolean works identically on both -- avoids a target.type branch here).
-- Domains must match the accepted_values on sdoh_risk_domain in seeds/_seeds.yml.
{% set risk_domains = [
    'social_isolation', 'unemployment', 'housing_insecurity', 'violence_exposure',
    'criminal_record', 'transportation_barrier', 'low_education', 'stress'
] %}

select
    patient_key,
    count(distinct case when is_active then sdoh_risk_domain end) as active_risk_domains,
    {%- for domain in risk_domains %}
    max(case when is_active and sdoh_risk_domain = '{{ domain }}' then true else false end) as flag_{{ domain }}
    {{- "," if not loop.last }}
    {%- endfor %}
from {{ ref('deid_conditions') }}
where condition_category = 'sdoh'
group by 1
