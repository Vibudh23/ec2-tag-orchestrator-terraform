# EC2 Tag Orchestrator Terraform Module

Deploys:
- Lambda: EC2-TagScheduler
- Lambda: EC2-StateChecker
- Step Functions orchestration
- EventBridge Scheduler (start/stop)
- CloudWatch Alarm (SFN failures -> SNS)
- IAM roles and policies

## Required Lambda source files
- EC2_TagScheduler.py
- EC2_StateChecker.py

## Usage
Consume via env folder under terraform/envs/<region>.

## Notifications
SNS receives:
- SUCCESS
- FAILED (instances did not reach desired state)
- NO TARGETS
- Step Functions failure alarms
