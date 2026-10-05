# Operations runbook

## Source failure

1. Inspect the failed Cloud Run execution's logs -- the entrypoint prints `run_id=...` first,
   so a failure before that line means the container itself failed to start (image/IAM
   problem); after it, the failure is in Synthea generation, the GCS upload, or dbt.
2. A Synthea failure is almost always a bad `--exporter.*` flag or an out-of-memory container
   (raise the Cloud Run job's memory limit in `infrastructure/main.tf` before raising
   `population_size`).
3. Do not manufacture a batch by hand to "fill the gap" -- rerun the job once the underlying
   cause is fixed. Immutable object names and the Silver merge keys make reruns safe.

## Quality failure

1. Run `dbt build --target gcp` (or the local default target) and inspect the failing model
   or test.
2. If a `deid_*` test fails -- especially `assert_deid_patients_excludes_direct_identifiers`
   -- treat it as a stop-ship issue, not a normal data bug. That test exists specifically to
   catch a direct identifier leaking past the gate.
3. Update `dbt/models/staging/` parsing only when Synthea's output shape has genuinely
   changed (check the Synthea changelog before assuming a bug here).

## Backfill

Raw objects are immutable and retained for 30 days. To rebuild Gold after a logic change,
restore the required `run_id` objects if they've expired past the retention window, then
run `dbt build --full-refresh --target gcp` -- the incremental Silver models will fully
reprocess instead of merging.

## Schema changes

- A column added to an incremental Silver model reaches the existing table on the next run
  (`on_schema_change='append_new_columns'` on `silver_conditions`); other Silver models need
  `dbt build --full-refresh --target gcp --select <model>+`.
- A seed that gains or loses columns (e.g. `condition_category_map`) needs
  `dbt seed --full-refresh --target gcp --select <seed>` once -- dbt truncates and reloads an
  existing seed table rather than recreating it, so the load fails on the old schema.

## Cost control

The cloud schedule defaults to every six hours (`infrastructure/main.tf`'s `schedule`
variable) generating `population_size` (default 10) synthetic patients per run -- deliberately
small to keep BigQuery and Cloud Run costs near the free tier. Raw objects expire after 30
days and soft delete is disabled, so deleted objects don't keep billing. Pause Cloud Scheduler
(`gcloud scheduler jobs pause fhir-mesh-pipeline`) when not actively demonstrating the
pipeline; it does not run itself down to zero automatically.
