# Scripts

Scripts used to build, check and run the lab. Each one has a header with setup and usage instructions.

## Index

| Script | What it does | Runs on | Status |
|---|---|---|---|
| [debian-initial-validation.sh](./debian/debian-initial-validation.sh) | Validates a fresh Debian install before roles, services or applications are added | Debian hosts and VMs | 🟢 Operational |
| [debian-baseline-check.sh](./debian/debian-baseline-check.sh) | Checks the standard Debian baseline, with optional VM template readiness checks | Debian hosts and VMs | 🟢 Operational |
| [debian-hardware-inventory.sh](./debian/debian-hardware-inventory.sh) | Reports system, CPU, memory slots, disks and filesystems, as text or as Markdown for a Proxmox node's Notes | Debian and Proxmox VE hosts | 🟢 Operational |
| [switch-config-backup.sh](./network/switch-config-backup.sh) (with `.service` and `.timer`) | Backs up the Cisco switch's running configuration over SSH on a schedule | Backup host | ⚪ Untested, not yet deployed |
| [check-reference-index.py](./ci/check-reference-index.py) | Keeps the reference library index in step with the guides | GitHub Actions | 🟢 Operational |
| [check-placeholder-ips.py](./ci/check-placeholder-ips.py) | Fails the build if a public doc uses an address outside the placeholder scheme | GitHub Actions | 🟢 Operational |

## Layout

Scripts are grouped by the platform they need, and each name starts with that platform, so a script copied to a host still says what it's for.

| Folder | Prefix | For |
|---|---|---|
| `debian/` | `debian-` | Anything that works on plain Debian, including Proxmox VE hosts (Proxmox is built on Debian) |
| `proxmox/` | `proxmox-` | Scripts that need Proxmox itself (`qm`, `pct`, `pvesh`); none yet |
| `windows/` | `windows-` | PowerShell for Windows and Microsoft 365; none yet |
| `network/` | | Network device scripts, kept with their systemd units |
| `ci/` | `check-` | Repository checks run by GitHub Actions, not admin scripts |

Names follow `<platform>-<what-it-does>.<ext>`, for example `debian-hardware-inventory.sh`. The prefix names the most specific platform a script needs.

## Adding a Script

1. Put it in the folder for the platform it needs, with the matching prefix.
2. Give it a header like the existing scripts: what it does, status, setup, usage.
3. Add a row to the index above.
4. Link to it from the project or reference doc where it's used.

## Sanitization

Scripts are public and use no real hostnames, addresses, keys or passwords; settings come from local files kept out of Git. Some scripts print real details when run (the hardware inventory shows serial numbers and IPs, for example). Keep that output on the host, in Proxmox Notes or in a private folder, never in this repository.
