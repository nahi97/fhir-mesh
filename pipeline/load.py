"""Load bronze FHIR NDJSON files into DuckDB as raw, unopinionated JSON rows.

Each bronze file is landed as a single `json` column (one row per FHIR
resource) rather than eagerly flattened -- flattening happens in the dbt
staging layer, in SQL, against a stable `raw` schema. This mirrors how the
same load step would work against a real object-store + warehouse (e.g. GCS
+ BigQuery `JSON` columns, or S3 + Snowflake `VARIANT`): the loader's only
job is "land it faithfully", not "understand the schema".
"""

from pathlib import Path

import duckdb

BRONZE_DIR = Path(__file__).resolve().parent.parent / "data" / "bronze"
WAREHOUSE_PATH = Path(__file__).resolve().parent.parent / "data" / "warehouse.duckdb"

# FHIR resource types this platform models downstream (see dbt/models/staging).
# The bronze directory has more resource types than this (Device, Location,
# Organization, ...) -- only these are loaded because only these feed a
# staging model today. Add a resource here first if you extend the models.
RESOURCE_TYPES = [
    "Patient",
    "Encounter",
    "Condition",
    "Observation",
    "MedicationRequest",
]


def load_bronze_to_raw(
    bronze_dir: Path = BRONZE_DIR,
    warehouse_path: Path = WAREHOUSE_PATH,
) -> None:
    """Land each bronze NDJSON resource type as a raw.<resource> table of JSON rows."""
    warehouse_path.parent.mkdir(parents=True, exist_ok=True)
    con = duckdb.connect(str(warehouse_path))
    con.execute("CREATE SCHEMA IF NOT EXISTS raw")

    for resource in RESOURCE_TYPES:
        files = sorted(bronze_dir.glob(f"{resource}.*.ndjson"))
        if not files:
            print(
                f"  skip {resource}: no bronze files matching {resource}.*.ndjson in {bronze_dir}",
                flush=True,
            )
            continue

        file_list_sql = ", ".join(f"'{f.as_posix()}'" for f in files)
        table = f"raw.{resource.lower()}"
        con.execute(f"DROP TABLE IF EXISTS {table}")
        con.execute(f"CREATE TABLE {table} AS SELECT * FROM read_ndjson_objects([{file_list_sql}])")
        count = con.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
        print(f"  loaded {table}: {count} rows from {len(files)} file(s)", flush=True)

    con.close()


if __name__ == "__main__":
    load_bronze_to_raw()
