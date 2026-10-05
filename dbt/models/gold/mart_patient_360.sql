-- One row per (de-identified) patient: condition burden by category, active
-- social-risk domains, encounter utilization, medication count. The base
-- table the dashboard's cohort view reads. Reads deid_* (and mart_sdoh_risk,
-- built from it) -- never silver/raw.

with condition_counts as (
    select patient_key, condition_category, count(*) as condition_count
    from {{ ref('deid_conditions') }}
    group by 1, 2
),

condition_pivot as (
    select
        patient_key,
        sum(case when condition_category = 'cardiometabolic' then condition_count else 0 end) as cardiometabolic_conditions,
        sum(case when condition_category = 'respiratory' then condition_count else 0 end)     as respiratory_conditions,
        sum(condition_count)                                                                  as total_conditions
    from condition_counts
    group by 1
),

encounter_agg as (
    select patient_key, count(*) as encounter_count, avg(duration_minutes) as avg_encounter_minutes
    from {{ ref('deid_encounters') }}
    group by 1
),

medication_agg as (
    select patient_key, count(*) as medication_count
    from {{ ref('deid_medication_requests') }}
    group by 1
)

select
    p.patient_key,
    p.gender,
    p.age_band,
    p.state,
    coalesce(c.cardiometabolic_conditions, 0) as cardiometabolic_conditions,
    coalesce(c.respiratory_conditions, 0)     as respiratory_conditions,
    coalesce(s.active_risk_domains, 0)        as active_sdoh_risk_domains,
    coalesce(c.total_conditions, 0)           as total_conditions,
    coalesce(e.encounter_count, 0)            as encounter_count,
    e.avg_encounter_minutes,
    coalesce(m.medication_count, 0)           as medication_count,
    coalesce(c.cardiometabolic_conditions, 0) > 0 as in_cardiometabolic_cohort
from {{ ref('deid_patients') }} p
left join condition_pivot c on p.patient_key = c.patient_key
left join {{ ref('mart_sdoh_risk') }} s on p.patient_key = s.patient_key
left join encounter_agg e on p.patient_key = e.patient_key
left join medication_agg m on p.patient_key = m.patient_key
