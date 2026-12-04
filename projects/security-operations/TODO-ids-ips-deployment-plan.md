# Intrusion Detection & Prevention System (IDS/IPS) Deployment Plan

**Status: ⚪ Planned**  
**Type:** Implementation plan  
**Lab:** Security Operations

## Overview

Deploy Suricata to provide network intrusion detection and prevention across the homelab.

Detection comes first, as a dedicated passive sensor that watches a copy of the network's traffic. Prevention follows later, inline on the OPNsense firewall, once the firewall hardware is in place and detection rules have been tuned.

## Architecture

### Phase 1: Passive Sensor (IDS)

Suricata runs in detection-only mode on `monitor-lab-02`, a standalone host outside the Proxmox cluster. The switch copies the router uplink's traffic to the host's dedicated sensor interface through a SPAN session.

```text
Router ──── Gi0/1 (SPAN source) ──── switch-lab-01 ──── lab hosts
                                          │
                                          │ copy of uplink traffic
                                          ▼
                                   Gi0/7 (SPAN destination)
                                          │
                                          ▼
                       monitor-lab-02 sensor interface (no IP)
                                          │
                                          ▼
                          Suricata (IDS) ──► Alloy ──► Loki ──► Grafana
```

- **Passive:** the sensor sees a copy of the traffic and can't slow or block it. If Suricata stops or falls behind, the network is unaffected.
- **Scope:** everything crossing the router uplink, meaning internet traffic in both directions and traffic between Wi-Fi clients and lab hosts. Traffic between two hosts on the switch doesn't cross the uplink and isn't seen until VLAN segmentation routes it through the firewall.
- **Shared host:** `monitor-lab-02` also runs the NUT UPS server and the secondary Uptime Kuma. Suricata runs with a memory cap and lower CPU priority so those services keep priority.

The switch and sensor interface setup is in [Cisco IOS SPAN Port Mirroring](../../docs/reference/cisco/cisco-span-port-mirroring.md).

### Phase 2: Inline Prevention (IPS)

Blocking requires Suricata to sit in the traffic path, which a passive sensor can't do. IPS is planned on OPNsense once it is the gateway, on hardware with enough memory headroom: 8 GB minimum, 16 GB preferred (see [Firewall Hardware](../network-security/TODO-opnsense-deployment-plan.md#firewall-hardware)). The passive sensor can stay in place alongside it.

## Sensor Baseline

Resource use on `monitor-lab-02`, recorded before Suricata and at intervals after, so its cost is measured rather than assumed.

| Metric | Post-reboot, before Suricata (2026-12-03) | Few days after deployment | Weeks after deployment |
|---|---|---|---|
| Uptime at reading | 18 minutes | | |
| Memory used / total (`free`) | 645 MiB / 3.7 GiB | | |
| Memory available (`free`) | 3.1 GiB | | |
| Buffers and cache | 528 MiB | | |
| Swap used | 0 | | |
| Load average (1 / 5 / 15 min) | 0.00 / 0.00 / 0.02 | | |
| CPU idle (`vmstat`, 5 × 5 s) | 99–100% | | |
| Largest processes | Uptime Kuma 175 MB, Docker about 100 MB | | |
| Suricata memory vs. cap | — | | |
| Suricata kernel drops | — | | |
| Log growth per day | — | | |
| Alerts per day | — | | |

Take every reading with the same commands below. Tools count "used" memory differently: at the same time, htop reported 427 MB where `free` reported 645 MiB, so mixing them makes a change look bigger or smaller than it is. `available` is the best single figure for headroom.

The post-reboot reading is a floor: memory use normally rises as services settle, so comparisons against it overstate Suricata's cost slightly.

How each figure is taken:

```bash
free -h
uptime
vmstat 5 5
systemctl status suricata
sudo tail -n 40 /var/log/suricata/stats.log | grep -E 'capture.kernel_(packets|drops)'
sudo du -sh /var/log/suricata
```

