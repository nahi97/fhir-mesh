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

## Architecture

```mermaid
flowchart LR
    S[Cloud Scheduler, 6h] --> J[Cloud Run Job]
    J -->|runs real Synthea| R[(GCS, immutable envelope JSON)]
    R --> B[(BigQuery raw external table)]
    B -->|dbt staging + silver, incremental+merged| SI[(BigQuery silver)]
    SI -->|de-identification gate| G[(BigQuery deid)]
    G -->|gold marts| M[(BigQuery gold)]
    M --> D[Streamlit dashboard]
    A[Local Airflow DAG] -. alternative orchestration .-> J
    L[Bundled Synthea sample] -. local dev, no GCP needed .-> DL[(DuckDB, same dbt models)]
    DL -.-> D
    C[GitHub Actions] -. validates dbt, Terraform, privacy gate .-> J
```

The primary deployable path is GCP. Raw JSON is retained for 30 days and immutable
(`if_generation_match=0` on write), BigQuery external tables act as the Bronze boundary, dbt
staging models form Silver, the de-identification gate produces `deid`, and tested marts form
Gold. DuckDB is a second implementation for local development and CI -- the same dbt models,
branched only where DuckDB and BigQuery genuinely have no shared syntax, run against the bundled
sample data with no GCP credentials required.

Every patient in this pipeline is synthetic, generated fresh by Synthea on each scheduled run --
no real patient data is used anywhere. The de-identification gate is real, though: every date is
shifted per-patient by a consistent random offset and every id is replaced with a salted hash, so
the pipeline demonstrates the same Safe Harbor / DSGVO techniques a deployment handling real
patients would need. See [the data contract](docs/data_contract.md).

## Dashboard

![Cohort overview: patient count, cardiometabolic cohort, condition prevalence by category](docs/images/dashboard-overview.png)

![Vitals trend chart, patient-shifted dates, per-patient BMI over time](docs/images/dashboard-vitals-trend.png)

