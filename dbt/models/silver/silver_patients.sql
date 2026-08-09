-- Normalized patient dimension. Still carries direct identifiers (name, SSN,
-- phone, full address) -- this is the last stop before the de-id gate, and
-- deliberately not exposed to gold/ dashboard consumers.
--
-- Idempotent on both targets: PATIENT_ID is a stable key across reprocessing
-- (a retried Cloud Run execution re-reads the same GCS objects), so this is
-- safe to build incrementally with a merge on that key.
{{ config(materialized='incremental', unique_key='patient_id') }}

select
    patient_id,
    gender,
    birth_date,
    {% if target.type == 'bigquery' %}
    -- DATE_DIFF's argument order is (later, earlier, part), and it only
    -- takes DATE, not TIMESTAMP -- unlike DuckDB's date_diff(part, a, b).
    date_diff(coalesce(cast(deceased_at as date), current_date), birth_date, year) as age_years,
    {% else %}
    date_diff('year', birth_date, coalesce(deceased_at::date, current_date)) as age_years,
    {% endif %}
    deceased_at is not null                as is_deceased,
    family_name,
    given_name,
    ssn,
    phone,
    city,
    state,
    postal_code,
    country
from {{ ref('stg_patients') }}
where patient_id is not null
