-- Adds a coarse condition_category via the SNOMED -> category vocabulary
-- seed (dbt/seeds/condition_category_map.csv), covering the codes actually
-- present in the bundled Synthea sample. Unmapped codes fall back to
-- 'uncategorized' rather than being dropped -- a real terminology service
-- (e.g. an OMOP concept mapping or a SNOMED hierarchy lookup) would replace
-- this seed at scale.
{{ config(materialized='incremental', unique_key='condition_id') }}

select
    c.condition_id,
    c.patient_id,
    c.encounter_id,
    c.clinical_status,
    c.snomed_code,
    c.condition_display,
    coalesce(m.condition_category, 'uncategorized') as condition_category,
    c.onset_at,
    c.abatement_at,
    c.recorded_at,
    c.clinical_status = 'active' and c.abatement_at is null as is_active
from {{ ref('stg_conditions') }} c
left join {{ ref('condition_category_map') }} m
    on c.snomed_code = m.snomed_code
where c.patient_id is not null