Kernel drops are the main capacity measure: they should stay well under 1% of `capture.kernel_packets`. Rising drops mean the sensor can't keep up.

## Planned Work

### Step 1 — Intrusion Detection (IDS)

1. ✅ Choose the deployment architecture: a dedicated passive sensor on `monitor-lab-02` now, with IPS on OPNsense later.
2. ✅ Configure a SPAN session copying the router uplink to the sensor port, and set up the sensor interface (up, promiscuous, no IP, persistent across reboots).
3. ✅ Record the pre-Suricata resource baseline.
4. Install Suricata in IDS mode on the sensor interface, with a reduced rule set, a systemd memory cap and lower CPU priority.
5. Forward `eve.json` alerts through Alloy to Loki, and build a Grafana view of alerts.
6. Validate detection with a safe test alert, then record the few-days and weeks-later baselines.
7. Tune rules to reduce false positives, and document investigation procedures and actionable alerts.

### Step 2 — Intrusion Prevention (IPS)

1. Confirm the OPNsense hardware has sufficient memory headroom and throughput for inline inspection; if not, defer this step until it does.
2. Evaluate IDS findings and tune rules to minimize false positives.
3. Configure Suricata for inline intrusion prevention on supported OPNsense interfaces.
4. Enable blocking for selected, validated detection rules.
5. Test threat prevention and confirm legitimate traffic remains unaffected.
6. Establish procedures for reviewing blocked traffic, managing exceptions, and reverting problematic rules.
7. Monitor IPS effectiveness and adjust policies as needed.

## Dependencies / Decisions

- Switch SPAN session and sensor interface (in place)
- Memory headroom on `monitor-lab-02` for Suricata alongside NUT and Uptime Kuma
- Existing Loki/Grafana logging and monitoring infrastructure
- IDS rule sources and update strategy
- For IPS: OPNsense deployed as the gateway on hardware that has passed its acceptance criteria, VLAN segmentation and firewall policies, and interface support for inline inspection (including netmap where applicable)

## Validation / Completion Criteria

### IDS

- [x] The sensor interface receives mirrored traffic from the router uplink.
- [ ] Suricata monitors the sensor interface in detection-only mode.
- [ ] A controlled test generates an alert.
- [ ] Alerts include source, destination, timestamp, and rule context.
- [ ] Security events are accessible through the monitoring stack.
- [ ] Kernel drops stay under 1% of captured packets.
- [ ] Sensor memory, CPU and drops are recorded against the pre-Suricata baseline at a few days and after several weeks.
- [ ] NUT and the secondary Uptime Kuma keep running normally with Suricata active.
- [ ] Detection rules and false-positive tuning are documented.

### IPS

- [ ] Suricata operates in inline prevention mode.
- [ ] Selected malicious traffic is successfully blocked during controlled testing.
- [ ] Legitimate network traffic remains operational.
- [ ] Blocking events are logged and available for investigation.
- [ ] Rule exceptions and rollback procedures are documented.

## Rollback / Recovery

- **Sensor:** stopping Suricata has no effect on network traffic. If it affects NUT or Uptime Kuma on `monitor-lab-02`, stop and disable it, then lower its memory cap or rule set before restarting.
- **SPAN:** `no monitor session 1` on the switch returns the sensor port to a normal port.
- **IPS:** keep the IDS detection-only configuration as the fallback. If IPS blocks legitimate traffic, disable inline blocking and restore the last validated rule set.

## Implementation Notes

**Implementation sequence:** SPAN and sensor interface → resource baseline → Suricata IDS on the sensor → monitoring integration → rule tuning → follow-up baselines → OPNsense deployment → capacity review → IPS on OPNsense → prevention validation.

Do not mark the project complete until both detection and prevention have been tested and documented. If IPS is deferred for hardware, record that decision and the measured resource figures that led to it.
