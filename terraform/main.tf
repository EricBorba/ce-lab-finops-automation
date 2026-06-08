terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.0" }
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region"          { default = "us-east-1" }
variable "notification_email"  { type = string }
variable "monthly_budget"      { default = 50 }

data "archive_file" "daily_cost" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/daily-cost-report"
  output_path = "${path.module}/daily-cost-report.zip"
}

data "archive_file" "idle_checker" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/idle-resource-checker"
  output_path = "${path.module}/idle-resource-checker.zip"
}

data "archive_file" "weekly_digest" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/weekly-digest"
  output_path = "${path.module}/weekly-digest.zip"
}

resource "aws_sns_topic" "finops" {
  name = "finops-reports-tf"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.finops.arn
  protocol  = "email"
  endpoint  = var.notification_email
}

resource "aws_iam_role" "lambda" {
  name = "finops-lambda-role-tf"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "lambda" {
  name = "finops-lambda-access-tf"
  role = aws_iam_role.lambda.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ce:GetCostAndUsage", "ce:GetCostForecast"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = aws_sns_topic.finops.arn
      },
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeVolumes", "ec2:DescribeInstances", "ec2:DescribeAddresses"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:aws:logs:*:*:*"
      }
    ]
  })
}

resource "aws_lambda_function" "daily_cost" {
  function_name    = "finops-daily-cost-report-tf"
  filename         = data.archive_file.daily_cost.output_path
  source_code_hash = data.archive_file.daily_cost.output_base64sha256
  handler          = "lambda_function.lambda_handler"
  runtime          = "python3.12"
  timeout          = 30
  role             = aws_iam_role.lambda.arn
  environment {
    variables = { SNS_TOPIC_ARN = aws_sns_topic.finops.arn }
  }
}

resource "aws_lambda_function" "idle_checker" {
  function_name    = "finops-idle-resource-checker-tf"
  filename         = data.archive_file.idle_checker.output_path
  source_code_hash = data.archive_file.idle_checker.output_base64sha256
  handler          = "lambda_function.lambda_handler"
  runtime          = "python3.12"
  timeout          = 30
  role             = aws_iam_role.lambda.arn
  environment {
    variables = { SNS_TOPIC_ARN = aws_sns_topic.finops.arn }
  }
}

resource "aws_lambda_function" "weekly_digest" {
  function_name    = "finops-weekly-digest-tf"
  filename         = data.archive_file.weekly_digest.output_path
  source_code_hash = data.archive_file.weekly_digest.output_base64sha256
  handler          = "lambda_function.lambda_handler"
  runtime          = "python3.12"
  timeout          = 60
  role             = aws_iam_role.lambda.arn
  environment {
    variables = { SNS_TOPIC_ARN = aws_sns_topic.finops.arn }
  }
}

resource "aws_cloudwatch_event_rule" "daily" {
  name                = "finops-daily-cost-tf"
  schedule_expression = "cron(0 8 * * ? *)"
}

resource "aws_cloudwatch_event_target" "daily" {
  rule = aws_cloudwatch_event_rule.daily.name
  arn  = aws_lambda_function.daily_cost.arn
}

resource "aws_lambda_permission" "daily" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.daily_cost.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.daily.arn
}

resource "aws_cloudwatch_event_rule" "weekly_idle" {
  name                = "finops-weekly-idle-tf"
  schedule_expression = "cron(0 9 ? * MON *)"
}

resource "aws_cloudwatch_event_target" "weekly_idle" {
  rule = aws_cloudwatch_event_rule.weekly_idle.name
  arn  = aws_lambda_function.idle_checker.arn
}

resource "aws_lambda_permission" "weekly_idle" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.idle_checker.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.weekly_idle.arn
}

resource "aws_cloudwatch_event_rule" "weekly_digest" {
  name                = "finops-weekly-digest-tf"
  schedule_expression = "cron(0 10 ? * MON *)"
}

resource "aws_cloudwatch_event_target" "weekly_digest" {
  rule = aws_cloudwatch_event_rule.weekly_digest.name
  arn  = aws_lambda_function.weekly_digest.arn
}

resource "aws_lambda_permission" "weekly_digest" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.weekly_digest.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.weekly_digest.arn
}

output "sns_topic_arn"      { value = aws_sns_topic.finops.arn }
output "daily_lambda_arn"   { value = aws_lambda_function.daily_cost.arn }
output "idle_lambda_arn"    { value = aws_lambda_function.idle_checker.arn }
output "digest_lambda_arn"  { value = aws_lambda_function.weekly_digest.arn }
