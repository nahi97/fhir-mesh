"""Command-line entry point for the Digital Health data platform.

    python -m pipeline.cli ingest       # fetch bronze data (auto-run by load/run-all if missing)
    python -m pipeline.cli load         # bronze NDJSON -> DuckDB raw tables
    python -m pipeline.cli transform    # dbt build: staging -> silver -> deid -> gold (+ tests)
    python -m pipeline.cli run-all      # load + transform
    python -m pipeline.cli dashboard    # launch the Streamlit app

This is the same logic the Airflow DAG in dags/patient_pipeline_dag.py calls
from its task functions -- the CLI is what lets the pipeline be run and
demoed without standing up Airflow.

No sample data is committed to this repo (data/bronze/ is gitignored) --
`load` fetches the small 10-patient set automatically the first time
data/bronze/ is empty, so a fresh clone still runs end-to-end with one
command.
"""

import argparse
import subprocess
import sys
from pathlib import Path

from pipeline.ingest import fetch_dataset
from pipeline.load import BRONZE_DIR, load_bronze_to_raw

ROOT = Path(__file__).resolve().parent.parent
DBT_DIR = ROOT / "dbt"


def cmd_ingest(args: argparse.Namespace) -> None:
    fetch_dataset(args.branch)


def cmd_load(_args: argparse.Namespace) -> None:
    if not any(BRONZE_DIR.glob("Patient.*.ndjson")):
        print("data/bronze/ is empty -- fetching the 10-patient sample dataset first", flush=True)
        fetch_dataset("10-patients")
    load_bronze_to_raw()


def cmd_transform(args: argparse.Namespace) -> None:
    cmd = [
        sys.executable, "-m", "dbt.cli.main", "build",
        "--project-dir", str(DBT_DIR),
        "--profiles-dir", str(DBT_DIR),
    ]
    if args.select:
        cmd += ["--select", args.select]
    subprocess.run(cmd, cwd=ROOT, check=True)


def cmd_dashboard(_args: argparse.Namespace) -> None:
    cmd = [sys.executable, "-m", "streamlit", "run", str(ROOT / "dashboard" / "app.py")]
    subprocess.run(cmd, cwd=ROOT, check=True)


def cmd_run_all(args: argparse.Namespace) -> None:
    print("== load: bronze -> raw ==", flush=True)
    cmd_load(args)
    print("\n== transform: staging -> silver -> deid -> gold (+ tests) ==", flush=True)
    cmd_transform(argparse.Namespace(select=None))
    print(
        "\nPipeline complete. Run `python -m pipeline.cli dashboard` to explore the results.",
        flush=True,
    )


def main() -> None:
    parser = argparse.ArgumentParser(
        prog="pipeline",
        description="Digital Health synthetic-patient data platform",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_ingest = sub.add_parser("ingest", help="fetch a Synthea sample dataset into data/bronze")
    p_ingest.add_argument(
        "--branch",
        default="10-patients",
        choices=["10-patients", "100-patients", "1000-patients"],
    )
    p_ingest.set_defaults(func=cmd_ingest)

    p_load = sub.add_parser("load", help="load bronze NDJSON into DuckDB raw tables")
    p_load.set_defaults(func=cmd_load)

    p_transform = sub.add_parser(
        "transform",
        help="run dbt build (staging -> silver -> deid -> gold + tests)",
    )
    p_transform.add_argument("--select", default=None, help="dbt --select expression, e.g. 'gold'")
    p_transform.set_defaults(func=cmd_transform)

    p_dash = sub.add_parser("dashboard", help="launch the Streamlit dashboard")
    p_dash.set_defaults(func=cmd_dashboard)

    p_all = sub.add_parser("run-all", help="load + transform end-to-end")
    p_all.set_defaults(func=cmd_run_all)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
