# Scripts

Scripts used to build, check and run the lab. Each script has a header with what it does, setup and usage.

## Folders

| Folder | What's in it |
|---|---|
| [`debian/`](./debian/) | Scripts for Debian hosts and VMs, including Proxmox VE hosts (Proxmox is built on Debian): quick and full health checks, baseline checks and hardware inventory |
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

If you move or rename a script, update the `curl` line in its header's Setup so it points to the new path.

### Script Header

Every script opens with a short comment block that answers: what it does, what it changes, and how to run it. A few lines per section is enough. [`debian-hardware-inventory.sh`](./debian/debian-hardware-inventory.sh) is the model.

Every section is required, in this order. When a section has nothing to say, write the default rather than leaving it out, so a missing section never has to be guessed at.

| Section | What to write | If there's nothing to say |
|---|---|---|
| Overview | What it does and where it runs, in a few sentences | |
| `STATUS:` | Where it was tested, with the month, such as `(2026-12)`, or `UNTESTED` | |
| `Requires:` | Packages, root or admin rights, modules | |
| `OUTPUT:` | What in the output is sensitive (real hostnames, IPs, serials, keys) and where to keep it | `no real details` |
| `NOTE:` | Anything it installs, changes or deletes, any prompts, and any gotchas | `none` |
| Setup | Step-by-step commands to copy it to the machine and make it runnable | |
| Usage | The commands to run it, one per line, each with a short comment | |

Labels for one-line flags are uppercase (`STATUS`, `OUTPUT`, `NOTE`); labels for blocks are title case (`Requires`, `Setup`, `Usage`).

The `ci/` checks are the exception: GitHub Actions runs them, not a person, so they only need the overview, in the Python docstring.

#### Bash

```bash
#!/usr/bin/env bash

# ============================================================
# <Title>
# ============================================================
#
# <What it does and where it runs, in a few sentences.>
#
# STATUS: <tested on ... (YYYY-MM) | UNTESTED>
#
# Requires: <root (sudo), packages>
#
# OUTPUT: <no real details | what's sensitive and where to keep it>
#
# NOTE: <none | what it installs, changes or deletes; prompts; gotchas>
#
# Setup (run once on the host):
#   Copy the script to the host, for example from the public repo:
#     curl -fsSLO https://raw.githubusercontent.com/ec-builds/enterprise-homelab/main/scripts/<folder>/<script>.sh
#   or from your workstation:
#     scp <script>.sh <user>@<host>:~/scripts/
#
#   Make it executable:
#     chmod +x <script>.sh
#
# Usage:
#   sudo ./<script>.sh              # <what this does>
#   sudo ./<script>.sh --option     # <what this does>
# ============================================================
```

#### PowerShell

PowerShell scripts use PowerShell's own header format, comment-based help, so `Get-Help .\<script>.ps1` (with `-Examples` or `-Full`) shows it without opening the file. The same sections map onto its keywords:

| Section | Keyword |
|---|---|
| Overview | `.SYNOPSIS` (one line) and `.DESCRIPTION` |
| Usage | `.EXAMPLE`, one per command, with a line explaining it |
| Options | `.PARAMETER`, one per option |
| `STATUS`, `Requires`, `OUTPUT`, `NOTE`, Setup | Inside `.NOTES`, with the same labels |

```powershell
<#
.SYNOPSIS
    <What it does, in one line.>

.DESCRIPTION
    <What it does and where it runs, in a few sentences.>

.PARAMETER <Name>
    <What this option does.>

.EXAMPLE
    .\<script>.ps1 -WhatIf
    <What this does.>

.EXAMPLE
    .\<script>.ps1
    <What this does.>

.NOTES
    STATUS:   <tested on ... (YYYY-MM) | UNTESTED>
    Requires: <modules, admin rights>
    OUTPUT:   <no real details | what's sensitive and where to keep it>
    NOTE:     <none | what it installs, changes or deletes; prompts; gotchas>
    Setup:    <copy to the machine, then: Unblock-File .\<script>.ps1>
#>
```

## Sanitization

Scripts are public and use no real hostnames, addresses, keys or passwords; settings come from local files kept out of Git. Some scripts print real details when run (the hardware inventory shows serial numbers and IPs, for example). Keep that output on the host, in Proxmox Notes or in a private folder, never in this repository.
