# Lab M7.10 - FinOps Automation and Reporting

![AWS Lambda](https://img.shields.io/badge/AWS-Lambda-FF9900?logo=awslambda&logoColor=white)
![Amazon EventBridge](https://img.shields.io/badge/AWS-EventBridge-FF4F8B?logo=amazonaws&logoColor=white)
![Amazon SNS](https://img.shields.io/badge/AWS-SNS-FF9900?logo=amazonaws&logoColor=white)
![AWS Cost Explorer](https://img.shields.io/badge/AWS-Cost%20Explorer-FF9900?logo=amazonaws&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.12-3776AB?logo=python&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-≥1.6-7B42BC?logo=terraform&logoColor=white)

## What I Did
- Built three Lambda functions: daily cost report, idle resource checker, weekly digest
- Built a fourth Lambda for cost anomaly correlation (Extra Mile)
- Configured EventBridge rules for automated scheduling
- Set up SNS email delivery for all reports
- Deployed the entire stack as a reusable Terraform module (Extra Mile)

## Key Findings
- Daily average spend: ~$0.00 (lab account with minimal activity)
- Idle resources found: 0 unattached volumes, 2 stopped instances, 0 unused EIPs
- Estimated monthly waste from idle resources: $1.00

## Architecture

```
EventBridge (cron 0 8 * * ? *)   → Lambda (daily-cost-report)      → SNS → Email (daily at 8 AM)
EventBridge (cron 0 9 ? * MON *) → Lambda (idle-resource-checker)  → SNS → Email (Mondays at 9 AM)
EventBridge (cron 0 10 ? * MON *)→ Lambda (finops-weekly-digest)   → SNS → Email (Mondays at 10 AM)
EventBridge (cron 0 8 * * ? *)   → Lambda (finops-cost-anomaly)    → SNS → Email (only on anomaly)
```

## Step 1 — SNS Topic and Email Subscription

Created the `finops-daily-report` SNS topic and subscribed via email.

![SNS CLI commands](screenshots/01-sns-topic-subscribe-cli.png)

The confirmation email arrived immediately:

![SNS subscription email](screenshots/02-sns-subscription-email.png)

![SNS subscription confirmed](screenshots/03-sns-subscription-confirmed.png)

## Step 2 — IAM Role

Created `FinOpsLambdaRole` with the `AWSLambdaBasicExecutionRole` managed policy and the `FinOpsAccess` inline policy granting Cost Explorer, SNS Publish, and EC2 Describe permissions.

![IAM role creation](screenshots/04-iam-role-creation.png)

- **Role**: `FinOpsLambdaRole`
- **Managed policy**: `AWSLambdaBasicExecutionRole`
- **Inline policy**: `FinOpsAccess` — grants `ce:GetCostAndUsage`, `ce:GetCostForecast`, `sns:Publish`, `ec2:Describe*`

## Step 3 — Daily Cost Report Lambda

Deployed the `daily-cost-report` function (Python 3.12, 30 s timeout). Fetches yesterday's costs grouped by service, calculates day-over-day change, and publishes to SNS.

![daily-cost-report Lambda created](screenshots/05-lambda-daily-cost-report-created.png)

Then wired the EventBridge rule (`cron(0 8 * * ? *)`) to trigger it daily at 8 AM UTC:

![EventBridge daily cost rule](screenshots/06-eventbridge-daily-cost-rule.png)

## Step 4 — Idle Resource Checker Lambda

Deployed `idle-resource-checker` to identify unattached EBS volumes, stopped EC2 instances, and unused Elastic IPs.

![idle-resource-checker Lambda created](screenshots/07-lambda-idle-resource-checker-created.png)

EventBridge rule triggers every Monday at 9 AM UTC:

![EventBridge weekly idle rule](screenshots/08-eventbridge-weekly-idle-rule.png)

## Step 5 — Weekly Digest Lambda

Deployed `finops-weekly-digest` combining cost data and idle resource findings into a single weekly report.

![weekly-digest Lambda created](screenshots/09-lambda-weekly-digest-created.png)

EventBridge rule triggers every Monday at 10 AM UTC, and all three rules confirmed ENABLED:

![EventBridge weekly digest rule](screenshots/10-eventbridge-weekly-digest-rule.png)

![EventBridge all rules list](screenshots/11-eventbridge-rules-list.png)

## Lambda Functions

| Function | Trigger | Purpose |
|---|---|---|
| `daily-cost-report` | Daily 8 AM UTC | Fetches costs by service, calculates day-over-day change, publishes to SNS |
| `idle-resource-checker` | Mondays 9 AM UTC | Identifies unattached EBS, stopped instances, unused EIPs |
| `finops-weekly-digest` | Mondays 10 AM UTC | Combines cost data and idle resource findings into a single report |
| `finops-cost-anomaly` | Daily 8 AM UTC | Alerts only when spend exceeds 120% of the 7-day average |

## Testing — Lambda Invocations

Invoked all three core functions manually. All returned `statusCode: 200`. The idle checker found 2 stopped EC2 instances with an estimated monthly waste of $1.00.

![Lambda invoke responses](screenshots/12-lambda-invoke-responses.png)

## Email Outputs

Daily cost report received — $0.00 spend as expected for the lab account:

![Daily cost report email](screenshots/13-email-daily-cost-report.png)

Idle resource report — 2 stopped instances detected:

![Idle resource report email](screenshots/14-email-idle-resource-report.png)

Weekly digest combining both cost summary and idle findings:

![Weekly digest email](screenshots/15-email-weekly-digest.png)

## Extra Mile 1 — Terraform Module

Deployed the full stack as a reusable Terraform module (`terraform/main.tf`). All resource names use a `-tf` suffix to coexist with the CLI-deployed resources without conflicts. Added CloudWatch Logs permissions to the IAM policy (improvement over the CLI version).

Terraform plan showing 13 resources to create:

![Terraform plan output](screenshots/16-terraform-plan-output.png)

**Variables**: `aws_region` (default `us-east-1`), `notification_email`, `monthly_budget` (default `50`)

**Outputs**: `sns_topic_arn`, `daily_lambda_arn`, `idle_lambda_arn`, `digest_lambda_arn`

## Extra Mile 3 — Cost Anomaly Correlation Lambda

Deployed `finops-cost-anomaly` — triggers an SNS alert **only** when yesterday's spend exceeds 120% of the 7-day rolling average. Stays silent on normal days.

![cost-anomaly Lambda created](screenshots/17-lambda-cost-anomaly-created.png)

EventBridge rule runs daily at 8 AM UTC alongside the cost report:

![EventBridge cost anomaly rule](screenshots/18-eventbridge-cost-anomaly-rule.png)

All four Lambda functions invoked — anomaly not triggered (spend near zero, below threshold):

![All four Lambda invocations](screenshots/19-lambda-invoke-all-four.png)
