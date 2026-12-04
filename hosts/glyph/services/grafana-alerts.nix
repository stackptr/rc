# Grafana-managed alert rules, provisioned so they live in the flake rather
# than only in Grafana's database. All rules route to the default policy
# (Slack). Datasource UIDs are pinned in ./grafana.nix.
_: let
  prometheus = "PBFA97CFB590B2093";
  loki = "P8E80F9AEF21F6940";

  # Hosts that ship journald logs to Loki via Alloy.
  logHosts = ["glyph" "spore" "zeta"];

  # Build a rule: query A (instant) compared by threshold expression C.
  # C fires on each series whose value passes the evaluator (default > 0),
  # so a PromQL filter must leave a non-zero value: `up == 0` keeps only
  # zeros and never fires. Query the raw value and set the evaluator instead.
  mkRule = {
    uid,
    title,
    expr,
    summary,
    datasourceUid ? prometheus,
    evaluator ? {
      type = "gt";
      params = [0];
    },
    for ? "5m",
    noDataState ? "OK",
    # A query error (datasource down) is not this rule's condition. Leaving
    # it at "Error" makes every rule raise a label-less DatasourceError named
    # after itself ("ZFS pool [no value] is not ONLINE"). Datasource outages
    # are covered by the *-unreachable rules below and by Gatus on zeta.
    execErrState ? "OK",
    severity ? "warning",
  }: {
    inherit uid title for noDataState execErrState;
    condition = "C";
    isPaused = false;
    labels.severity = severity;
    annotations.summary = summary;
    data = [
      {
        refId = "A";
        inherit datasourceUid;
        relativeTimeRange = {
          from = 600;
          to = 0;
        };
        model =
          {
            refId = "A";
            inherit expr;
          }
          // (
            if datasourceUid == loki
            then {queryType = "instant";}
            else {instant = true;}
          );
      }
      {
        refId = "C";
        datasourceUid = "__expr__";
        model = {
          refId = "C";
          type = "threshold";
          expression = "A";
          conditions = [{inherit evaluator;}];
        };
      }
    ];
  };

  systemRules = [
    (mkRule {
      uid = "systemd-unit-failed";
      title = "Systemd unit failed";
      expr = ''node_systemd_unit_state{state="failed", name=~".+\\.service"} == 1'';
      summary = "{{ $labels.name }} is in failed state on {{ $labels.instance }}";
      for = "2m";
    })
    (mkRule {
      uid = "systemd-units-stopped";
      title = "Systemd units stopped";
      # A switch interrupted after its stop phase leaves units inactive, not
      # failed (glyph, 2026-10-22: a deploy-rs rollback died mid-switch), so
      # the failed-unit rule never sees it. Compares active services with the
      # host's peak over 6h; a deploy that removes several services fires
      # until the peak ages out. Can't fire when glyph's own Prometheus or
      # Grafana is among the stopped units: Gatus covers that.
      expr = ''
        max_over_time(count by (instance) (node_systemd_unit_state{state="active", name=~".+\\.service"} == 1)[6h:1m])
          - count by (instance) (node_systemd_unit_state{state="active", name=~".+\\.service"} == 1)
      '';
      evaluator = {
        type = "gt";
        params = [5];
      };
      summary = "{{ $labels.instance }} has {{ printf \"%.0f\" $values.A.Value }} fewer active services than its 6h peak; check `systemctl list-units --type=service --state=inactive` and the last deploy";
      for = "10m";
    })
    (mkRule {
      uid = "scrape-target-down";
      title = "Scrape target down";
      expr = "up";
      evaluator = {
        type = "lt";
        params = [1];
      };
      summary = "Prometheus cannot scrape job {{ $labels.job }} on {{ $labels.instance }}";
      severity = "critical";
    })
    (mkRule {
      uid = "filesystem-full";
      title = "Filesystem nearly full";
      # Stroma: /private holds Xcode's sealed simulator runtimes (always ~98%
      # full), the agenix ramdisk and app nullfs wrappers; /Volumes/Archive
      # (smbfs) is glyph's pool, covered by the ZFS rule. APFS volumes share
      # their container's free space, so only the Data volume is checked.
      expr = ''100 * (1 - node_filesystem_avail_bytes{fstype!~"tmpfs|ramfs|overlay|squashfs|nfs.*|smbfs|nullfs|autofs|devicefs", mountpoint!~"/nix/store|/private/.*"} / node_filesystem_size_bytes) > 90 unless on(instance, mountpoint) node_filesystem_size_bytes{fstype="apfs", mountpoint!="/System/Volumes/Data"}'';
      summary = "{{ $labels.mountpoint }} on {{ $labels.instance }} is {{ printf \"%.0f\" $values.A.Value }}% full";
      for = "15m";
    })
    (mkRule {
      uid = "memory-low";
      title = "Memory low";
      expr = "100 * node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes < 10";
      summary = "{{ $labels.instance }} has {{ printf \"%.0f\" $values.A.Value }}% memory available";
      for = "10m";
    })
    # Pressure stall information: the share of time some task was stalled
    # waiting for the resource. Unlike utilisation, it stays low on a busy
    # host whose work isn't contending (glyph's capped AudioMuse workers), and
    # rises when something is actually being made to wait. macOS has no PSI,
    # so Stroma has no series.
    (mkRule {
      uid = "cpu-pressure";
      title = "CPU pressure high";
      expr = "100 * rate(node_pressure_cpu_waiting_seconds_total[10m]) > 50";
      summary = "Runnable tasks on {{ $labels.instance }} waited for CPU {{ printf \"%.0f\" $values.A.Value }}% of the time over 10m";
      for = "30m";
    })
    (mkRule {
      uid = "memory-pressure";
      title = "Memory pressure high";
      # Catches reclaim and swap thrashing while MemAvailable still looks fine
      expr = "100 * rate(node_pressure_memory_waiting_seconds_total[5m]) > 10";
      summary = "Tasks on {{ $labels.instance }} stalled on memory {{ printf \"%.0f\" $values.A.Value }}% of the time over 5m";
      for = "10m";
    })
    (mkRule {
      uid = "oom-kill";
      title = "OOM kill";
      expr = "increase(node_vmstat_oom_kill[10m]) > 0";
      summary = "The kernel OOM-killed {{ printf \"%.0f\" $values.A.Value }} process(es) on {{ $labels.instance }} in the last 10m; check {app=\"kernel\"} in Loki";
      for = "0s";
    })
    (mkRule {
      uid = "backup-stale";
      title = "Backup timer stale";
      expr = ''time() - node_systemd_timer_last_trigger_seconds{name=~"restic-backups-.+\\.timer"} > 26 * 3600'';
      summary = "{{ $labels.name }} on {{ $labels.instance }} has not triggered in over 26h";
    })
    (mkRule {
      uid = "reboot-required";
      title = "Reboot required";
      # modules/nixos/reboot-required.nix; the series is absent when the
      # booted kernel is current
      expr = "(time() - nixos_reboot_required_since_seconds) / 86400 > 7";
      summary = "{{ $labels.instance }} has run an older kernel than its active system for {{ printf \"%.0f\" $values.A.Value }} days; reboot it";
    })
    (mkRule {
      uid = "systemd-unit-restarting";
      title = "Systemd unit restart loop";
      # Restart= keeps a crash-looping unit out of the failed state, so the
      # failed-unit rule never sees it.
      expr = "increase(node_systemd_service_restart_total[15m]) > 3";
      summary = "{{ $labels.name }} on {{ $labels.instance }} restarted {{ printf \"%.0f\" $values.A.Value }} times in 15m";
    })
    (mkRule {
      uid = "mac-thermal-pressure";
      title = "Mac thermal pressure";
      # mactop on Stroma: 0 Nominal, 1 Fair, 2 Serious, 3 Critical. Serious
      # and above means macOS is throttling the SoC (e.g. during inference).
      expr = "mactop_thermal_state >= 2";
      summary = "{{ $labels.instance }} has been at thermal state {{ $values.A.Value }} (2 Serious, 3 Critical) for 10m and is throttling";
      for = "10m";
    })
    (mkRule {
      uid = "mac-swap-growth";
      title = "Mac swap growing fast";
      # macOS never jetsams a frontmost app: a runaway one (a Safari tab, 3 Dec
      # 2026) is compressed, then swapped until the disk fills, and the Mac
      # stops answering logins about 90 minutes in. The swap level alone isn't
      # a signal: Stroma held 30 GB for a week in Nov without trouble. That
      # incident grew 8 GB per 10m; the steepest growth in the 60 days before
      # it was 7 GB in 15m.
      expr = ''delta(mactop_memory_gb{type="swap_used"}[30m])'';
      evaluator = {
        type = "gt";
        params = [8];
      };
      summary = "Swap on {{ $labels.instance }} grew {{ printf \"%.0f\" $values.A.Value }} GB in 30m; find the process with `top -o mem` before the Mac stops responding";
    })
  ];

  storageRules = [
    (mkRule {
      uid = "zfs-pool-unhealthy";
      title = "ZFS pool unhealthy";
      # zfs_exporter: 0 = ONLINE; anything else is degraded, faulted, etc.
      expr = "zfs_pool_health != 0";
      summary = "ZFS pool {{ $labels.pool }} on {{ $labels.instance }} is not ONLINE";
      severity = "critical";
      for = "1m";
    })
    (mkRule {
      uid = "zfs-pool-full";
      title = "ZFS pool nearly full";
      expr = "100 * zfs_pool_allocated_bytes / zfs_pool_size_bytes > 85";
      summary = "ZFS pool {{ $labels.pool }} is {{ printf \"%.0f\" $values.A.Value }}% allocated";
      for = "1h";
    })
    (mkRule {
      uid = "smart-failing";
      title = "SMART health check failing";
      expr = "smartctl_device_smart_status";
      evaluator = {
        type = "lt";
        params = [1];
      };
      summary = "Disk {{ $labels.device }} on {{ $labels.instance }} is failing its SMART health check";
      severity = "critical";
    })
    (mkRule {
      uid = "disk-hot";
      title = "Disk temperature high";
      # SATA drives; NVMe runs hotter and has its own threshold below.
      expr = ''smartctl_device_temperature{temperature_type="current", device!~"nvme.*"} > 50'';
      summary = "Disk {{ $labels.device }} on {{ $labels.instance }} is at {{ $values.A.Value }}°C";
      for = "15m";
    })
    # NVMe drives report no smart_status; health comes from these instead.
    (mkRule {
      uid = "nvme-critical-warning";
      title = "NVMe critical warning";
      expr = "smartctl_device_critical_warning != 0";
      summary = "NVMe {{ $labels.device }} on {{ $labels.instance }} reports critical warning bits {{ $values.A.Value }}";
      severity = "critical";
      for = "1m";
    })
    (mkRule {
      uid = "nvme-media-errors";
      title = "NVMe media errors";
      expr = "increase(smartctl_device_media_errors[1h]) > 0";
      summary = "NVMe {{ $labels.device }} on {{ $labels.instance }} logged new unrecovered media errors in the last hour";
      for = "0s";
    })
    (mkRule {
      uid = "nvme-wear";
      title = "NVMe wear high";
      expr = "smartctl_device_percentage_used > 80";
      summary = "NVMe {{ $labels.device }} on {{ $labels.instance }} has used {{ $values.A.Value }}% of its rated endurance";
      for = "1h";
    })
    (mkRule {
      uid = "nvme-hot";
      title = "NVMe temperature high";
      expr = ''smartctl_device_temperature{temperature_type="current", device=~"nvme.*"} > 70'';
      summary = "NVMe {{ $labels.device }} on {{ $labels.instance }} is at {{ $values.A.Value }}°C";
      for = "15m";
    })
  ];

  # One rule per host so the alert names the silent host. `or vector(0)`
  # keeps the series present when a host sends nothing at all.
  logRules = map (host:
    mkRule {
      uid = "log-ingest-${host}";
      title = "Log ingestion stalled (${host})";
      datasourceUid = loki;
      expr = ''sum(count_over_time({host="${host}"}[30m])) or vector(0)'';
      evaluator = {
        type = "lt";
        params = [1];
      };
      summary = "Loki has received no logs from ${host} in 30m; check alloy.service on ${host}";
      noDataState = "Alerting";
    })
  logHosts;

  # Health of the pipeline itself, from Alloy's and Grafana's own metrics.
  pipelineRules = [
    (mkRule {
      uid = "alloy-dropping-logs";
      title = "Alloy dropping log entries";
      expr = "sum by (instance) (increase(loki_write_dropped_entries_total[15m])) > 0";
      summary = "Alloy on {{ $labels.instance }} dropped {{ printf \"%.0f\" $values.A.Value }} log entries in 15m; Loki is rejecting or unreachable";
      for = "0s";
    })
    (mkRule {
      uid = "grafana-rule-eval-failures";
      title = "Grafana alert rules failing to evaluate";
      # Rules here use execErrState = OK, so a broken query is otherwise
      # silent; this catches it.
      expr = "sum(increase(grafana_alerting_rule_evaluation_failures_total[10m])) > 0";
      summary = "Grafana had {{ printf \"%.0f\" $values.A.Value }} alert rule evaluation failures in 10m; check Alerting > Alert rules for errors";
      for = "10m";
    })
  ];

  # The only rules that alert on query errors: one per datasource, so an
  # outage produces one accurately named alert instead of one per rule.
  datasourceRules = [
    (mkRule {
      uid = "prometheus-empty";
      title = "Prometheus unreachable or empty";
      expr = "count(up)";
      evaluator = {
        type = "lt";
        params = [1];
      };
      summary = "Prometheus on glyph is unreachable or has no up series; other Prometheus-based alerts can't fire";
      noDataState = "Alerting";
      execErrState = "Alerting";
      severity = "critical";
    })
    (mkRule {
      uid = "loki-unreachable";
      title = "Loki unreachable or empty";
      datasourceUid = loki;
      expr = ''sum(count_over_time({host=~".+"}[10m])) or vector(0)'';
      evaluator = {
        type = "lt";
        params = [1];
      };
      summary = "Loki on glyph is unreachable or has received no logs from any host in 10m; log-based alerts can't fire";
      noDataState = "Alerting";
      execErrState = "Alerting";
      severity = "critical";
    })
  ];

  # Built from nginx JSON access logs; see services/web/default.nix.
  webRules = [
    (mkRule {
      uid = "nginx-5xx";
      title = "nginx 5xx responses";
      datasourceUid = loki;
      expr = ''sum by (vhost) (count_over_time({host="spore", app="nginx_access"} | json vhost, status | status >= 500 [10m]))'';
      evaluator = {
        type = "gt";
        params = [10];
      };
      summary = "{{ $labels.vhost }} returned {{ $values.A.Value }} 5xx responses in 10m";
    })
  ];

  # MCPJungle counts a call as an error when it can't reach or talk to the
  # upstream server (unregistered, auth failure, connection error), not when
  # a tool returns an error result.
  mcpRules = [
    (mkRule {
      uid = "mcp-tool-call-errors";
      title = "MCP tool calls failing";
      # The OTel unit "1" makes the exporter name the counter *_ratio_total.
      expr = ''sum by (mcp_server_name) (increase(mcpjungle_tool_calls_ratio_total{outcome="error"}[30m]))'';
      evaluator = {
        type = "gt";
        params = [2];
      };
      summary = "{{ $labels.mcp_server_name }} failed {{ printf \"%.0f\" $values.A.Value }} tool calls through MCPJungle in 30m; check {unit=\"mcpjungle.service\"} and {unit=\"mcpjungle-register.service\"} in Loki";
      for = "0s";
    })
  ];

  vaultRules = [
    (mkRule {
      uid = "obsidian-sync-stuck";
      title = "Obsidian Sync stuck";
      # One restart by the watchdog is routine; a second within 30m means
      # restarting didn't get ob syncing again
      datasourceUid = loki;
      expr = ''sum(count_over_time({host="glyph", unit="obsidian-sync-watchdog.service"} |= "restarting" [30m]))'';
      evaluator = {
        type = "gt";
        params = [1];
      };
      summary = "obsidian-sync-watchdog restarted obsidian-sync {{ printf \"%.0f\" $values.A.Value }} times in 30m and it still isn't syncing; check {unit=\"obsidian-sync.service\"} in Loki";
      for = "0s";
    })
  ];

  mkGroup = name: rules: {
    orgId = 1;
    inherit name rules;
    folder = "Alerts";
    interval = "1m";
  };
in {
  services.grafana.provision.alerting.rules.settings = {
    apiVersion = 1;
    groups = [
      (mkGroup "hosts" systemRules)
      (mkGroup "storage" storageRules)
      (mkGroup "telemetry" (logRules ++ datasourceRules ++ pipelineRules))
      (mkGroup "web" webRules)
      (mkGroup "mcp" mcpRules)
      (mkGroup "vault" vaultRules)
    ];
  };
}
