variable "name_prefix" {
  type        = string
  description = "Prefix for resource naming (recommend include env/region)."
}

variable "sns_topic_arn" {
  type        = string
  description = "Existing SNS Topic ARN for notifications and alarms."
}

variable "tag_key" {
  type        = string
  description = "EC2 tag key used by Lambdas via env var TAG_KEY."
  default     = "RunSchedule"
}

variable "tag_value" {
  type        = string
  description = "EC2 tag value used by Lambdas via env var TAG_VALUE."
  default     = "OfficeHours-IST-8to5-MonFri"
}

variable "wait_seconds" {
  type        = number
  description = "Polling waitSeconds used by Step Function between state checks."
  default     = 30
}

variable "schedule_timezone" {
  type        = string
  description = "Timezone for EventBridge Scheduler (e.g. Europe/Berlin)."
  default     = "Europe/Berlin"
}

variable "start_cron" {
  type        = string
  description = "EventBridge Scheduler cron expression for start schedule."
  default     = "cron(0 8 ? * MON-FRI *)"
}

variable "stop_cron" {
  type        = string
  description = "EventBridge Scheduler cron expression for stop schedule."
  default     = "cron(0 17 ? * MON-FRI *)"
}

variable "enable_start_schedule" {
  type        = bool
  description = "Whether to deploy the start schedule."
  default     = true
}

variable "enable_stop_schedule" {
  type        = bool
  description = "Whether to deploy the stop schedule."
  default     = true
}

variable "lambda_runtime" {
  type        = string
  description = "Lambda runtime."
  default     = "python3.11"
}

variable "lambda_timeout" {
  type        = number
  description = "Lambda timeout in seconds."
  default     = 60
}

variable "lambda_source_dir" {
  type        = string
  description = "Path to directory containing EC2_TagScheduler.py and EC2_StateChecker.py."
}

variable "tag_scheduler_filename" {
  type        = string
  description = "Filename for TagScheduler Lambda source."
  default     = "EC2_TagScheduler.py"
}

variable "state_checker_filename" {
  type        = string
  description = "Filename for StateChecker Lambda source."
  default     = "EC2_StateChecker.py"
}
