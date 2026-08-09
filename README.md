# fhir-mesh

A Digital Health data platform for synthetic patient data: real
Synthea-generated FHIR resources land as raw JSON, get normalized against
clinical vocabularies, pass through a de-identification gate modeled on
HIPAA Safe Harbor + DSGVO-style pseudonymization, and land as cohort marts a
dashboard can query -- domain-oriented data products flowing through a mesh
of staging/silver/deid/gold layers.

Built as a portfolio project targeting entry-level Data Engineering roles in
the Digital Health industry (see the architecture notes below for why each
stage looks the way it does).

```
Synthea (FHIR R4)  ->  Bronze (raw JSON)  ->  Silver (normalized entities)
                                                      |
                                        de-identification gate (Safe Harbor / DSGVO)
                                                      |
                                              Gold (cohort marts)  ->  Dashboard
```

## Why this shape

- **Bronze/Silver/Gold with domain-oriented marts** mirrors the data-mesh
  pattern digital-health platforms like Temedica run in production.
- **The de-identification gate** is what companies like Datavant and Truveta
  sell as their entire product -- here it's a structural boundary: gold
  models are only ever allowed to `ref()` the `deid_*` models, never `raw` or
  `silver` directly (enforced in CI, see `.github/workflows/ci.yml`).
- **FHIR-normalized Silver layer, mapped to SNOMED CT / LOINC / RxNorm** is
  the same shape as Innovaccer's unified patient record.
- **SDOH risk flags and a cardiometabolic cohort mart** are the kind of
  population-health output CGM/Health Catalyst-style customers actually ask
  for.

## Stack, and why

| Layer | Tool | Why |
|---|---|---|
| Data source | [Synthea](https://github.com/synthetichealth/synthea) (via [smart-on-fhir/sample-bulk-fhir-datasets](https://github.com/smart-on-fhir/sample-bulk-fhir-datasets), CC0) | Real Synthea FHIR R4 output, no local Java install needed |
| Warehouse | [DuckDB](https://duckdb.org/) | Zero-setup local warehouse; the dbt profile is a one-line swap to BigQuery/Snowflake for a cloud deployment |
| Transform | [dbt-core](https://github.com/dbt-labs/dbt-core) + dbt-duckdb | Industry-standard ELT; staging/silver/deid/gold as a real medallion layout |
| Orchestration | [Airflow](https://airflow.apache.org/) DAG (`dags/`) + a standalone CLI (`pipeline/`) | The DAG is real, runnable Airflow code; the CLI runs the same functions without needing Docker, for local dev/CI |
| Data quality | dbt schema tests + singular tests | Including a privacy-gate regression test that fails if a direct identifier ever leaks into `deid_patients` |
| Dashboard | [Streamlit](https://streamlit.io/) + Plotly | Reads `gold.*` exclusively |
| CI | GitHub Actions | Runs the full pipeline + tests, and greps `gold/` for a boundary violation on every push |

## Quickstart

```bash
python -m venv .venv && .venv\Scripts\activate   # or: source .venv/bin/activate
pip install -r requirements.txt

python -m pipeline.cli run-all       # load bronze -> raw, then dbt build (all layers + tests)
python -m pipeline.cli dashboard     # http://localhost:8501
```

The 10-patient sample dataset ships with the repo (`data/bronze/`), so
`run-all` works immediately. To pull a larger, more realistic dataset:

```bash
python -m pipeline.cli ingest --branch 100-patients   # or 1000-patients
python -m pipeline.cli run-all
```

### Running the Airflow DAG (optional, requires Docker)

```bash
docker compose up airflow-init   # first run only
docker compose up
# http://localhost:8080  (airflow / airflow)  -> unpause & trigger patient_data_platform
```

## Project layout

```
data/bronze/          raw FHIR NDJSON (bundled sample + anything pipeline ingest fetches)
pipeline/              ingest.py (fetch dataset), load.py (bronze -> DuckDB raw), cli.py
dbt/models/staging/    flattens raw FHIR JSON into typed columns
dbt/models/silver/     normalized clinical entities, vocabulary-mapped
dbt/models/deid/       THE GATE -- Safe Harbor / DSGVO-style de-identification
dbt/models/gold/       cohort marts, built only from deid/
dashboard/app.py       Streamlit app, reads gold/ only
dags/                  Airflow DAG (same logic as pipeline/cli.py, orchestrated)
```

## The de-identification gate, specifically

`dbt/macros/deidentify.sql` implements two operations, applied in
`dbt/models/deid/`:

- **`pseudonymize_id`** -- salted, one-way hash of every record identifier
  (patient, encounter, condition, observation, medication request). The
  salt is a dbt var (`deid_salt`), overridable via `--vars` or `env_var()`;
  never commit a real one.
- **`shift_date`** -- shifts every date for a given patient by the *same*
  pseudo-random offset (deterministic from `hash(patient_id)`), so the
  interval between two of that patient's events is preserved for trend
  analysis, while the absolute calendar date is not.

`deid_patients` additionally drops name, SSN, phone, and exact address
outright, collapses birth date to birth year (except patients 90+, per Safe
Harbor's age rule, who collapse to `"90+"`), and truncates postal code to a
3-digit prefix.

`dbt/tests/assert_deid_patients_excludes_direct_identifiers.sql` checks the
warehouse's actual column catalog (not just the model file) so a future edit
that widens the model can't silently reintroduce an identifier.

## Roadmap / what a longer-running version would add

- **Cloud swap**: point the dbt profile at BigQuery (`gcp` output) and land
  bronze in GCS instead of local disk -- the models don't change.
- **Terraform** for the cloud resources (bucket, warehouse dataset, IAM),
  once there's an actual cloud target to provision against.
- **Great Expectations** alongside dbt tests, for checks that don't fit a
  dbt test (distributional checks, cross-dataset reconciliation).
- **Per-layer Airflow tasks** via [astronomer-cosmos](https://astronomer.github.io/astronomer-cosmos/),
  turning each dbt model into its own task instead of one `dbt build` task.
- **A second synthetic source** (claims or device/wearable time series)
  joined by patient ID, to exercise the data-mesh pattern at full scale.

## Data provenance & license

Sample data in `data/bronze/` comes from
[smart-on-fhir/sample-bulk-fhir-datasets](https://github.com/smart-on-fhir/sample-bulk-fhir-datasets),
generated by [Synthea](https://github.com/synthetichealth/synthea) and
distributed CC0 (public domain). It is entirely synthetic -- no real patient
data is used anywhere in this project.
