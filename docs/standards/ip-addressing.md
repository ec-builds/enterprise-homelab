# Placeholder IP Addressing

**Status: 🟢 Operational**

## Overview

This page lists the example IP addresses used across the public EC-Builds documentation. Every address in the docs comes from this page, so a host has the same address in every guide and no example matches the live network.

Names, domains and other sanitization rules are in [Naming Conventions](./naming-conventions.md).

## Subnets

Documentation uses a fixed placeholder scheme in `10.0.0.0/8`:

| Placeholder | Use |
|---|---|
| `10.0.0.0/24` | Primary LAN |
| `10.0.<VLAN ID>.0/24` | Additional VLANs, for example `10.0.20.0/24` for VLAN 20 |
| `10.0.20.0/24` | Household network (trusted clients) |
| `10.0.100.0/24` | WireGuard VPN tunnel (not a VLAN) |

## Address Blocks

Each role gets a block of ten on the primary LAN. A new host takes the next free address in its role's block.

| Block | Role |
|---|---|
| `.1`–`.9` | Gateway and network devices |
| `.10`–`.19` | Identity |
| `.20`–`.29` | Hypervisors and backup |
| `.30`–`.39` | LXC containers |
| `.40`–`.49` | Storage |
| `.50`–`.59` | Network services and generic examples |
| `.60`–`.69` | Docker application hosts |
| `.70`–`.79` | Monitoring |
| `.80`–`.89` | Media |
| `.90`–`.99` | Home and other applications |
| `.100`–`.199` | DHCP range |
| `.200`–`.254` | Reserved |

## Assigned Addresses

Every `10.0.0.x` address used in the docs is listed here. The [placeholder IP check](../../scripts/ci/check-placeholder-ips.py) fails the build when a doc uses an address that isn't, or shows a host at an address other than its own.

| Address | Host or use |
|---|---|
| `.1` | Default gateway |
| `.5` | `switch-lab-01` |
| `.10` | `dc-lab-01` |
| `.11` | `dc-lab-02` |
| `.20` | `prox-lab-01` |
| `.21` | `prox-lab-02` |
| `.22` | `prox-lab-03` |
| `.29` | Former management address in the Proxmox re-addressing example |
| `.30` | LXC template example |
| `.31` | `urbackup-lab-01` |
| `.32` | `wireguard-lab-01` |
| `.50` | Generic Debian host in Linux reference examples |
| `.53` | `adguard-lab-01` |
| `.54` | `adguard-lab-02` |
| `.60` | `docker-lab-01` |
| `.70` | `monitor-lab-01` |
| `.71` | `monitor-lab-02` |
| `.80` | `media-lab-01` |
| `.90` | Home Assistant |
| `.100`–`.199` | DHCP pool |
| `.200`–`.254` | Reserved; used for the former DHCP range in archived migration docs |

## Rules

- Never publish live addresses, even partially. The gateway and domain controllers use conventional example addresses (`.1`, `.10`, `.11`). Every other placeholder is assigned from the Assigned Addresses table and is unrelated to the host's live address.
- One address per host. Add a new host to Assigned Addresses, at the next free address in its role's block, before using it in a doc.
- The placeholder scheme must not overlap the live network. If the live addressing changes to overlap it, change the placeholder scheme.
- Replace public, WAN, and VPN endpoint addresses with `<public-ip>`.

## Related Documentation

- [Naming Conventions](./naming-conventions.md)
- [Networking Standard](./networking-standard.md)
- [IP Addressing Plan](../../projects/network-infrastructure/01-ip-addressing-plan.md)
- [Placeholder IP check](../../scripts/ci/check-placeholder-ips.py)
