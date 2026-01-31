terraform {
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

locals {
  build_dir = "${path.module}/build"

  tag_scheduler_source = "${var.lambda_source_dir}/${var.tag_scheduler_filename}"
  state_checker_source = "${var.lambda_source_dir}/${var.state_checker_filename}"
}

resource "null_resource" "build_dir" {
  triggers = {
    build_dir = local.build_dir
  }
  provisioner "local-exec" {
    command = "mkdir -p ${local.build_dir}"
  }
}

data "archive_file" "tag_scheduler_zip" {
  depends_on  = [null_resource.build_dir]
  type        = "zip"
  source_file = local.tag_scheduler_source
  output_path = "${local.build_dir}/EC2_TagScheduler.zip"
}

data "archive_file" "state_checker_zip" {
  depends_on  = [null_resource.build_dir]
  type        = "zip"
  source_file = local.state_checker_source
  output_path = "${local.build_dir}/EC2_StateChecker.zip"
}

resource "aws_iam_role" "lambda_role" {
  name = "${var.name_prefix}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_basic_logs" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda_ec2_policy" {
  name = "${var.name_prefix}-lambda-ec2-policy"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "ec2:DescribeInstances",
        "ec2:StartInstances",
        "ec2:StopInstances"
      ]
      Resource = "*"
    }]
  })
}

resource "aws_lambda_function" "tag_scheduler" {
  function_name = "EC2-TagScheduler"
  role          = aws_iam_role.lambda_role.arn

  runtime = var.lambda_runtime
  handler = "EC2_TagScheduler.lambda_handler"

  filename         = data.archive_file.tag_scheduler_zip.output_path
  source_code_hash = data.archive_file.tag_scheduler_zip.output_base64sha256

  timeout = var.lambda_timeout

  environment {
    variables = {
      TAG_KEY   = var.tag_key
      TAG_VALUE = var.tag_value
    }
  }
}

resource "aws_lambda_function" "state_checker" {
  function_name = "EC2-StateChecker"
  role          = aws_iam_role.lambda_role.arn

  runtime = var.lambda_runtime
  handler = "EC2_StateChecker.lambda_handler"

  filename         = data.archive_file.state_checker_zip.output_path
  source_code_hash = data.archive_file.state_checker_zip.output_base64sha256

  timeout = var.lambda_timeout

  environment {
    variables = {
      TAG_KEY   = var.tag_key
      TAG_VALUE = var.tag_value
    }
  }
}

resource "aws_iam_role" "sfn_role" {
  name = "${var.name_prefix}-sfn-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = { Service = "states.amazonaws.com" }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "sfn_policy" {
  name = "${var.name_prefix}-sfn-policy"
  role = aws_iam_role.sfn_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["lambda:InvokeFunction"]
        Resource = [
          aws_lambda_function.tag_scheduler.arn,
          "${aws_lambda_function.tag_scheduler.arn}:*",
          aws_lambda_function.state_checker.arn,
          "${aws_lambda_function.state_checker.arn}:*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = var.sns_topic_arn
      }
    ]
  })
}

