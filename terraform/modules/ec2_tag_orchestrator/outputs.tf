output "tag_scheduler_lambda_arn" {
  value = aws_lambda_function.tag_scheduler.arn
}

output "state_checker_lambda_arn" {
  value = aws_lambda_function.state_checker.arn
}

output "state_machine_arn" {
  value = aws_sfn_state_machine.orchestrator.arn
}

output "start_schedule_name" {
  value       = try(aws_scheduler_schedule.start_schedule[0].name, null)
  description = "Null if start schedule disabled."
}

output "stop_schedule_name" {
  value       = try(aws_scheduler_schedule.stop_schedule[0].name, null)
  description = "Null if stop schedule disabled."
}
