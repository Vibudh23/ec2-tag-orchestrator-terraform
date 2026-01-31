region      = "eu-central-1"
name_prefix = "poc-euc1"

sns_topic_arn = "arn:aws:sns:eu-central-1:626717216171:POC_Topic_02-01-2026"

tag_key      = "RunSchedule"
tag_value    = "OfficeHours-IST-8to5-MonFri"
wait_seconds = 30

schedule_timezone = "Europe/Berlin"
start_cron = "cron(0 8 ? * MON-FRI *)"
stop_cron  = "cron(0 17 ? * MON-FRI *)"

enable_start_schedule = true
enable_stop_schedule  = true
