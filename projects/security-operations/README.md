# 🛡️ Security Operations Lab

**Status: ⚪ Planned**

<img src="./diagrams/sec-ops-banner.png" alt="Security Operations Lab Banner" width="1000">

## Overview

The *detect and respond* side of homelab security: network intrusion detection, centralized logging, SIEM deployment, detection engineering, investigation, and incident response.

> [!NOTE]
> Preventive controls such as firewalls, segmentation, access controls, and system hardening are documented in the [Network Security Lab](../network-security/). This project focuses on **visibility, detection, and response**.

## Objectives

- Deploy network intrusion detection, then graduate to inline prevention once rules are tuned
- Implement security baselines (OPNsense, windows server, windows group policy, etc.) - [Windows Security Baselines](https://learn.microsoft.com/en-us/windows/security/operating-system-security/device-management/windows-security-configuration-framework/windows-security-baselines), [Microsoft Security Compliance Toolkit 1.0](https://learn.microsoft.com/en-us/windows/security/operating-system-security/device-management/windows-security-configuration-framework/security-compliance-toolkit-10)
- Centralize security-relevant logs across the homelab
- Collect Windows events and Linux security logs
- Deploy and operate a SIEM
- Build and tune detections for realistic security events
- Generate controlled test activity and document detection → triage → response
- Explore Microsoft Sentinel as a cloud-native SIEM

## Planned Deployments

| Plan | Scope | Blocked by |
|---|---|---|
| [Wazuh SIEM Deployment](./TODO-wazuh-siem-deployment-plan.md) | Wazuh on a dedicated VM: Windows, AD, Sysmon and Linux log collection, authentication detections | Proxmox capacity for the VM; not blocked by OPNsense |
| [IDS/IPS Deployment](./TODO-ids-ips-deployment-plan.md) | Suricata IDS on a passive sensor fed by a switch SPAN port now; inline prevention on OPNsense after tuning | Detection: not blocked (SPAN and sensor interface in place). Prevention: [OPNsense](../network-security/TODO-opnsense-deployment-plan.md), [VLANs](../network-security/TODO-vlan-implementation-plan.md) |

## Technologies

| Technology | Planned Role |
|---|---|
| **Suricata** | Network IDS on a passive sensor now, IPS on OPNsense later; alerts shipped to the monitoring stack |
| **Wazuh** | SIEM/XDR, log analysis, alerting, and dashboards |
| **Sysmon / Windows Event Logs** | Windows endpoint and Active Directory telemetry |
| **auditd / syslog** | Linux security and system telemetry |
| **Loki / Grafana** | Existing log pipeline; first home for Suricata and firewall events |
| **Microsoft Sentinel** | Cloud-native SIEM and KQL-based detection |
| **Atomic Red Team** | Controlled security testing and detection validation |

## Key Tasks

- [ ] Deploy Suricata in detection-only mode and ship alerts to Loki/Grafana
- [ ] Tune IDS rules, then enable inline prevention for validated rules
- [ ] Deploy Wazuh on a dedicated VM
- [ ] Collect logs from Linux hosts and the [AD lab](../active-directory-lab/)
- [ ] Deploy Sysmon on Windows endpoints with a tuned configuration
- [ ] Build an authentication monitoring dashboard
- [ ] Simulate failed-logon activity and tune detection rules
- [ ] Simulate a port scan and document detection and triage
- [ ] Write a complete incident report from detection through response
- [ ] Ingest Entra ID sign-in activity into Microsoft Sentinel
- [ ] Write KQL detection queries
- [ ] Document alert tuning and false-positive decisions

## Detection Workflow

```text
Endpoints / Servers / Identity        Network (Suricata)
            │                               │
            ▼                               ▼
       Log Collection  ◄────────────────────┘
            │
            ▼
   Loki / Wazuh / Sentinel
            │
            ▼
         Detection
            │
            ▼
          Triage
            │
            ▼
         Response
            │
            ▼
       Documentation
```

## Folder Structure

```text
security-operations/
├── README.md                          # Project overview
├── TODO-wazuh-siem-deployment-plan.md # Wazuh SIEM plan
├── TODO-ids-ips-deployment-plan.md    # Suricata IDS → IPS plan
└── diagrams/                          # Project images
```

Planned folders, created as implementation produces content:

```text
security-operations/
├── detections/                  # Detection rules and KQL queries
├── incident-reports/            # Documented triage exercises
└── configs/                     # Sanitized logging and agent configurations
```

Build notes and lessons learned are kept as documents in the project folder, and screenshots in `diagrams/`, following the [Documentation Standards](../../docs/standards/documentation-standards.md#project-structure).

## Future Integration

As the lab develops, Security Operations can ingest telemetry from other projects, including:

- Active Directory and Windows endpoints
- Linux servers
- OPNsense firewall and Suricata alerts
- SSH authentication
- Microsoft Entra ID
- Azure resources
- Container workloads

> [!NOTE]
> **Systems generate telemetry → logs are centralized → detections identify suspicious activity → alerts are investigated → response actions are documented.**
