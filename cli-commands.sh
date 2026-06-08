#!/usr/bin/env bash
# Lab M7.10 - FinOps Automation and Reporting
# All CLI commands executed successfully, in chronological order

# ── Step 1: SNS Topic and Email Subscription ──────────────────────────────────

TOPIC_ARN=$(aws sns create-topic \
  --name finops-daily-report \
  --query "TopicArn" \
  --output text)

echo "Topic ARN: $TOPIC_ARN"

aws sns subscribe \
  --topic-arn "$TOPIC_ARN" \
  --protocol email \
  --notification-endpoint eric.borba@gmail.com

# ── Step 2: IAM Role ──────────────────────────────────────────────────────────

aws iam create-role \
  --role-name FinOpsLambdaRole \
  --assume-role-policy-document file://lambda-trust-policy.json

aws iam attach-role-policy \
  --role-name FinOpsLambdaRole \
  --policy-arn arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole

ROLE_ARN=$(aws iam get-role \
  --role-name FinOpsLambdaRole \
  --query "Role.Arn" \
  --output text)

echo "Role ARN: $ROLE_ARN"

aws iam put-role-policy \
  --role-name FinOpsLambdaRole \
  --policy-name FinOpsAccess \
  --policy-document file://finops-lambda-policy.json

sleep 10

# ── Step 3: Daily Cost Report Lambda ─────────────────────────────────────────

cd lambda/daily-cost-report
zip function.zip lambda_function.py

aws lambda create-function \
  --function-name daily-cost-report \
  --runtime python3.12 \
  --role "arn:aws:iam::871939031886:role/FinOpsLambdaRole" \
  --handler lambda_function.lambda_handler \
  --zip-file fileb://function.zip \
  --timeout 30 \
  --environment "Variables={SNS_TOPIC_ARN=arn:aws:sns:us-east-1:871939031886:finops-daily-report}"

cd ../..

# ── Step 4: EventBridge Rule — Daily Cost Report ──────────────────────────────

aws events put-rule \
  --name finops-daily-cost-report \
  --schedule-expression "cron(0 8 * * ? *)" \
  --state ENABLED \
  --description "Trigger daily cost report Lambda at 8 AM UTC"

LAMBDA_ARN=$(aws lambda get-function \
  --function-name daily-cost-report \
  --query "Configuration.FunctionArn" \
  --output text)

aws events put-targets \
  --rule finops-daily-cost-report \
  --targets "Id=daily-cost-report,Arn=$LAMBDA_ARN"

aws lambda add-permission \
  --function-name daily-cost-report \
  --statement-id eventbridge-daily \
  --action lambda:InvokeFunction \
  --principal events.amazonaws.com \
  --source-arn "$(aws events describe-rule --name finops-daily-cost-report --query 'Arn' --output text)"

# ── Step 5: Idle Resource Checker Lambda ─────────────────────────────────────

cd lambda/idle-resource-checker
zip function.zip lambda_function.py

aws lambda create-function \
  --function-name idle-resource-checker \
  --runtime python3.12 \
  --role "arn:aws:iam::871939031886:role/FinOpsLambdaRole" \
  --handler lambda_function.lambda_handler \
  --zip-file fileb://function.zip \
  --timeout 30 \
  --environment "Variables={SNS_TOPIC_ARN=arn:aws:sns:us-east-1:871939031886:finops-daily-report}"

cd ../..

# ── Step 6: EventBridge Rule — Weekly Idle Check ──────────────────────────────

aws events put-rule \
  --name finops-weekly-idle-check \
  --schedule-expression "cron(0 9 ? * MON *)" \
  --state ENABLED \
  --description "Weekly idle resource scan every Monday at 9 AM UTC"

IDLE_LAMBDA_ARN=$(aws lambda get-function \
  --function-name idle-resource-checker \
  --query "Configuration.FunctionArn" \
  --output text)

aws events put-targets \
  --rule finops-weekly-idle-check \
  --targets "Id=idle-resource-checker,Arn=$IDLE_LAMBDA_ARN"

aws lambda add-permission \
  --function-name idle-resource-checker \
  --statement-id eventbridge-weekly \
  --action lambda:InvokeFunction \
  --principal events.amazonaws.com \
  --source-arn "$(aws events describe-rule --name finops-weekly-idle-check --query 'Arn' --output text)"

