-- Category-level prevalence, for the cohort overview chart.

select
    condition_category,
    count(distinct patient_key)                                                   as distinct_patients,
    count(*)                                                                      as total_diagnoses,
    round(100.0 * count(distinct patient_key) / (select count(*) from {{ ref('deid_patients') }}), 1) as pct_of_cohort
from {{ ref('deid_conditions') }}
group by 1
order by distinct_patients desc
