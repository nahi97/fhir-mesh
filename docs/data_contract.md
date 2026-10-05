# Data contract

The pipeline accepts FHIR R4 resources from Synthea's bulk export mode: `Patient`,
`Encounter`, `Condition`, `Observation`, and `MedicationRequest`. Other resource types
Synthea produces (`Device`, `Location`, `Organization`, ...) are landed in Bronze but not
modeled downstream -- see `pipeline/load.py`'s `RESOURCE_TYPES` list.

## Patient grain

One Silver record represents one FHIR resource by its own `id`: one `silver_patients` row
per `Patient.id`, one `silver_encounters` row per `Encounter.id`, and so on. Silver models
are incremental, merged on that id, so a retried ingestion run (Cloud Run job retry, or a
local rerun) never duplicates a resource already loaded.

Required quality rules (enforced as dbt tests, not just documented):

- Every resource id is present and unique within its table.
- Every `patient_id` foreign key resolves to a `silver_patients` row.
- `gender` is one of the FHIR-defined values this dataset actually uses.
- `condition_category` (the SNOMED vocabulary mapping) is one of the known categories;
  unmapped codes fall back to `uncategorized` rather than being silently dropped.
- Every code in the vocabulary seed is unique, and `sdoh_risk_domain` is one of the known
  social-need domains -- set only on findings that indicate a need, never on protective
  ones like employment or education.
- Computed `age_years` falls within a plausible human range (0-120), and `age_band` is one
  of the defined bands.

## The de-identification gate

`deid_patients` and everything under `dbt/models/deid/` never carry a direct identifier --
name, SSN, phone, exact address, and exact birth date are not selected, not masked. Age
collapses to a band (`0-17` through `80-89`, or `90+` per HIPAA Safe Harbor's age-90 rule),
and birth date to a year -- suppressed entirely for anyone born 90+ years ago, since the
year alone would reveal an age over 89 (`assert_deid_patients_suppresses_birth_year_90_plus`).
Postal code collapses to a 3-digit prefix. Every other `deid_*` id is a salted one-way hash of the source id, and
every date is shifted by a per-patient, deterministic-but-unpredictable offset (`deidentify.sql`),
preserving the interval between a patient's own events without preserving the real calendar
date. `assert_deid_patients_excludes_direct_identifiers` checks this against the warehouse's
actual column catalog on every run, not just by reading the model file.

Gold models and the dashboard read `deid_*` exclusively -- this is checked in CI by grepping
`dbt/models/gold/` for a `ref()` or `source()` that isn't `deid_*`.

## Ownership and freshness

- Owner: repository maintainer.
- Expected cloud cadence: every six hours (`infrastructure/main.tf`'s `schedule` variable);
  local demonstrations run on demand.
- Warning: no new raw batch in 8 hours (BigQuery `gcp` target only).
- Error: no new raw batch in 24 hours.
- Raw objects in GCS are immutable (`if_generation_match=0` on upload) and expire after 30
  days.
