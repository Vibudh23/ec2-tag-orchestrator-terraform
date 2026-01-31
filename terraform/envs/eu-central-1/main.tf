terraform {
  required_version = ">= 1.4"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = ">= 2.4"
    }
  }
}

provider "aws" {
  region = var.region
}

variable "region" {
  type = string
}

variable "name_prefix" {
  type = string
}

variable "sns_topic_arn" {
  type = string
}

variable "tag_key" {
  type = string
}

variable "tag_value" {
  type = string
}

variable "wait_seconds" {
  type = number
}

variable "schedule_timezone" {
  type = string
}

variable "start_cron" {
  type = string
}

variable "stop_cron" {
  type = string
}

variable "enable_start_schedule" {
  type    = bool
  default = true
}

variable "enable_stop_schedule" {
  type    = bool
  default = true
}

module "ec2_tag_orchestrator" {
  source = "../../modules/ec2_tag_orchestrator"

  name_prefix  = var.name_prefix
  sns_topic_arn = var.sns_topic_arn

  tag_key      = var.tag_key
  tag_value    = var.tag_value
  wait_seconds = var.wait_seconds

  schedule_timezone = var.schedule_timezone
  start_cron        = var.start_cron
  stop_cron         = var.stop_cron

  enable_start_schedule = var.enable_start_schedule
  enable_stop_schedule  = var.enable_stop_schedule

  # IMPORTANT: this points to your /lambda folder
  lambda_source_dir = "${path.module}/../../../lambda"
}
