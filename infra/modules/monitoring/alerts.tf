# SLO alerts for booking-api, from the request data Application Insights writes to the
# workspace (AppRequests, 100 % sampling). SLOs from Milestone 1: availability 99.95 %,
# p95 latency under 200 ms.
#
# Burn rate = how fast the error budget (0.05 % of bookings may fail) is being used.
# A burn rate of 1 uses exactly the monthly budget in a month; 14 uses about 2 % of it
# per hour. Each alert checks a long and a short window: the long window shows the problem
# is real, the short one that it is still going on, so the alert also clears quickly
# once fixed (multiwindow burn-rate alerting, Google SRE Workbook ch. 5).
#
#   critical  burn rate >= 14 over 1 h  and 5 min   page on-call now
#   warning   burn rate >= 3  over 6 h  and 30 min  look at it today
#   latency   p95 >= 200 ms over 30 min             look at it today

locals {
  burn_rate_query = <<-KQL
    let budget = 1 - ${var.availability_slo};
    AppRequests
    | where AppRoleName endswith "${var.slo_service}" and Url has "/book"
    | summarize Total = sum(ItemCount), Failed = sumif(ItemCount, Success == false),
                TotalShort = sumif(ItemCount, TimeGenerated > ago(%SHORT%)),
                FailedShort = sumif(ItemCount, Success == false and TimeGenerated > ago(%SHORT%))
    | where Total >= 100 and TotalShort > 0
    | extend BurnRate = round(todouble(Failed) / Total / budget, 1),
             BurnRateShort = round(todouble(FailedShort) / TotalShort / budget, 1)
    | where BurnRate >= %RATE% and BurnRateShort >= %RATE%
    | project BurnRate, BurnRateShort, Total, Failed
  KQL

  burn_rate_alerts = {
    critical = { severity = 1, frequency = "PT5M", window = "PT1H", short = "5m", rate = 14, text = "Critical: booking error budget burning at 14x or more (1 h and 5 min). Follow the incident runbooks." }
    warning  = { severity = 2, frequency = "PT15M", window = "PT6H", short = "30m", rate = 3, text = "Warning: booking error budget burning at 3x or more (6 h and 30 min). Investigate today." }
  }
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "burn_rate" {
  for_each             = local.burn_rate_alerts
  name                 = "alert-${var.name}-slo-burn-${each.key}"
  display_name         = "SLO burn rate ${each.key} (${var.name})"
  description          = each.value.text
  resource_group_name  = var.resource_group_name
  location             = var.location
  scopes               = [azurerm_log_analytics_workspace.this.id]
  severity             = each.value.severity
  evaluation_frequency = each.value.frequency
  window_duration      = each.value.window

  # The AppRequests table only exists after the app has sent data, so a fresh
  # environment would otherwise fail here.
  skip_query_validation   = true
  auto_mitigation_enabled = true

  criteria {
    query                   = replace(replace(local.burn_rate_query, "%SHORT%", each.value.short), "%RATE%", tostring(each.value.rate))
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0
  }

  action {
    action_groups = [var.oncall_action_group_id]
  }

  tags = var.tags
}

resource "azurerm_monitor_scheduled_query_rules_alert_v2" "latency" {
  name                 = "alert-${var.name}-slo-latency"
  display_name         = "SLO latency p95 (${var.name})"
  description          = "booking p95 latency at or above ${var.latency_slo_ms} ms over 30 minutes."
  resource_group_name  = var.resource_group_name
  location             = var.location
  scopes               = [azurerm_log_analytics_workspace.this.id]
  severity             = 2
  evaluation_frequency = "PT5M"
  window_duration      = "PT30M"

  skip_query_validation   = true
  auto_mitigation_enabled = true

  criteria {
    query                   = <<-KQL
      AppRequests
      | where AppRoleName endswith "${var.slo_service}" and Url has "/book"
      | summarize Total = sum(ItemCount), P95 = percentilew(DurationMs, ItemCount, 95)
      | where Total >= 50 and P95 >= ${var.latency_slo_ms}
    KQL
    time_aggregation_method = "Count"
    operator                = "GreaterThan"
    threshold               = 0
  }

  action {
    action_groups = [var.oncall_action_group_id]
  }

  tags = var.tags
}
