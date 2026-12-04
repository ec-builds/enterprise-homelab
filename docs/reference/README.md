# Reference

Runbooks and command references written while building the homelab. Project docs link here for the
how-to steps, so each project doc can stay focused on what was built and why.

| Category | Docs | Covers |
|---|---|---|
| Proxmox | 15 | Host build, networking, storage, VM and LXC templates, bind mounts, PCI passthrough, migration |
| Debian | 9 | Install, baseline, static IPs, Samba and SMB mounts |
| Microsoft | 8 | Entra ID, Intune, Microsoft Graph |
| Linux | 8 | Users, sudo, systemctl, filesystem, vi/vim, rsync |
| Windows | 8 | Domain controllers, DNS, DHCP failover, domain time sync, robocopy |
| WireGuard | 2 | VPN server in an LXC container, adding and removing peers, port forwarding, speed testing |
| UrBackup | 2 | Server in an LXC container, Windows clients, file and image restores |
| AdGuard | 2 | Native install on Debian, configuration, troubleshooting, upgrades |
| Docker | 9 | Install, concepts, container deployment, monitoring services, Portainer Server and Agent, Homepage, Nginx Proxy Manager |
| Cisco | 6 | Console access, factory reset, SSH, syslog, SPAN port mirroring, command reference |
| Monitoring | 6 | Prometheus, Grafana, node_exporter, SNMP exporter, Uptime Kuma |
| Logs | 4 | rsyslog, log forwarding, logrotate, Loki and Alloy |
| Jellyfin | 1 | Docker install with Intel Quick Sync hardware transcoding |
| NUT | 3 | UPS server, clients, and the outage shutdown sequence and tests |
| Ansible | 1 | Planned NUT client deployment to the Proxmox nodes |
| Suricata | 1 | IDS sensor in Docker on a SPAN port (test deployment, draft) |
| Mac | 4 | Bootable Debian USB, Linux install, hostname, auto power-on under Linux |
| RustDesk, SSH, Ventoy | 3 | Self-hosted remote support, SSH client config, multiboot USB |

Examples use the placeholder names in the [naming conventions](../standards/naming-conventions.md)
and the addresses in [placeholder IP addressing](../standards/ip-addressing.md).
