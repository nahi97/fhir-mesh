"""Cloud Run Job entrypoint: generate a fresh synthetic-patient batch with
real Synthea, land it in GCS as immutable envelope-wrapped NDJSON, then run
dbt build against BigQuery.

Mirrors pipeline/cli.py's `run-all` locally (ingest+load, then transform) --
same two-stage shape, but pulls a genuinely new batch from Synthea each run
instead of the bundled sample, since this container can carry a JRE that
this repo's local dev environment doesn't have.

NOT independently tested end-to-end -- there is no Java or GCP access in the
environment this was written in. Verify against a real Cloud Run execution
before trusting it; see docs/runbook.md for what to check if it fails.
"""

from __future__ import annotations

import datetime
import json
import os
import subprocess
import uuid
from pathlib import Path

from google.api_core.exceptions import PreconditionFailed
from google.cloud import storage

SYNTHEA_JAR = "/opt/synthea.jar"
OUTPUT_DIR = Path("/tmp/synthea-output")

# Synthea's bulk FHIR exporter writes one NDJSON file per resource type under
# <baseDirectory>/fhir/ -- these are the ones this project's dbt models read.
RESOURCE_TYPES = ["Patient", "Encounter", "Condition", "Observation", "MedicationRequest"]


def required_env(name: str) -> str:
    value = os.getenv(name)
    if not value:
        raise SystemExit(f"{name} is required")
    return value


def run_synthea(population_size: int) -> Path:
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            # -Xmx explicit rather than relying on the JVM's container-aware
            # auto-sizing -- that defaulted too low and OOM'd loading
            # Synthea's nationwide demographics/geography data on a real run.
            "java", "-Xmx1536m", "-jar", SYNTHEA_JAR,
            "-p", str(population_size),
            f"--exporter.baseDirectory={OUTPUT_DIR}",
            "--exporter.fhir.export=true",
            "--exporter.fhir.bulk_data=true",
            "--exporter.hospital.fhir.export=false",
            "--exporter.practitioner.fhir.export=false",
        ],
        check=True,
    )
    return OUTPUT_DIR / "fhir"


def wrap_and_upload(fhir_dir: Path, bucket: storage.Bucket, run_id: str) -> int:
    """Wrap each raw FHIR resource in the ingestion envelope the BigQuery
    external table expects (see infrastructure/main.tf `local.raw_schema`),
    one NDJSON file per resource type, uploaded immutably: if_generation_match=0
    refuses to overwrite an existing object rather than silently clobbering it.
    """
    observed_at = datetime.datetime.now(datetime.timezone.utc).isoformat()
    uploaded = 0

    for resource in RESOURCE_TYPES:
        matches = sorted(fhir_dir.glob(f"{resource}*.ndjson"))
        if not matches:
            continue

        lines = []
        for src in matches:
            with src.open(encoding="utf-8") as f:
                for raw_line in f:
                    raw_line = raw_line.strip()
                    if not raw_line:
                        continue
                    resource_json = json.loads(raw_line)
                    envelope = {
                        "ingestion_id": str(uuid.uuid4()),
                        "source": "synthea",
                        "feed": resource,
                        "run_id": run_id,
                        "observed_at": observed_at,
                        "source_updated_at": resource_json.get("meta", {}).get("lastUpdated"),
                        "payload": resource_json,
                    }
                    lines.append(json.dumps(envelope))

        if not lines:
            continue

        blob_name = f"raw/source=synthea/{run_id}-{resource}.ndjson"
        blob = bucket.blob(blob_name)
        try:
            blob.upload_from_string("\n".join(lines) + "\n", if_generation_match=0)
            uploaded += 1
            print(f"uploaded gs://{bucket.name}/{blob_name} ({len(lines)} resources)")
        except PreconditionFailed:
            # run_id is a fresh uuid4 per execution, so this should never
            # trigger in practice -- it guards against a retry that somehow
            # reused a run_id from clobbering an already-uploaded object.
            print(f"skipped {blob_name}: already exists")

    return uploaded


def run_dbt(command: list[str]) -> None:
    subprocess.run(
        ["dbt", *command, "--project-dir", "dbt", "--profiles-dir", "dbt", "--target", "gcp"],
        check=True,
    )


def main() -> None:
    required_env("GCP_PROJECT")
    bucket_name = required_env("GCS_BUCKET")
    required_env("BQ_RAW_DATASET")
    required_env("BQ_ANALYTICS_DATASET")
    population_size = int(os.getenv("POPULATION_SIZE", "10"))

    run_id = str(uuid.uuid4())
    print(f"run_id={run_id} population_size={population_size}")

    fhir_dir = run_synthea(population_size)
    bucket = storage.Client().bucket(bucket_name)
    uploaded = wrap_and_upload(fhir_dir, bucket, run_id)
    print(f"uploaded {uploaded} raw file(s)")

    run_dbt(["source", "freshness", "--select", "source:fhir_mesh_raw.synthea_raw"])
    run_dbt(["build"])


if __name__ == "__main__":
    main()
