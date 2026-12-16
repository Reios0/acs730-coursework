output "backend_public_ip" {
  value = module.app.public_ips[0]
}

output "backend_instance_id" {
  value = module.app.instance_ids[0]
}

output "alarm_name" {
  value = aws_cloudwatch_metric_alarm.backend_status.alarm_name
}

