# 💾 Backup & Disaster Recovery

**Status: 🟡 In Progress**

<img src="./diagrams/backup-dr-banner.png" alt="Backup & Disaster Recovery Lab Banner" width="1000">

## Overview

A backup that hasn't been restored isn't a backup. This project turns the lab's storage into a tested
recovery plan for everything that matters: a three-node Proxmox cluster, two domain controllers, the
Docker and monitoring hosts, and the NAS. It covers three things:

- **Backups:** 3-2-1 protection on hardware I already have, with copies on each node, on a dedicated
  backup server, and offsite.
- **Power protection:** a UPS-driven shutdown that stops everything cleanly during an outage and brings it
  back on its own.
- **Recovery:** runbooks for the failures that matter most, each tested and timed against a recovery target.

Local backups and power protection are running today. The backup server, offsite copies and restore
testing come next. Nothing counts as done until a real restore or a real test proves it.

## Plan

| Copy | Method | Destination | Status |
|---|---|---|---|
| VM backups (local) | Proxmox scheduled backups (vzdump), nightly snapshot and weekly stop | Each node's backup disk | Running |
| VM backups (off-node) | Proxmox Backup Server, nightly incremental | Backup server (`pbs-lab-01`) | Temporary build, no jobs yet |
| VM backups (offline) | PBS removable datastore on a second 8 TB drive | Stored offsite between syncs | Planned |
| NAS data | Hyper Backup | Backup server (location on the drive still open) | Planned |
| Offsite | Hyper Backup (encrypted) → Cloud Sync upload | Microsoft OneDrive | Planned |
| Service configs | Git (sanitized) | GitHub | Ongoing |
| Switch config (on-device) | IOS archive, a copy on every save, last 10 kept | Switch flash (`flash:backup/`) | Running |
| Switch config (off-device) | Nightly SSH pull of the running config ([script](../../scripts/cisco-ios/), not yet deployed) | Backup host, then the NAS | Planned |
| NAS config (DSM) | Synology configuration backup to the Synology account, plus a manual export | Synology account; manual copy kept off the NAS | Running |

Only the critical VMs go to OneDrive: domain controllers, Docker host, monitoring host, and AdGuard. Media can be rebuilt, so it stays local. No point filling up OneDrive with it.

## Local Backups

Each Proxmox node backs up its own VMs to its backup disk. This is the fastest restore when a VM breaks, but it doesn't survive losing the node. That's what the backup server and offsite copies are for.

| Job | Mode | Schedule | Keeps |
|---|---|---|---|
| Nightly | Snapshot (VM keeps running) | 01:00, every night except the node's weekly night | Last 12 |
| Weekly | Stop (each VM shuts down only for its own backup) | `prox-lab-01` Saturday 02:00, `prox-lab-02` Sunday 02:00, `prox-lab-03` Sunday 03:00 | Last 5 |

- Each job writes to its own storage on the same disk (`<node>-nightly` and `<node>-weekly`). Proxmox prunes per VM per storage, so two jobs sharing one storage would delete each other's backups.
- Weekly runs are split across Saturday and Sunday, so one domain controller and one AdGuard instance are always up.
- Both jobs use the **Exclude selected VMs** selection mode, so they back up every guest except the ones listed. New VMs and containers are protected from the moment they're created, with no job to update, and the only exclusions are the templates (`9000`–`9002` and `9100`). Because exclusions are by ID, recreating a template means updating each job's exclusion list. Each template has one protected baseline backup in the node's general storage, where no job prunes it.
- `win11-lab-01` is in the weekly job only, to save space on `prox-lab-01`. Other Windows test clients aren't backed up.
- Every job result emails through the Datacenter notification target, and failures also go to Discord. Success emails get filtered out once the jobs have proven themselves.

| Node | Backup disk | Expected use at full retention |
|---|---|---|
| `prox-lab-01` | 800 GB volume on the 1 TB system SSD | ~64% |
| `prox-lab-02` | 640 GB HDD | ~59% |
| `prox-lab-03` | 1 TB HDD | ~30% |

Estimates come from current backup sizes. Retention gets reviewed when space gets tight.

## Backup Server

The backup server is a Dell OptiPlex 7040 SFF running Proxmox Backup Server on bare metal, public name `pbs-lab-01`. Right now it's a temporary build on its 1 TB SSD, so the lab has a PBS to work with before the permanent drive goes in. No backup jobs point at it yet.

- **Not a cluster node.** A fourth node adds no quorum tolerance over three, and a backup server shouldn't be part of the cluster it protects.
- **Always on.** It's a small desktop, so it stays up instead of waking for a backup window.
- **Datastore:** one 8 TB HDD in the internal bay, once the fit is confirmed. There's no redundancy inside the box. That comes from the second drive below.
- **Offline copy:** a second 8 TB HDD in a USB dock, set up as a PBS removable datastore. It syncs monthly and before trips, then gets stored offsite. Ransomware can't reach a drive that isn't plugged in.
- **Retention:** longer than the local backups, starting around 7 daily, 4 weekly and 3 monthly.
- **Out-of-band:** if Intel AMT is present, it gets enabled after BIOS and ME firmware updates, reachable only on the management network and over VPN.

