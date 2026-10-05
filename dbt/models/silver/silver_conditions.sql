-- Adds a coarse condition_category, and an sdoh_risk_domain for social-need
-- findings, via the vocabulary seed (dbt/seeds/condition_category_map.csv),
-- covering the codes Synthea emits for the categories the gold marts depend
-- on. Unmapped codes fall back to 'uncategorized' rather than being dropped
-- -- a real terminology service (e.g. an OMOP concept mapping or a SNOMED
-- hierarchy lookup) would replace this seed at scale.
--
-- append_new_columns: a column added here reaches an already-built table on
-- the next run instead of being silently ignored, and every run re-merges
-- all of staging, so existing rows pick up the new column's values too.
{{ config(materialized='incremental', unique_key='condition_id', on_schema_change='append_new_columns') }}

select
    c.condition_id,
    c.patient_id,
    c.encounter_id,
    c.clinical_status,
    c.snomed_code,
    c.condition_display,
    coalesce(m.condition_category, 'uncategorized') as condition_category,
    m.sdoh_risk_domain,
    c.onset_at,
    c.abatement_at,
    c.recorded_at,
    c.clinical_status = 'active' and c.abatement_at is null as is_active
from {{ ref('stg_conditions') }} c
left join {{ ref('condition_category_map') }} m
    on c.snomed_code = m.snomed_code
where c.patient_id is not null
