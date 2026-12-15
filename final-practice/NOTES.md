# Final Practice -- Notes

## Task 5: the monitoring signal

The alarm watches Route 53 `HealthCheckStatus` for `/healthz` on NodePort 30080: with the Task 2 Deployment (label mismatch and container port 8080), no Pod ever became Ready, the Service had no endpoints, and this alarm would have gone to ALARM within two minutes of the deploy and notified the SNS topic instead of the pipeline reporting green.
The threshold is `Minimum < 1` over two consecutive 60-second periods (the rate CloudWatch publishes this metric), so a single failed probe does not page anyone but two straight minutes of an unreachable health endpoint does, and `treat_missing_data = breaching` because a health check that stops reporting is itself a failure.
