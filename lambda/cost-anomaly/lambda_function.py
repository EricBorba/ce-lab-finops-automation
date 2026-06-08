import boto3
import os
from datetime import datetime, timedelta


def lambda_handler(event, context):
    ce = boto3.client("ce", region_name="us-east-1")
    sns = boto3.client("sns")

    today = datetime.utcnow().date()
    yesterday = today - timedelta(days=1)
    week_ago = today - timedelta(days=8)

    weekly = ce.get_cost_and_usage(
        TimePeriod={"Start": week_ago.isoformat(), "End": yesterday.isoformat()},
        Granularity="DAILY",
        Metrics=["UnblendedCost"],
    )

    daily_totals = [float(d["Total"]["UnblendedCost"]["Amount"]) for d in weekly["ResultsByTime"]]
    seven_day_avg = sum(daily_totals) / len(daily_totals) if daily_totals else 0

    current = ce.get_cost_and_usage(
        TimePeriod={"Start": yesterday.isoformat(), "End": today.isoformat()},
        Granularity="DAILY",
        Metrics=["UnblendedCost"],
        GroupBy=[{"Type": "DIMENSION", "Key": "SERVICE"}],
    )

    today_total = sum(
        float(g["Metrics"]["UnblendedCost"]["Amount"])
        for g in current["ResultsByTime"][0]["Groups"]
    )

    threshold = seven_day_avg * 1.2
    is_anomaly = today_total > threshold and seven_day_avg > 0

    report = f"""=== Cost Anomaly Investigation — {yesterday.isoformat()} ===

Yesterday's spend:  ${today_total:.2f}
7-day average:      ${seven_day_avg:.2f}
120% threshold:     ${threshold:.2f}
Anomaly detected:   {'YES' if is_anomaly else 'No'}
"""

    if is_anomaly:
        report += "\nSERVICE BREAKDOWN (sorted by spend):\n"
        svc_costs = []
        for g in current["ResultsByTime"][0]["Groups"]:
            amt = float(g["Metrics"]["UnblendedCost"]["Amount"])
            if amt > 0.01:
                svc_costs.append((g["Keys"][0], amt))
        svc_costs.sort(key=lambda x: x[1], reverse=True)

        for svc, amt in svc_costs[:10]:
            pct_of_total = (amt / today_total * 100) if today_total > 0 else 0
            report += f"  {svc[:40]:<40} ${amt:>8.2f} ({pct_of_total:.1f}%)\n"

        report += f"\nThe top service accounts for {svc_costs[0][1] / today_total * 100:.0f}% of yesterday's spend.\n"
        report += "Investigate recent deployments or scaling events for this service.\n"

    topic_arn = os.environ["SNS_TOPIC_ARN"]
    if is_anomaly:
        sns.publish(
            TopicArn=topic_arn,
            Subject=f"COST ANOMALY: ${today_total:.2f} yesterday (120% of avg ${seven_day_avg:.2f})",
            Message=report,
        )

    return {
        "anomaly_detected": is_anomaly,
        "yesterday_spend": today_total,
        "seven_day_avg": seven_day_avg,
        "threshold": threshold,
    }
