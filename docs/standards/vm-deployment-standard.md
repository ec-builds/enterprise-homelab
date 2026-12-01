# 🖥️ VM and LXC Deployment Standard

## Purpose

Establish a consistent baseline for virtual machines and LXC containers deployed within the homelab.

This standard defines the expected configuration and validation requirements for persistent VMs and containers. Platform-specific procedures are maintained separately in the reference and project documentation.

## Choosing a VM or an LXC Container

| Workload | Platform |
|---|---|
| Application stacks (several containers, Compose, Portainer) | Docker inside a Debian VM |
| Small single-purpose Linux services (WireGuard, UrBackup, a Samba share) | Unprivileged LXC container |
| Windows, or anything needing its own kernel or a passed-through device | Full VM |

The reasoning is in [Homelab Decisions](../homelab-decisions.md).

## Standard

Virtual machines should:

- Follow established [naming conventions](./naming-conventions.md).
- Use resources appropriate for the workload rather than maximum available capacity.
- Use approved Proxmox storage and network bridges.
- Install and enable the QEMU Guest Agent when supported.
- Use paravirtualized devices such as VirtIO where supported.
- Use templates when a maintained template exists for the operating system.
- Receive a unique hostname and network identity after cloning.
- Be updated and configured with the appropriate operating system baseline before workload deployment.
- Be validated before being considered operational.
- Have significant configuration or deployment decisions documented.

## Resource Allocation

CPU, memory, and storage should be sized according to workload requirements while preserving capacity for other workloads and host operations.

For resource planning guidance, see:

- [Proxmox Resource Allocation](../../projects/virtualization-lab/04-resource-allocation.md)

## Operating System Baselines

Operating system configuration should follow the applicable baseline and deployment references.


## Validation

Before a VM is considered operational, verify:

- VM boots successfully
- Guest agent is functioning
- Network connectivity is available
- Hostname and network identity are unique
- Operating system updates and baseline configuration are complete
- Required services start successfully
- Workload-specific functionality has been tested

## LXC Containers

LXC containers share the Proxmox host's kernel, so they're lighter than VMs but less isolated. These rules keep that trade-off safe.

Containers should:

- Follow established [naming conventions](./naming-conventions.md), the same as VMs.
- Be **unprivileged by default**. A privileged container needs a documented reason in that service's docs.
- Be full clones of the maintained [Debian LXC Template](../reference/proxmox/proxmox-debian-lxc-template.md), with a new CT ID and hostname. Proxmox sets the hostname, network and DNS from the container's settings, so set them in Proxmox, not inside Debian.
- Run one service each.
- Keep the root disk small. Service data that needs more space lives in a host directory bind-mounted into the container. See [LXC Bind Mounts](../reference/proxmox/proxmox-lxc-bind-mounts.md).
- Reach host storage only through bind mounts: no device passthrough, and no SMB or NFS mounts inside the container (unprivileged containers can't mount them). Mount network shares on the host and bind-mount them in.
- Set ownership on the bind-mounted directory only, using the shifted host IDs (container UID `1000` is host UID `101000` by default), never across a whole disk.
- Start at boot when the service must survive a host restart.
- Be included in a scheduled backup job. Bind mount points aren't included in `vzdump` backups, so data on them needs its own backup.

## LXC Validation

Before a container is considered operational, verify:

- `pct config <ctid>` shows `unprivileged: 1`
- Hostname is correct and `/etc/machine-id` is unique
- Network connectivity is available
- Bind-mounted data is readable and writable as the service account, tested from inside the container
- Required services start after a container restart
- The container is in a backup job, and data on bind mounts has its own backup
- Workload-specific functionality has been tested

