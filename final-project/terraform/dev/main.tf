provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = {
      Course      = "ACS730"
      Project     = "final-project"
      Role        = "api"
      Environment = "dev"
      Owner       = "kliu106"
    }
  }
}

variable "client_cidr" {
  type        = string
  description = "The only address allowed to call the backend (workstation)."
}

data "aws_ssm_parameter" "db_password" {
  name            = "/acs730/final-project/dev/db_password"
  with_decryption = true
}

module "app" {
  source      = "../modules"
  environment = "dev"
  project     = "final"
  owner       = "kliu106"
  vpc_cidr    = "10.40.0.0/16"
  public_subnets = {
    a = { cidr_block = "10.40.1.0/24", availability_zone = "us-east-1a" }
    b = { cidr_block = "10.40.2.0/24", availability_zone = "us-east-1b" }
  }
  instance_type       = "t3.micro"
  instance_count      = 1
  alarm_cpu_threshold = 80
  db_password         = data.aws_ssm_parameter.db_password.value
  http_cidrs          = [var.client_cidr]
  install_nginx       = false
}

# Monitoring signal from Week 11 (the instance's own health check).
# StatusCheckFailed is published every minute, so the alarm reaches OK in about three.
resource "aws_cloudwatch_metric_alarm" "backend_status" {
  alarm_name          = "final-project-dev-backend-status"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  alarm_description   = "Backend VM failed an EC2 system or instance status check"
  dimensions          = { InstanceId = module.app.instance_ids[0] }
}