![Social determinants of health risk flags per patient](docs/images/dashboard-sdoh.png)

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
| Warehouse | [DuckDB](https://duckdb.org/) locally, [BigQuery](https://cloud.google.com/bigquery) in the cloud | Same dbt models run on both (`--target gcp` swaps the branch, not the models) -- zero-setup for local dev, real warehouse for the deployed version |
| Transform | [dbt-core](https://github.com/dbt-labs/dbt-core) + dbt-duckdb + dbt-bigquery | Industry-standard ELT; staging/silver/deid/gold as a real medallion layout; silver is incremental+merged for idempotent reprocessing |
| Cloud infra | [Terraform](https://www.terraform.io/) (`infrastructure/`) | GCS + BigQuery + a least-privilege service account + Cloud Run Job + Cloud Scheduler, no long-lived keys |
| Orchestration | [Airflow](https://airflow.apache.org/) DAG (`dags/`) locally; scheduled [Cloud Run Job](https://cloud.google.com/run/docs/create-jobs) in the cloud | The DAG is real, runnable Airflow code for local/interview use; the cloud path runs the same shape (ingest, then transform) as a container on a 6-hour schedule |
| Data quality | dbt schema tests + singular tests + source freshness | Including a privacy-gate regression test that fails if a direct identifier ever leaks into `deid_patients` |
| Dashboard | [Streamlit](https://streamlit.io/) + Plotly | Reads `gold.*` exclusively |
| CI | GitHub Actions | Runs the full local pipeline + tests, greps `gold/` for a boundary violation, parses the `gcp` dbt target, and validates the Terraform, on every push |

## Quickstart

```bash
python -m venv .venv && .venv\Scripts\activate   # or: source .venv/bin/activate
pip install -r requirements.txt

python -m pipeline.cli run-all       # load bronze -> raw, then dbt build (all layers + tests)
python -m pipeline.cli dashboard     # http://localhost:8501
```

No sample data is committed to this repo -- `run-all` fetches the small
10-patient set automatically the first time `data/bronze/` is empty, so a
fresh clone runs end-to-end with that one command. To pull a larger, more
realistic dataset instead:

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

## Cloud deployment

A real GCP deployment lives in `infrastructure/` (Terraform) and `container/`
(the Cloud Run Job image): every 6 hours, a scheduled Cloud Run Job runs real
Synthea (bundled with a JRE -- this repo's local dev environment doesn't
have one) to generate a fresh batch of synthetic patients, lands it in GCS
as immutable, envelope-wrapped NDJSON, and runs `dbt build --target gcp`
against BigQuery -- see the diagram at the top of this README for the full flow.

**Deployed and verified end-to-end** (2026-08-09): a real scheduled run generated 85 synthetic
patients, passed all 89 dbt tests against live BigQuery, and populated the gold marts --
not just "should work," actually run.

- **Dataset topology mirrors local dev exactly**: `fhir_mesh_raw` (Terraform-managed
  external table, Bronze) and `fhir_mesh_analytics` (Terraform-managed, holds seeds) are
  provisioned up front; `staging`/`silver`/`deid`/`gold` are separate BigQuery datasets that
  dbt creates itself at runtime, one per medallion layer -- the same `generate_schema_name`
  macro that gives DuckDB its per-layer schemas locally does this on BigQuery too, no
  branching needed. This is a cleaner result than the single-dataset-with-prefixes plan
  this repo originally documented; the emergent version is what shipped.
- **Least privilege, no long-lived keys**: the job's service account can write only to the
  raw bucket, read the raw BigQuery dataset (dataset-scoped), and read/write BigQuery data
  project-wide (`roles/bigquery.dataEditor` at the project level -- dbt-bigquery's connection
  bootstrap always calls `datasets.create` as an idempotent "ensure it exists" check, even
  against an already-created dataset, and that permission has no dataset-scoped equivalent;
  it's also what lets dbt create the four layer datasets above). Cloud Scheduler's identity
  can only invoke this one job. Both authenticate via attached identity (Workload
  Identity / OIDC), never a downloaded key file.
- **Idempotent by construction**: raw objects are write-once
  (`if_generation_match=0`); Silver models are `materialized='incremental'`
  with a merge key on each resource's own id, so a retried run never
  double-counts a batch.
- **Same dbt models, two backends**: the handful of staging models that
  touch raw JSON branch on `target.type` (BigQuery's `JSON_VALUE`/`SAFE_CAST`
  vs DuckDB's `->>`/`TRY_CAST`); everything from Silver onward is identical
  SQL on both targets.

This mirrors the architecture of [urban-mobility-lakehouse](https://github.com/nahi97/urban-mobility-lakehouse),
a sibling portfolio project -- same Terraform shape, same envelope-JSON
BigQuery Bronze pattern, same idempotency approach, applied here to a
different domain (synthetic FHIR patients instead of live bike-share/weather
data, which don't have a patient-data equivalent for good reason -- see
`docs/data_contract.md`).

**Deploying it**: see `docs/runbook.md` for operations, and the repo owner's
own notes for the exact `terraform apply` sequence (not run automatically --
it provisions real, billed GCP resources).

## Project layout

```
data/bronze/            raw FHIR NDJSON, gitignored -- fetched by pipeline ingest / auto-fetched by load
pipeline/               ingest.py (fetch dataset), load.py (bronze -> DuckDB raw), cli.py
dbt/models/staging/     flattens raw FHIR JSON into typed columns (branches on target.type)
dbt/models/silver/      normalized clinical entities, vocabulary-mapped, incremental+merged
dbt/models/deid/        THE GATE -- Safe Harbor / DSGVO-style de-identification
dbt/models/gold/        cohort marts, built only from deid/
dashboard/app.py        Streamlit app, reads gold/ only
dags/                   Airflow DAG (same logic as pipeline/cli.py, orchestrated)
infrastructure/         Terraform: GCS, BigQuery, service accounts, Cloud Run Job, Scheduler
container/               Cloud Run Job entrypoint: real Synthea + GCS upload + dbt build
docs/                    data contract and operations runbook
Dockerfile               builds the Cloud Run Job image (root-level, matches container/'s COPY paths)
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
outright, collapses age to a band (`0-17` through `80-89`) and birth date to
birth year, and truncates postal code to a 3-digit prefix. Patients 90+
collapse to `"90+"` with their birth year suppressed too -- per Safe Harbor's
age rule, the year alone would reveal the age
(`dbt/tests/assert_deid_patients_suppresses_birth_year_90_plus.sql`).

`dbt/tests/assert_deid_patients_excludes_direct_identifiers.sql` checks the
warehouse's actual column catalog (not just the model file) so a future edit
that widens the model can't silently reintroduce an identifier.

## Roadmap / what a longer-running version would add

- **Great Expectations** alongside dbt tests, for checks that don't fit a
  dbt test (distributional checks, cross-dataset reconciliation).
- **Per-layer Airflow tasks** via [astronomer-cosmos](https://astronomer.github.io/astronomer-cosmos/),
  turning each dbt model into its own task instead of one `dbt build` task.
- **A second synthetic source** (claims or device/wearable time series)
  joined by patient ID, to exercise the data-mesh pattern at full scale.
- **CI-driven deploys**: build/push the container and run `terraform plan`
  in GitHub Actions on merge, once GCP credentials are wired into repo
  secrets -- deliberately not done yet, since that's a trust decision, not
  a code change.

## Data provenance & license

Sample data in `data/bronze/` comes from
[smart-on-fhir/sample-bulk-fhir-datasets](https://github.com/smart-on-fhir/sample-bulk-fhir-datasets),
generated by [Synthea](https://github.com/synthetichealth/synthea) and
distributed CC0 (public domain). It is entirely synthetic -- no real patient
data is used anywhere in this project.
