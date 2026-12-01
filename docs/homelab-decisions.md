# ⚖️ Homelab Decisions

This document records major architectural, operational, and strategic decisions made throughout the lifecycle of the homelab.

The goal is to document **why** decisions were made, so future changes can be evaluated against past reasoning. Each decision is a single row — the **Why** column carries the reasoning that matters.

> [!NOTE]
> This log is intentionally lightweight so it stays current. If a single decision ever needs deeper explanation, it can graduate to its own file in `docs/decisions/` and be linked from the table.

## Decision Log

| Date | Decision | Why | Status |
|------|----------|-----|--------|
| 2026-06-13 | GitHub as documentation source of truth | Ends Obsidian/GitHub duplication and drift; adds version control, review via Git history, and a public portfolio. Trade-off: less convenient for quick note-taking. | Active |
| 2026-07-30 | OPNsense as primary firewall; Cisco switch stays Layer 2 | Routing and its rules must live on the same device — splitting them risks silent drops and policy gaps. OPNsense gives stateful rules, logging, and IDS/IPS in one control point; switch ACLs are stateless and weaker. Inter-VLAN volume at homelab scale doesn't need the switch's hardware routing. | Active |
| 2026-07-30 | Prioritize security, identity, and cloud over deep networking | Aligns with long-term, remote-friendly career goals. Each state (security → identity → cloud) builds the model the next reuses. The Cisco switch is foundational infrastructure, not the focus. Full breakdown in `docs/homelab-direction.md`. | Active |
| 2026-07-30 | Secrets: Bitwarden now, Vaultwarden as goal | Self-hosted secrets align with the lab's ownership model, but migration is gated behind research (secure export, hardening, backup/recovery, lockout risk). A misconfigured self-hosted secrets store is a serious risk, so this stays planned until vetted. | Proposed |
| 2026-07-30 | Simplify this decision log to a single-table format | The full multi-section ADR format was more than could realistically be maintained by hand — a current, honest log beats an elaborate, stale one. | Active |
| 2026-11-24 | Reject the Mac mini as the firewall platform; use dedicated hardware | OPNsense on the 2014 Mac mini had inconsistent WAN connectivity with no confirmed root cause. The firewall is a single point of failure, so it needs stable hardware with supported Intel network controllers and no external adapters. Details in [`opnsense-mac-mini-validation.md`](../projects/network-security/opnsense-mac-mini-validation.md). | Active |
| 2026-11-24 | Run the NUT UPS server natively on the standalone Mac mini | The UPS signals one machine over USB, and that machine has to stay up longest and shut itself down last. A low-power host outside the Proxmox cluster fits; a VM on a cluster node goes down with the node. NUT runs natively, not in Docker, because it must shut down its own host and trigger the UPS outlet power-cycle at the end of shutdown, and power protection shouldn't depend on Docker. Details in the [UPS Power Protection Plan](../projects/backup-disaster-recovery/TODO-ups-power-protection-plan.md). | Active |
| 2026-11-24 | One commit timer on the NUT server instead of per-client timers | A single 5-minute timer on the server forces every client to shut down at once, then the UPS power-cycles its outlets so all machines restart. One timer to maintain, no Wake-on-LAN, and no machine left half shut down if power returns mid-sequence. | Active |
| 2026-11-25 | One Discord webhook per alert source | Uptime Kuma, NUT, Proxmox and the Synology each post through their own webhook into the same alerts channel, so every message shows its source and one webhook can be revoked without touching the others. Proxmox keeps full detail in email; Discord gets short warnings and errors. | Superseded by 2026-12-01 (own channel per source) |
| 2026-11-26 | Proxmox Backup Server on a dedicated OptiPlex, outside the cluster | A fourth node adds no quorum tolerance, and a backup server shouldn't be part of the cluster it protects. One 8 TB datastore plus a second 8 TB drive rotated offsite replaces the old Xeon/ZFS plan, which cost too much power and space. Redundancy comes from the offline copy, not a mirror in the box. | Active |
| 2026-11-28 | Run WireGuard in a dedicated LXC container: off-site permanently, in the lab until OPNsense | The off-site router's OpenVPN capped transfers at about 11 Mbps and answered external scans. WireGuard in a container doubled throughput, stays silent to scans, and keeps the only internet-facing service separate from the hypervisor. In the lab it's interim: it uses NAT, so a firewall can't apply per-client rules, and WireGuard moves to OPNsense once that's deployed. Details in [WireGuard in an LXC Container](../projects/network-security/05-wireguard-lxc-server.md). | Active |
| 2026-11-29 | Set the UPS on delay to `0` | On the CyberPower UPS a nonzero `ondelay` turns the outlets back on that many seconds after the shutdown command, even on battery, which restarted the lab mid-outage and would have repeated the shutdown until the battery ran out. With `0` the outlets stay off until wall power returns. Found and fixed in the full-sequence test. | Active |
| 2026-11-30 | Local vzdump backups on every node, nightly and weekly in separate storages | Gives a fast restore before PBS is in place. Proxmox prunes per VM per storage, so each job gets its own storage or they'd delete each other's backups. Weekly stop-mode runs are split across Saturday and Sunday so one DC and one AdGuard stay up. | Active |
| 2026-12-01 | Place workloads by type: Docker in VMs for application stacks, LXC for single-purpose services | Application stacks with several containers stay in Docker on Debian VMs, managed with Compose and Portainer, so the VM remains the unit of migration and backup. Small one-off Linux services (WireGuard, UrBackup, a Samba share) run in their own unprivileged LXC container from a Debian template: separate from each other, lighter than a VM, and easy to rebuild. Windows and anything needing its own kernel or a passed-through device stays a full VM. Rules in the [VM and LXC Deployment Standard](./standards/vm-deployment-standard.md). | Active |
| 2026-12-01 | One Discord channel per alert source | Each source now posts to its own channel instead of a shared one: `#uptime-kuma-01-alerts`, `#uptime-kuma-02-alerts`, `#nut-ups-alerts`, `#proxmox-alerts` and `#synology-alerts`. A burst from one source, such as a node outage, doesn't bury alerts from the others, and each channel can be muted or reviewed on its own. Each source keeps its own webhook, so one can still be revoked without touching the rest. `#pc-monitor-scripts` is a test channel for scripts in development; a script that becomes permanent gets its own channel. Proxmox still keeps full detail in email. | Active |

## Status Key

- **Active** — decided and in effect (built or being built).
- **Proposed** — decided in principle, not yet implemented (often pending research).
- **Superseded** — replaced by a later decision (link to the newer row).

## Decision Template

For a decision that graduates to its own file, see:
- `templates/homelab-decision-template.md`