locals {
  state_machine_definition = jsonencode({
    Comment = "Tag based EC2 start/stop with verification, retries and SNS notification"
    StartAt = "Init"
    States  = {
      Init = {
        Type = "Pass"
        Parameters = {
          attempt          = 0
          "waitSeconds.$"  = "$.controls.waitSeconds"
          "action.$"       = "$.action"
          "desiredState.$" = "$.desiredState"
          "tagKey.$"       = "$.tagKey"
          "tagValue.$"     = "$.tagValue"
          snsTopicArn      = var.sns_topic_arn
        }
        ResultPath = "$"
        Next       = "InvokeTagSchedulerLambda"
      }

      InvokeTagSchedulerLambda = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke"
        Parameters = {
          FunctionName = aws_lambda_function.tag_scheduler.arn
          Payload = {
            "action.$"   = "$.action"
            "tagKey.$"   = "$.tagKey"
            "tagValue.$" = "$.tagValue"
          }
        }
        ResultPath = "$.lambdaResult"
        Retry = [{
          ErrorEquals     = ["Lambda.ServiceException","Lambda.AWSLambdaException","Lambda.SdkClientException","States.TaskFailed"]
          IntervalSeconds = 5
          BackoffRate     = 2
          MaxAttempts     = 3
        }]
        Next = "NoInstances?"
      }

      "NoInstances?" = {
        Type    = "Choice"
        Choices = [{
          Variable  = "$.lambdaResult.Payload.instanceIds[0]"
          IsPresent = false
          Next      = "PublishNoTargets"
        }]
        Default = "WaitBeforeCheck"
      }

      WaitBeforeCheck = {
        Type        = "Wait"
        SecondsPath = "$.waitSeconds"
        Next        = "CheckDesiredState"
      }

      CheckDesiredState = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke"
        Parameters = {
          FunctionName = aws_lambda_function.state_checker.arn
          Payload = {
            "instanceIds.$"  = "$.lambdaResult.Payload.instanceIds"
            "desiredState.$" = "$.desiredState"
          }
        }
        ResultPath = "$.stateCheck"
        Next       = "ReachedDesired?"
      }

      "ReachedDesired?" = {
        Type    = "Choice"
        Choices = [{
          Variable      = "$.stateCheck.Payload.allOk"
          BooleanEquals = true
          Next          = "PublishSuccess"
        }]
        Default = "IncrementAttempt"
      }

      IncrementAttempt = {
        Type = "Pass"
        Parameters = {
          "attempt.$"      = "States.MathAdd($.attempt, 1)"
          "waitSeconds.$"  = "$.waitSeconds"
          "action.$"       = "$.action"
          "desiredState.$" = "$.desiredState"
          "tagKey.$"       = "$.tagKey"
          "tagValue.$"     = "$.tagValue"
          "snsTopicArn.$"  = "$.snsTopicArn"
          "lambdaResult.$" = "$.lambdaResult"
          "stateCheck.$"   = "$.stateCheck"
        }
        ResultPath = "$"
        Next       = "AttemptsExceeded?"
      }

      "AttemptsExceeded?" = {
        Type    = "Choice"
        Choices = [{
          Variable                 = "$.attempt"
          NumericGreaterThanEquals = 10
          Next                     = "PublishFailure"
        }]
        Default = "WaitBeforeCheck"
      }

      PublishSuccess = {
        Type     = "Task"
        Resource = "arn:aws:states:::sns:publish"
        Parameters = {
          "TopicArn.$" = "$.snsTopicArn"
          "Message.$"  = "States.Format('SUCCESS | Action={} | DesiredState={} | Tag={}={} | Instances={} | States={}', $.action, $.desiredState, $.tagKey, $.tagValue, $.lambdaResult.Payload.instanceIds, $.stateCheck.Payload.states)"
        }
        Next = "Done"
      }

      PublishFailure = {
        Type     = "Task"
        Resource = "arn:aws:states:::sns:publish"
        Parameters = {
          "TopicArn.$" = "$.snsTopicArn"
          "Message.$"  = "States.Format('FAILED | Action={} | DesiredState={} | Tag={}={} | Attempts={} | Instances={} | LastStates={}', $.action, $.desiredState, $.tagKey, $.tagValue, $.attempt, $.lambdaResult.Payload.instanceIds, $.stateCheck.Payload.states)"
        }
        Next = "FailState"
      }

      PublishNoTargets = {
        Type     = "Task"
        Resource = "arn:aws:states:::sns:publish"
        Parameters = {
          "TopicArn.$" = "$.snsTopicArn"
          "Message.$"  = "States.Format('NO TARGETS | Action={} | Tag={}={} | Note=No instances matched the tag filter', $.action, $.tagKey, $.tagValue)"
        }
        Next = "Done"
      }

      Done = { Type = "Succeed" }

      FailState = {
        Type  = "Fail"
        Error = "InstanceStateNotReached"
        Cause = "Retries exhausted"
      }
    }
  })
}

resource "aws_sfn_state_machine" "orchestrator" {
  name     = "${var.name_prefix}-ec2-tag-orchestrator"
  role_arn = aws_iam_role.sfn_role.arn

  definition = local.state_machine_definition
}

resource "aws_iam_role" "scheduler_role" {
  name = "${var.name_prefix}-scheduler-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
      Action = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "scheduler_policy" {
  name = "${var.name_prefix}-scheduler-policy"
  role = aws_iam_role.scheduler_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["states:StartExecution"]
      Resource = aws_sfn_state_machine.orchestrator.arn
    }]
  })
}

resource "aws_scheduler_schedule" "start_schedule" {
  count      = var.enable_start_schedule ? 1 : 0
  name       = "${var.name_prefix}-start"
  group_name = "default"

  schedule_expression          = var.start_cron
  schedule_expression_timezone = var.schedule_timezone

  flexible_time_window { mode = "OFF" }

  target {
    arn      = aws_sfn_state_machine.orchestrator.arn
    role_arn = aws_iam_role.scheduler_role.arn

    input = jsonencode({
      action       = "start"
      desiredState = "running"
      tagKey       = var.tag_key
      tagValue     = var.tag_value
      controls     = { waitSeconds = var.wait_seconds }
    })
  }
}

resource "aws_scheduler_schedule" "stop_schedule" {
  count      = var.enable_stop_schedule ? 1 : 0
  name       = "${var.name_prefix}-stop"
  group_name = "default"

  schedule_expression          = var.stop_cron
  schedule_expression_timezone = var.schedule_timezone

  flexible_time_window { mode = "OFF" }

  target {
    arn      = aws_sfn_state_machine.orchestrator.arn
    role_arn = aws_iam_role.scheduler_role.arn

    input = jsonencode({
      action       = "stop"
      desiredState = "stopped"
      tagKey       = var.tag_key
      tagValue     = var.tag_value
      controls     = { waitSeconds = var.wait_seconds }
    })
  }
}

resource "aws_cloudwatch_metric_alarm" "sfn_failed_alarm" {
  alarm_name          = "${var.name_prefix}-sfn-executions-failed"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "ExecutionsFailed"
  namespace           = "AWS/States"
  period              = 300
  statistic           = "Sum"
  threshold           = 1

  dimensions = {
    StateMachineArn = aws_sfn_state_machine.orchestrator.arn
  }

  alarm_description = "Alarm when Step Functions executions fail"
  alarm_actions     = [var.sns_topic_arn]
}
