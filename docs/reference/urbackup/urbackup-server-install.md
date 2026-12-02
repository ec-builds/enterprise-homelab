# UrBackup Server Installation

## Overview

How to run UrBackup Server in a Debian LXC container on Proxmox, storing backups on a host data disk. UrBackup backs up Windows PCs with file and full disk image backups. The PCs run a small client, and the server keeps the backups where the PCs can't reach them. One web interface shows every PC and its last backup.

Client setup and restores are in [UrBackup Windows Client](./urbackup-windows-client.md).

> [!NOTE]
> The official [UrBackup documentation](https://www.urbackup.org/documentation.html) is the authoritative source for installation and settings.

Examples use container `201` named `urbackup-lab-01` at `10.0.0.31`, on a host whose data disk is Proxmox directory storage `backup-disk` at `/mnt/pve/backup-disk`.

## Plan the Storage

| Item | Value |
|---|---|
| Host folder | `/mnt/pve/backup-disk/urbackup` |
| Container path | `/srv/urbackup` |
| Space | Plan for one full image per PC plus changes. A full Windows image is often 100 to 300 GB |

Keep `urbackup` beside the other folders on the disk, such as Proxmox's `dump/` and any file shares, never inside them.

Backups on the same physical disk as everything else aren't independent. Send a copy off the host as well.

## Create the Container

Clone the [Debian LXC Template](../proxmox/proxmox-debian-lxc-template.md) as a full clone:

| Setting | Value |
|---|---|
| CT ID | `201` |
| Hostname | `urbackup-lab-01` |
| Memory | 2 GB, plus 1 GB swap |
| CPU | 2 cores |
| IPv4 | Static `10.0.0.31/24`, outside the DHCP range |

The container must be on the same network as the PCs. Clients find the server by broadcast, which doesn't cross subnets.

## Attach the Storage

Follow [LXC Bind Mounts](../proxmox/proxmox-lxc-bind-mounts.md) to:

1. Confirm the data disk is mounted.
2. Create `/mnt/pve/backup-disk/urbackup`.
3. Attach it with the container stopped:

```bash
# On the Proxmox host
pct set 201 -mp0 /mnt/pve/backup-disk/urbackup,mp=/srv/urbackup
```

Leave ownership until UrBackup is installed. The `urbackup` user it runs as doesn't exist yet.

## Install UrBackup Server

```bash
# Inside the container
wget https://hndl.urbackup.org/Server/latest/urbackup-server_amd64.deb -O /tmp/urbackup-server.deb
sudo apt install -y /tmp/urbackup-server.deb
systemctl status urbackupsrv
```

If the installer asks where to store backups, enter `/srv/urbackup`. Either way, confirm the path in the web interface later.

The package comes from UrBackup's site, not Debian's repositories, so `apt upgrade` won't update it. See [Update](#update).

## Set Ownership

The server runs as the `urbackup` system user. Find its IDs:

```bash
# Inside the container
id urbackup
```

It's usually a system ID below 1000, for example `uid=999 gid=999`. Add 100000 to each and set the host folder's owner:

```bash
# On the Proxmox host
chown 100999:100999 /mnt/pve/backup-disk/urbackup
chmod 750 /mnt/pve/backup-disk/urbackup
```

Use the numbers `id urbackup` actually showed. Then test from the container:

```bash
# Inside the container
ls -ldn /srv/urbackup                          # shows the urbackup IDs
runuser -u urbackup -- touch /srv/urbackup/test
runuser -u urbackup -- rm /srv/urbackup/test
```

## Secure the Web Interface

Open `http://10.0.0.31:55414`.

The web interface has **no login until you create one**. Do this first: go to **Settings → Users → Create user**, create an `admin` account with a strong password, and store the password outside the repository.

The interface uses plain HTTP. Reach it only from the LAN or over the VPN, and never expose it to the internet.

## Configure the Server

Under **Settings → General → Server**:

| Setting | Value |
|---|---|
| Backup storage path | `/srv/urbackup` |

Under **Settings → General → File Backups** and **Image Backups**, set the defaults for every client:

| Setting | Suggested value |
|---|---|
| Incremental file backup | Every 24 hours |
| Full file backup | Every 30 days |
| Incremental image backup | Every 7 days |
| Full image backup | Every 30 days |
| Volumes to image | `C` |
| File backups kept | 14 to 30 incremental, 2 full |
| Image backups kept | 4 incremental, 2 full |

Under **Settings → General → Client**, set the default backup folders if you want specific ones, for example `C:\Users`. Each PC can override these.

Under **Settings → Mail**, add SMTP details so UrBackup can email failure reports.

## Network Ports

| Port | Protocol | Direction | Purpose |
|---|---|---|---|
| 55414 | TCP | Admin → server | Web interface |
| 35621 | TCP | Server → PC | File backups |
| 35622 | UDP | Server ↔ PC | Discovery |
| 35623 | TCP | Server → PC | Commands and image backups |
| 55415 | TCP | PC → server | Internet mode clients only. Not used here |

The Windows client installer opens the PC-side ports in Windows Firewall. If the Proxmox firewall is active for the container, allow 55414 from admin machines and the client ports to and from the PC subnet.

## Verify

```bash
# Inside the container
systemctl status urbackupsrv
ss -tulpn | grep -E '5541[34]|3562[1-3]'
df -h /srv/urbackup
```

The web interface should load, ask for a login, and show the storage path with the free space you expect.

## Update

Check the [UrBackup forums](https://forums.urbackup.org) for problems with a new release before updating. Then install the new package over the old one:

```bash
# Inside the container
wget https://hndl.urbackup.org/Server/latest/urbackup-server_amd64.deb -O /tmp/urbackup-server.deb
sudo apt install -y /tmp/urbackup-server.deb
systemctl status urbackupsrv
```

Backups and settings are kept.

## Back Up the Server

- **Backups:** the container's Proxmox backup doesn't include `/srv/urbackup`, because it's a bind mount. Copy the host folder somewhere else, ideally off-site.
- **Settings and database:** these live in `/var/urbackup` on the container's root disk, so the container's normal Proxmox backup covers them.

## Related Documentation

- [UrBackup Windows Client](./urbackup-windows-client.md)
- [Debian LXC Template](../proxmox/proxmox-debian-lxc-template.md)
- [LXC Bind Mounts](../proxmox/proxmox-lxc-bind-mounts.md)
