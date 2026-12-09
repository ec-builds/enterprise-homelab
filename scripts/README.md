# Scripts

Scripts used to build, check and run the lab. Each script has a header with what it does, setup and usage.

## Folders

| Folder | What's in it |
|---|---|
| [`debian/`](./debian/) | Scripts for Debian hosts and VMs, including Proxmox VE hosts (Proxmox is built on Debian): install validation, baseline checks and hardware inventory |
| [`cisco/`](./cisco/) | Scripts for Cisco IOS devices. They run on a Linux host and connect to the device over SSH, with systemd units where they run on a schedule |
| [`ci/`](./ci/) | Repository checks run by GitHub Actions on every push, not admin scripts |

Folders added when the first script needs one:

| Folder | For |
|---|---|
| `proxmox/` | Scripts that need Proxmox itself (`qm`, `pct`, `pvesh`) rather than plain Debian: VM inventory, backup checks, template builds |
| `windows/` | PowerShell for Windows. Prefixes separate the roles: `windows-server-` for server roles (AD, DNS, DHCP, Group Policy), `windows-client-` for endpoints (including scripts deployed through Intune), and `windows-` for scripts that work on both |
| `graph/` | Microsoft Graph PowerShell for cloud administration: Entra ID users and groups, Intune devices and compliance |

Configuration as code isn't kept here. Ansible playbooks, Terraform or Bicep definitions and Kubernetes manifests get their own top-level folders when they're added, because tools apply them rather than people running them.

## Naming

Names follow `<platform>-<what-it-does>.<ext>`, with the platform matching the folder, for example `debian/debian-hardware-inventory.sh` or `cisco/cisco-config-backup.sh`. The prefix keeps a script's purpose clear after it's copied to a host, away from its folder. The `ci/` checks use a `check-` prefix instead.

A script goes in the folder for the most specific platform it needs. A script that runs on any Debian system, Proxmox hosts included, goes in `debian/`; one that calls Proxmox commands goes in `proxmox/`.

## Adding a Script

1. Put it in the folder for the platform it needs, with the matching prefix.
2. Start it with a header comment (below), so it can be understood at a glance without reading the code.
3. Link to it from the project or reference doc where it's used.

### Script Header

Every script opens with a short comment block that answers: what is this, is it safe to run, and how do I use it. A few lines per section is enough. [`debian-hardware-inventory.sh`](./debian/debian-hardware-inventory.sh) is the model.

| Section | What to write |
|---|---|
| Title and purpose | One or two sentences on what it does and where it runs |
| Status | Tested where, or untested, so it's clear how far to trust it |
| Changes made | Anything it installs, writes or changes, or "read-only" if nothing. Say if it asks first |
| Sensitive output | Whether its output holds real hostnames, IPs, serials or keys, and where to keep it |
| Requirements | Packages, permissions (root, admin) or modules it needs |
| Setup | How to get it onto the machine and make it runnable |
| Usage | The commands to run it, with each option on its own line |

Template for a Bash script (PowerShell uses the same sections in a `<# ... #>` block; Python in the module docstring):

```bash
#!/usr/bin/env bash

# ============================================================
# <Title>
# ============================================================
#
# <What it does and where it runs, in one or two sentences.>
#
# STATUS: <tested on ... | UNTESTED>
#
# CHANGES: <read-only | what it installs or changes; asks first?>
#
# OUTPUT: <safe to share | contains real hostnames/IPs/serials; keep private>
#
# Requires: <packages, root/admin, modules>
#
# Setup:
#   <copy to the host, make executable>
#
# Usage:
#   <command>              # <what this does>
#   <command --option>     # <what this does>
# ============================================================
```

## Sanitization

Scripts are public and use no real hostnames, addresses, keys or passwords; settings come from local files kept out of Git. Some scripts print real details when run (the hardware inventory shows serial numbers and IPs, for example). Keep that output on the host, in Proxmox Notes or in a private folder, never in this repository.