# ── Step 7: Weekly Digest Lambda ─────────────────────────────────────────────

cd lambda/weekly-digest
zip function.zip lambda_function.py

aws lambda create-function \
  --function-name finops-weekly-digest \
  --runtime python3.12 \
  --role "arn:aws:iam::871939031886:role/FinOpsLambdaRole" \
  --handler lambda_function.lambda_handler \
  --zip-file fileb://function.zip \
  --timeout 60 \
  --environment "Variables={SNS_TOPIC_ARN=arn:aws:sns:us-east-1:871939031886:finops-daily-report}"

cd ../..

# ── Step 7 continued: EventBridge Rule — Weekly Digest ───────────────────────

aws events put-rule \
  --name finops-weekly-digest \
  --schedule-expression "cron(0 10 ? * MON *)" \
  --state ENABLED \
  --description "FinOps weekly digest every Monday at 10 AM UTC"

DIGEST_ARN=$(aws lambda get-function \
  --function-name finops-weekly-digest \
  --query "Configuration.FunctionArn" \
  --output text)

aws events put-targets \
  --rule finops-weekly-digest \
  --targets "Id=weekly-digest,Arn=$DIGEST_ARN"

aws lambda add-permission \
  --function-name finops-weekly-digest \
  --statement-id eventbridge-digest \
  --action lambda:InvokeFunction \
  --principal events.amazonaws.com \
  --source-arn "$(aws events describe-rule --name finops-weekly-digest --query 'Arn' --output text)"

aws events list-rules --name-prefix finops \
  --query "Rules[].{Name:Name,Schedule:ScheduleExpression,State:State}" \
  --output table

# ── Extra Mile 1: Terraform Module ───────────────────────────────────────────

cd terraform
terraform init
terraform plan -var="notification_email=eric.borba@gmail.com"
terraform apply -var="notification_email=eric.borba@gmail.com" -auto-approve
cd ..

# ── Extra Mile 3: Cost Anomaly Lambda ────────────────────────────────────────

cd lambda/cost-anomaly
zip function.zip lambda_function.py

aws lambda create-function \
  --function-name finops-cost-anomaly \
  --runtime python3.12 \
  --role "arn:aws:iam::871939031886:role/FinOpsLambdaRole" \
  --handler lambda_function.lambda_handler \
  --zip-file fileb://function.zip \
  --timeout 30 \
  --environment "Variables={SNS_TOPIC_ARN=arn:aws:sns:us-east-1:871939031886:finops-daily-report}"

cd ../..

aws events put-rule \
  --name finops-cost-anomaly \
  --schedule-expression "cron(0 8 * * ? *)" \
  --state ENABLED \
  --description "Daily cost anomaly check at 8 AM UTC"

ANOMALY_ARN=$(aws lambda get-function \
  --function-name finops-cost-anomaly \
  --query "Configuration.FunctionArn" \
  --output text)

aws events put-targets \
  --rule finops-cost-anomaly \
  --targets "Id=finops-cost-anomaly,Arn=$ANOMALY_ARN"

aws lambda add-permission \
  --function-name finops-cost-anomaly \
  --statement-id eventbridge-anomaly \
  --action lambda:InvokeFunction \
  --principal events.amazonaws.com \
  --source-arn "$(aws events describe-rule --name finops-cost-anomaly --query 'Arn' --output text)"

# ── Step 8: Test All Lambda Functions ────────────────────────────────────────

aws lambda invoke \
  --function-name daily-cost-report \
  --payload '{}' \
  /tmp/daily-response.json
cat /tmp/daily-response.json | python3 -m json.tool

aws lambda invoke \
  --function-name idle-resource-checker \
  --payload '{}' \
  /tmp/idle-response.json
cat /tmp/idle-response.json | python3 -m json.tool

aws lambda invoke \
  --function-name finops-weekly-digest \
  --payload '{}' \
  /tmp/digest-response.json
cat /tmp/digest-response.json | python3 -m json.tool

aws lambda invoke \
  --function-name finops-cost-anomaly \
  --payload '{}' \
  /tmp/anomaly-response.json
cat /tmp/anomaly-response.json | python3 -m json.tool
