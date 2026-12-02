# LXC Bind Mounts

## Overview

How to give an LXC container access to a directory on a disk that the Proxmox host already manages, by bind-mounting that directory into the container. The host keeps control of the disk, the container's root disk stays small, and no device is passed through.

Examples use an internal disk already configured as Proxmox directory storage `backup-disk`, mounted at `/mnt/pve/backup-disk`, and container `202`, which sees the share at `/srv/data`.

## Find the Existing Mount

The disk is already mounted for Proxmox, so don't format it or add another `/etc/fstab` entry. Find where it's mounted. Each command block is labeled with where it runs: on the Proxmox host or inside the container. Run the host commands as root (`su -`), since `pvesm` and `pct` aren't in a normal user's path, and `/etc/pve` and `/mnt/pve` don't exist inside the container:

```bash
# On the Proxmox host
pvesm status
cat /etc/pve/storage.cfg
findmnt --mountpoint /mnt/pve/backup-disk
```

`findmnt --mountpoint` matches only that exact mount point, so it should show the disk's device and filesystem. If it shows nothing, the disk isn't mounted there. Fix that before going further.

Make sure Proxmox won't write to the root disk if the data disk ever fails to mount. If `storage.cfg` already shows `is_mountpoint 1` for the storage, this is already set and you can skip it:

```bash
# On the Proxmox host
pvesm set backup-disk --is_mountpoint yes
```

With this set, Proxmox treats the storage as offline when the disk is missing, instead of recreating its folders on the root disk.

## Create the Share Directory

Confirm the disk is mounted with the `findmnt --mountpoint` check above, then create a dedicated directory beside Proxmox's own folders (`dump/`, `images/` and so on), never inside them:

```bash
# On the Proxmox host
mkdir -p /mnt/pve/backup-disk/ct-share
```

Only create it while the disk is mounted. If `ct-share` were created while the disk was missing, it would land on the host's root filesystem and remove the protection described below.

Only this directory is shared with the container. Proxmox's backups on the same disk stay out of the container's reach.

Keeping the share in a subdirectory also protects against a missing disk. If the disk doesn't mount, `ct-share` doesn't exist on the root filesystem, so the container fails to start instead of writing to the host's root disk.

## Add the Mount to the Container

With the container stopped:

```bash
# On the Proxmox host
pct set 202 -mp0 /mnt/pve/backup-disk/ct-share,mp=/srv/data
```

This adds `mp0: /mnt/pve/backup-disk/ct-share,mp=/srv/data` to `/etc/pve/lxc/202.conf`. Start the container and check from inside it:

```bash
# Inside the container
findmnt --mountpoint /srv/data
```

## Set Ownership

An unprivileged container's IDs are shifted on the host. With the default mapping, container UID/GID `1000` is host UID/GID `101000`, and container root is host `100000`. Custom mappings in the container config change these numbers.

Find the account the service runs as, inside the container:

```bash
# Inside the container
id <service-user>
```

Then, on the host, set ownership of the share directory only. Don't change ownership across the whole disk. These commands assume the default unprivileged mapping and a service account with UID and GID `1000`. Adjust the numbers if either is different:

```bash
# On the Proxmox host
chown 101000:101000 /mnt/pve/backup-disk/ct-share
chmod 750 /mnt/pve/backup-disk/ct-share
```

Check the owner from both sides. It's the same directory, shown with different numbers:

```bash
# On the Proxmox host
ls -ldn /mnt/pve/backup-disk/ct-share     # 101000 101000
```

```bash
# Inside the container
ls -ldn /srv/data                         # 1000 1000
```

If the container shows `65534` (`nobody`), the host owner doesn't match the container's mapping.

Unprivileged bind mounts are a common source of permission errors, so always test access as the service account, inside the container:

```bash
# Inside the container
runuser -u <service-user> -- touch /srv/data/test
runuser -u <service-user> -- rm /srv/data/test
```

## Backups

Proxmox's container backups don't include bind-mounted data. Only the container's root disk is backed up, so the files in `ct-share` need a separate backup job.

The shared files and the Proxmox backups are on the same physical disk, so a copy from one to the other isn't an independent backup. If the disk fails, both are lost. Send at least one copy off the host, for example to `pbs-lab-01` or another site.

## If the Disk Isn't Mounted Yet

For a new data disk that isn't Proxmox storage yet, mount it on the host first. These steps assume the disk is already formatted as ext4.

Find its UUID and check it isn't already in `/etc/fstab`:

```bash
# On the Proxmox host
lsblk -f
grep <disk-uuid> /etc/fstab
```

Create the mount point, then open `/etc/fstab` in an editor and add one line for the disk:

```bash
# On the Proxmox host
mkdir -p /mnt/data
vi /etc/fstab
```

```text
UUID=<disk-uuid> /mnt/data ext4 defaults 0 2
```

Reload systemd so it sees the change, then mount and check:

```bash
# On the Proxmox host
systemctl daemon-reload
mount -a
findmnt --mountpoint /mnt/data
```

For a removable USB disk, add `nofail` to the mount options so the host still boots without it. Then create a share directory on it and continue from [Add the Mount to the Container](#add-the-mount-to-the-container).

## Related Documentation

- [Debian LXC Template](./proxmox-debian-lxc-template.md)
- [Add Storage Configuration](./proxmox-add-storage-configuration.md)
- [Proxmox Container Toolkit documentation](https://pve.proxmox.com/pve-docs/chapter-pct.html)
