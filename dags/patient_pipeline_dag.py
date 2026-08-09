"""Airflow DAG for the Digital Health data platform.

Not executed by this repo's own CI or dev workflow (see docker-compose.yml /
README for why -- this project targets a Docker/WSL environment for Airflow)
-- but it's real, runnable Airflow code, wired to the exact same functions
`pipeline/cli.py` calls, so `python -m pipeline.cli run-all` and this DAG
never drift apart into two different pipelines.
"""

from __future__ import annotations

import sys

# airflow/pendulum are only installed inside the Airflow container (see
# docker-compose.yml's _PIP_ADDITIONAL_REQUIREMENTS), not in this repo's
# local/CI environment -- Airflow doesn't run natively on this project's
# dev machine (Windows without WSL), so this file is validated by review
# and by running it inside docker-compose, not by local pylint/pytest.
import pendulum  # pylint: disable=import-error
from airflow.decorators import dag, task  # pylint: disable=import-error
from airflow.operators.bash import BashOperator  # pylint: disable=import-error

# Repo root as mounted into the Airflow containers -- see docker-compose.yml.
REPO_ROOT = "/opt/airflow/dh-port"


@dag(
    dag_id="patient_data_platform",
    description="Synthetic-patient FHIR pipeline: bronze -> raw -> staging -> silver -> deid -> gold",
    schedule="@daily",
    start_date=pendulum.datetime(2026, 1, 1, tz="UTC"),
    catchup=False,
    default_args={"retries": 1, "retry_delay": pendulum.duration(minutes=5)},
    tags=["digital-health", "dbt", "fhir"],
)
def patient_data_platform():
    @task
    def load_bronze_to_raw() -> None:
        """Land bronze NDJSON into DuckDB raw tables (pipeline/load.py)."""
        sys.path.insert(0, REPO_ROOT)
        # Deliberately deferred: pipeline/ only becomes importable once the
        # sys.path insert above runs, so this can't be a top-level import.
        from pipeline.load import load_bronze_to_raw as _load  # pylint: disable=import-outside-toplevel

        _load()

    # A single dbt build task keeps this DAG simple; a production setup
    # would use astronomer-cosmos (or dbt's own --select per layer) to turn
    # staging/silver/deid/gold into separate Airflow tasks with independent
    # retries and per-layer observability.
    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command=(
            f"cd {REPO_ROOT} && "
            "python -m dbt.cli.main build --project-dir dbt --profiles-dir dbt"
        ),
    )

    # Airflow's task-dependency operator, not a discarded expression.
    load_bronze_to_raw() >> dbt_build  # pylint: disable=expression-not-assigned


patient_data_platform()
