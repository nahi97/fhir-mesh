# Cloud Run Job image: generates a fresh synthetic-patient batch with real
# Synthea (bundled here since this repo's local dev environment has no JVM),
# lands it in GCS, then runs dbt build against BigQuery.
FROM python:3.12-slim

ARG SYNTHEA_VERSION=v4.0.0
# openjdk-17-jre-headless isn't available on python:3.12-slim's current
# Debian base (trixie dropped it for openjdk-21) -- found by an actual
# Cloud Build run, not assumed. Synthea only requires Java 11+, so 21 is fine.
RUN apt-get update && apt-get install -y --no-install-recommends \
        openjdk-21-jre-headless \
        curl \
    && rm -rf /var/lib/apt/lists/* \
    && curl -fsSL -o /opt/synthea.jar \
        "https://github.com/synthetichealth/synthea/releases/download/${SYNTHEA_VERSION}/synthea-with-dependencies.jar"

WORKDIR /app
COPY container/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY dbt ./dbt
COPY container/entrypoint.py .

CMD ["python", "entrypoint.py"]
