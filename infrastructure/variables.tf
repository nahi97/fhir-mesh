variable "project_id" {
  description = "Google Cloud project that owns the portfolio resources."
  type        = string
}

variable "region" {
  description = "Region for Cloud Run, Cloud Scheduler, and Artifact Registry. Frankfurt, matching the DSGVO/EU-residency framing of the de-identification gate."
  type        = string
  default     = "europe-west3"
}

variable "data_location" {
  description = "Co-located BigQuery and Cloud Storage location."
  type        = string
  default     = "EU"
}

variable "deploy_job" {
  description = "Create the Cloud Run job and scheduler. Leave false for the first apply -- the job needs an image in Artifact Registry to reference, which doesn't exist until after that first apply builds the repo."
  type        = bool
  default     = false
}

variable "schedule" {
  description = "UTC cron schedule for the ingestion job; six-hourly keeps the portfolio inexpensive."
  type        = string
  default     = "0 */6 * * *"
}

variable "population_size" {
  description = "Number of synthetic patients Synthea generates per scheduled run."
  type        = number
  default     = 10
}
