# Port Map

## Overview

The physical Ethernet connections and current switch-port configuration. Device names use the lab placeholders from [Naming Conventions](../../docs/standards/naming-conventions.md).

> [!NOTE]
> Every active switch port is on **VLAN 1**. VLAN segmentation is planned but not yet implemented.

## ASUS RT-AX5400

| Port | Connected Device | Status |
|---|---|---|
| WAN | ISP ONT | Active |
| LAN | Cisco switch uplink (`Gi0/1`) | Active |
| Remaining | Available | Available |

## Cisco Catalyst 3560CG

The WS-C3560CG-8PC-S has eight PoE copper ports (`Gi0/1`–`Gi0/8`) and two dual-purpose uplinks (`Gi0/9` and `Gi0/10`, copper or SFP).

| Port | Connected Device | VLAN | Status |
|---|---|---:|---|
| `Gi0/1` | ASUS RT-AX5400 (uplink) | 1 | Active |
| `Gi0/2` | `prox-lab-01` | 1 | Active |
| `Gi0/3` | `prox-lab-02` | 1 | Active |
| `Gi0/4` | `prox-lab-03` | 1 | Active |
| `Gi0/5` | `monitor-lab-02` (management) | 1 | Active |
| `Gi0/6` | `pbs-lab-01` | 1 | Active |
| `Gi0/7` | `monitor-lab-02` (IDS sensor interface, no IP) | 1 | Active; SPAN destination planned |
| `Gi0/8` | Synology NAS (`nas-lab`) | 1 | Active |
| `Gi0/9` | Printer | 1 | Active |
| `Gi0/10` | — | — | Available |

`monitor-lab-02` has two connections: `Gi0/5` carries its normal traffic (NUT and the secondary Uptime Kuma), and `Gi0/7` is reserved for the IDS sensor. Once SPAN is configured, `Gi0/7` receives a copy of the router uplink's traffic and stops passing normal traffic.

## Current Physical Layout

```text
Internet
    │
ISP ONT
    │
ASUS RT-AX5400
    │
    ├── Wireless Clients
    ├── Guest / IoT Wireless
    └── Cisco Catalyst 3560CG (Gi0/1)
            │
            └── VLAN 1
                 ├── Gi0/2–Gi0/4  prox-lab-01, prox-lab-02, prox-lab-03
                 ├── Gi0/5        monitor-lab-02 (management)
                 ├── Gi0/6        pbs-lab-01
                 ├── Gi0/7        monitor-lab-02 (IDS sensor)
                 ├── Gi0/8        nas-lab
                 └── Gi0/9        Printer
```

VLAN 1 currently provides connectivity only, with no segmentation between device types.

## Current Network Roles

| Device | Role |
|---|---|
| ISP ONT | ISP handoff |
| ASUS RT-AX5400 | Gateway, routing, firewall, NAT, wireless and WireGuard |
| Cisco Catalyst 3560CG | Layer 2 Ethernet connectivity |
| `prox-lab-01`–`prox-lab-03` | Proxmox VE cluster nodes |
| `pbs-lab-01` | Proxmox Backup Server |
| `monitor-lab-02` | NUT UPS server, secondary Uptime Kuma, planned IDS sensor |
| `nas-lab` | Network storage and backups |
| Printer | Network peripheral |
| Wireless Clients | Trusted wireless endpoints |
| Guest / IoT Devices | Isolated wireless devices |

## Cabling Guidelines

- Core infrastructure is wired, through the Cisco switch.
- Wi-Fi is mainly for mobile, guest and IoT devices.
- Switch ports are labeled with the connected device.
- Port and VLAN assignments will be updated when segmentation is implemented.

## Planned VLAN Segmentation

Devices will move off VLAN 1 into zones by function and trust level, with OPNsense controlling traffic between them:

```text
Internet
    │
ASUS RT-AX5400
    │
OPNsense
    │ 802.1Q trunk
Cisco Managed Switch
    │
    ├── Management VLAN
    ├── Server VLAN
    ├── Trusted VLAN
    ├── IoT VLAN
    └── Guest VLAN
```

Proposed VLAN IDs are in the [VLAN Implementation](../network-security/TODO-vlan-implementation-plan.md) plan. Final port assignments, trunk configuration and firewall rules will be documented after implementation.
