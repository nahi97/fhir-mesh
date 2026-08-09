locals {
  image = "${var.region}-docker.pkg.dev/${var.project_id}/fhir-mesh/fhir-mesh-pipeline:latest"

  # One raw table for every FHIR resource type Synthea produces, discriminated
  # by `feed` -- mirrors the envelope-plus-JSON-payload pattern from
  # urban-mobility-lakehouse's mobility_raw.gbfs_raw table. `payload` is typed
  # JSON explicitly (not left to schema autodetection) so BigQuery keeps it
  # schema-flexible instead of expanding FHIR's heterogeneous nested shape
  # into a brittle STRUCT.
  raw_schema = jsonencode([
    { name = "ingestion_id", type = "STRING", mode = "REQUIRED" },
    { name = "source", type = "STRING", mode = "REQUIRED" },
    { name = "feed", type = "STRING", mode = "REQUIRED" },
    { name = "run_id", type = "STRING", mode = "REQUIRED" },
    { name = "observed_at", type = "TIMESTAMP", mode = "REQUIRED" },
    { name = "source_updated_at", type = "TIMESTAMP", mode = "NULLABLE" },
    { name = "payload", type = "JSON", mode = "REQUIRED" }
  ])
}

resource "google_project_service" "apis" {
  for_each = toset([
    "artifactregistry.googleapis.com",
    "bigquery.googleapis.com",
    "cloudbuild.googleapis.com",
    "cloudscheduler.googleapis.com",
    "iam.googleapis.com",
    "run.googleapis.com",
  ])
  service            = each.value
  disable_on_destroy = false
}

resource "google_artifact_registry_repository" "images" {
  location      = var.region
  repository_id = "fhir-mesh"
  format        = "DOCKER"
  description   = "Container images for the fhir-mesh ingestion pipeline"
  depends_on    = [google_project_service.apis]
}

resource "google_storage_bucket" "raw" {
  name                        = "${var.project_id}-raw"
  location                    = var.data_location
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"
  force_destroy               = false

  soft_delete_policy {
    retention_duration_seconds = 0
  }

  lifecycle_rule {
    condition { age = 30 }
    action { type = "Delete" }
  }

  depends_on = [google_project_service.apis]
}

resource "google_bigquery_dataset" "raw" {
  dataset_id                 = "fhir_mesh_raw"
  location                   = var.data_location
  delete_contents_on_destroy = false
  depends_on                 = [google_project_service.apis]
}

resource "google_bigquery_dataset" "analytics" {
  dataset_id                 = "fhir_mesh_analytics"
  location                   = var.data_location
  delete_contents_on_destroy = false
  depends_on                 = [google_project_service.apis]
}

resource "google_bigquery_table" "raw_synthea" {
  dataset_id          = google_bigquery_dataset.raw.dataset_id
  table_id            = "synthea_raw"
  deletion_protection = false

  external_data_configuration {
    autodetect    = false
    source_format = "NEWLINE_DELIMITED_JSON"
    source_uris   = ["gs://${google_storage_bucket.raw.name}/raw/source=synthea/*.ndjson"]
    schema        = local.raw_schema
  }
}

resource "google_service_account" "pipeline" {
  account_id   = "fhir-mesh-pipeline"
  display_name = "fhir-mesh pipeline runtime"
  depends_on   = [google_project_service.apis]
}

resource "google_service_account" "scheduler" {
  account_id   = "fhir-mesh-scheduler"
  display_name = "fhir-mesh scheduler invoker"
  depends_on   = [google_project_service.apis]
}

resource "google_storage_bucket_iam_member" "pipeline" {
  for_each = toset(["roles/storage.objectCreator", "roles/storage.objectViewer"])
  bucket   = google_storage_bucket.raw.name
  role     = each.value
  member   = "serviceAccount:${google_service_account.pipeline.email}"
}

resource "google_bigquery_dataset_iam_member" "raw_reader" {
  dataset_id = google_bigquery_dataset.raw.dataset_id
  role       = "roles/bigquery.dataViewer"
  member     = "serviceAccount:${google_service_account.pipeline.email}"
}

// Project-level, not dataset-scoped: dbt-bigquery always calls
// datasets.create as part of its connection bootstrap (an idempotent
// "ensure it exists" call, even though Terraform already created
// fhir_mesh_analytics) -- confirmed by a real failed execution.
// bigquery.datasets.create is a project-level permission with no
// dataset-scoped equivalent, so it can't be granted any more narrowly
// than this. dataViewer on the raw dataset stays dataset-scoped below,
// since read access doesn't have the same constraint.
resource "google_project_iam_member" "pipeline_bigquery_data_editor" {
  project = var.project_id
  role    = "roles/bigquery.dataEditor"
  member  = "serviceAccount:${google_service_account.pipeline.email}"
}

resource "google_project_iam_member" "pipeline_job_user" {
  project = var.project_id
  role    = "roles/bigquery.jobUser"
  member  = "serviceAccount:${google_service_account.pipeline.email}"
}

resource "google_cloud_run_v2_job" "pipeline" {
  count               = var.deploy_job ? 1 : 0
  name                = "fhir-mesh-pipeline"
  location            = var.region
  deletion_protection = false

  template {
    task_count  = 1
    parallelism = 1
    template {
      service_account = google_service_account.pipeline.email
      timeout         = "1200s"
      max_retries     = 1
      containers {
        image = local.image
        resources {
          # Synthea OOMs on 1Gi loading its nationwide demographics/geography
          # reference data at startup -- this happens regardless of
          # population size, confirmed by an actual failed execution.
          limits = { cpu = "1", memory = "2Gi" }
        }
        env {
          name  = "GCP_PROJECT"
          value = var.project_id
        }
        env {
          name  = "GCS_BUCKET"
          value = google_storage_bucket.raw.name
        }
        env {
          name  = "BQ_RAW_DATASET"
          value = google_bigquery_dataset.raw.dataset_id
        }
        env {
          name  = "BQ_ANALYTICS_DATASET"
          value = google_bigquery_dataset.analytics.dataset_id
        }
        env {
          name  = "POPULATION_SIZE"
          value = tostring(var.population_size)
        }
      }
    }
  }

  depends_on = [google_project_service.apis]
}

resource "google_cloud_run_v2_job_iam_member" "scheduler" {
  count    = var.deploy_job ? 1 : 0
  project  = var.project_id
  location = var.region
  name     = google_cloud_run_v2_job.pipeline[0].name
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.scheduler.email}"
}

resource "google_cloud_scheduler_job" "pipeline" {
  count            = var.deploy_job ? 1 : 0
  name             = "fhir-mesh-pipeline"
  region           = var.region
  schedule         = var.schedule
  time_zone        = "Etc/UTC"
  attempt_deadline = "1200s"

  http_target {
    http_method = "POST"
    uri         = "https://run.googleapis.com/v2/projects/${var.project_id}/locations/${var.region}/jobs/${google_cloud_run_v2_job.pipeline[0].name}:run"
    oauth_token {
      service_account_email = google_service_account.scheduler.email
    }
  }

  retry_config {
    retry_count = 1
  }
  depends_on = [google_cloud_run_v2_job_iam_member.scheduler]
}

output "raw_bucket" {
  value = google_storage_bucket.raw.name
}

output "container_image" {
  value = local.image
}

output "cloud_run_job" {
  value = var.deploy_job ? google_cloud_run_v2_job.pipeline[0].name : "Build and push the image, then re-apply with -var=deploy_job=true."
}