Local backups stay as the short-retention first copy. PBS becomes the long-retention, verified copy off the node.

Both 8 TB drives come from an old Xeon desktop that's being retired. It drew too much power and took up too much space to keep running.

## Offsite

Two offsite copies cover different failures:

- **Rotated PBS drive:** a full, offline copy of the VM backups, refreshed monthly and before trips.
- **OneDrive:** Hyper Backup doesn't support OneDrive directly, so this takes two steps. Hyper Backup writes an encrypted, versioned backup to a local staging folder, then Cloud Sync uploads that folder to OneDrive one way. I already have 1 TB there, so it costs nothing extra.

## Power Protection

One CyberPower UPS covers the lab. NUT on `monitor-lab-02` shares its status over the network, so the
Proxmox nodes and the NAS shut down in order and come back on their own when power returns. The full
shutdown-and-restart sequence has been tested end to end, with clean shutdowns confirmed on every host.

- Plan: [UPS Power Protection Plan](./TODO-ups-power-protection-plan.md)
- Server setup: [NUT Server Installation](../../docs/reference/nut/nut-server-installation.md)
- Lessons from the build: [Lessons Learned](./lessons-learned.md)

## Disaster Recovery Runbooks

Each likely failure gets a runbook, and each runbook gets tested. The [DR Overview](./dr-overview.md) sets recovery targets, the order systems come back in, and how to get in when the usual path is down. Results go in the [DR Test Log](./dr-test-log.md).

| Runbook | Scenario |
|---|---|
| [Power Outage](./runbooks/TODO-power-outage.md) | Utility power lost |
| [Proxmox Node Failure](./runbooks/TODO-node-failure.md) | One node down for good |
| [Domain Controller Recovery](./runbooks/TODO-domain-controller-recovery.md) | One or both DCs lost |
| [NAS Recovery](./runbooks/TODO-nas-recovery.md) | Drive failure or NAS loss |
| [Point-in-Time Restore](./runbooks/TODO-point-in-time-restore.md) | Bad change, corruption or ransomware |
| [Full Rebuild](./runbooks/TODO-full-rebuild.md) | Site loss, rebuild from offsite |

## Verification

Nothing gets marked 🟢 Operational until it's been restored:

- [ ] Restore a VM from a local nightly backup to a new VM ID and confirm it boots
- [ ] Confirm every VM starts again after a weekly stop-mode run
- [ ] Restore a VM from PBS and confirm it boots and services run
- [ ] Restore a single file from inside a VM using PBS file restore
- [ ] Restore a VM from the rotated offsite drive
- [ ] Restore files from the NAS backup on the backup server
- [ ] Download the offsite backup from OneDrive and restore a VM from it
- [ ] Rebuild a Docker service from its Git config
- [ ] Pull wall power and confirm systems shut down in order and come back on their own
- [ ] Log restore times and anything that went wrong

## Tasks

- [x] Create the nightly and weekly storages and backup jobs on each node
- [x] Take new baseline backups of the templates and mark them protected
- [ ] Add Uptime Kuma maintenance windows for the weekly stop-mode runs
- [x] Install Proxmox Backup Server on the OptiPlex (temporary build on the 1 TB SSD)
- [ ] Update BIOS and ME firmware, check for Intel AMT, and remove the Quadro K420
- [ ] Test-fit an 8 TB drive in the internal bay and check both drives with `smartctl`
- [ ] Move the datastore to 8 TB drive #1
- [ ] Add PBS to the cluster and schedule nightly PBS backups, verify jobs, and pruning
- [ ] Set up 8 TB drive #2 as a removable datastore and sync it before trips
- [ ] Shorten local retention once PBS is proven
- [ ] Decide where the NAS backup lives on the backup server, then set up Hyper Backup to it
- [ ] Set up Hyper Backup to a local staging folder for offsite
- [ ] Set up Cloud Sync to upload the staging folder to OneDrive (one way, no deletions)
- [ ] Make the backup server a NUT client and give it a static IP
- [ ] Export Cisco and ASUS configs
- [ ] Add the backup server to [Infrastructure Monitoring](../infrastructure-monitoring/) and alert on failed jobs
- [ ] Test each DR runbook and record the results in the DR Test Log, starting with the power outage
- [ ] Set up UPS power protection with NUT: see [UPS Power Protection Plan](./TODO-ups-power-protection-plan.md)

## Future

- A second PBS (`pbs-lab-02`) or the Synology as another backup target
- Native cloud target (e.g. Backblaze B2) if OneDrive space gets tight
