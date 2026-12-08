variable "project_id" {
  description = "Google Cloud project that hosts the whole stack."
  type        = string
}

variable "region" {
  description = "Region for every regional resource. asia-southeast1 (Singapore) is the closest to Vietnam."
  type        = string
  default     = "asia-southeast1"
}

variable "zones" {
  description = "The two zones the application tier is spread across (the slide's two Availability Zones)."
  type        = list(string)
  default     = ["asia-southeast1-a", "asia-southeast1-b"]

  validation {
    condition     = length(var.zones) >= 2
    error_message = "Use at least two zones so the application survives the loss of one."
  }
}

variable "name" {
  description = "Prefix for resource names."
  type        = string
  default     = "diyshop"
}

# ---------- Application tier ----------

variable "machine_type" {
  description = "VM size for application instances."
  type        = string
  default     = "e2-small"
}

variable "min_replicas" {
  description = "Instances the autoscaler always keeps (one per zone)."
  type        = number
  default     = 2
}

variable "max_replicas" {
  description = "Upper bound for the autoscaler."
  type        = number
  default     = 4
}

variable "cpu_target" {
  description = "Average CPU utilisation the autoscaler aims for (0-1)."
  type        = number
  default     = 0.6
}

variable "artifact_path" {
  description = "Local path of the jar built by scripts/build-artifact.sh."
  type        = string
  default     = "../../dist/diy-shop.jar"
}

variable "use_baked_image" {
  description = "Boot VMs from the <name>-base image family built by scripts/gcp/build-image.sh. deploy.sh sets this when the image exists."
  type        = bool
  default     = false
}

# ---------- Database ----------

variable "db_tier" {
  description = "Cloud SQL machine tier."
  type        = string
  default     = "db-g1-small"
}

# ---------- Application configuration ----------

variable "seller_username" {
  description = "Seller dashboard login name."
  type        = string
  default     = "seller"
}

variable "seller_password_hash" {
  description = "BCrypt hash of the seller password (scripts/gcp/deploy.sh generates it). Stored in Secret Manager."
  type        = string
  sensitive   = true
}

variable "bank_transfer" {
  description = "Receiving bank account shown on bank-transfer orders. Demo values by default."
  type = object({
    bank_name      = string
    bank_code      = string
    bank_bin       = string
    account_number = string
    account_name   = string
  })
  default = {
    bank_name      = "Vietcombank"
    bank_code      = "vietcombank"
    bank_bin       = "970436"
    account_number = "0000000000"
    account_name   = "DIY SHOP DEMO"
  }
}

# ---------- Monitoring ----------

variable "alert_email" {
  description = "Email that receives alert notifications. Leave empty to create alerts without notifications."
  type        = string
  default     = ""
}

variable "enable_https" {
  description = "Serve HTTPS with a Google-managed certificate for <ip>.nip.io (no domain purchase needed). HTTP keeps working meanwhile; the certificate takes 15-60 min to become active."
  type        = bool
  default     = true
}
