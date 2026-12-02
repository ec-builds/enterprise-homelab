# Debian LXC Template

## Overview

How to build a reusable Debian 13 LXC container template in Proxmox VE and deploy new containers from it. Containers suit small Linux services that don't need their own kernel, such as a file share, a utility host or a lightweight web service. They start in seconds and use far less memory than a VM.

The process follows the [Debian VM Template](./proxmox-debian-vm-template.md), with two differences:

- The template starts from a Proxmox container template, not the Debian installer.
- Proxmox manages each container's hostname, network and DNS from the container's own settings, so those are set in the Proxmox UI after cloning, not inside Debian.

```text
Download CT template → Create CT → Apply baseline → Prepare → Convert to template
                                                                      │
                                                            Clone → Set identity → Deploy role
```

Mounting a host data disk into a container is covered separately in [LXC Bind Mounts](./proxmox-lxc-bind-mounts.md).

## Template Settings

These are fixed and belong to the template:

| Setting | Value | Notes |
|---|---|---|
| CT ID | `9100` | Keep templates in a high ID range, separate from running guests |
| Hostname | `debian13-lxc-template` | Generic. Each clone gets its own |
| Template | Debian 13 standard | A Proxmox container template, not the Debian ISO |
| Unprivileged | On | Container root maps to an unprivileged user on the host |
| Nesting | On | Debian 13's systemd expects it and warns at startup without it. Also required for Docker inside a container |
| Root disk | 8 GB on `local-lvm` | OS only. Data goes on a separate mount |
| CPU | 1 core | Enough for single-purpose services. Raise per clone |
| Memory | 512 MB, plus 512 MB swap | Raise per clone if the service needs it. Can be changed while the container runs |
| Network | `eth0` on `vmbr0`, DHCP, firewall on | Each clone gets a static address |
| IPv6 | Static, left empty | Unless the LAN uses IPv6. DHCP here makes the container try IPv6 first when the LAN doesn't route it |

## Download the Container Template

On the node, go to **local → CT Templates → Templates**, search for `debian-13-standard`, and click **Download**.

## Create the Container

1. Select the node and click **Create CT**.
2. **General:** CT ID `9100`, hostname `debian13-lxc-template`, **Unprivileged container** checked, and **Nesting** checked. Set a strong root password. Leave **SSH public key** empty: that field only adds a key for `root`, and root works from the console instead (see below).
3. **Template:** select the Debian 13 standard template.
4. **Disks:** 8 GB on `local-lvm`.
5. **CPU:** 1 core.
6. **Memory:** 512 MB memory, 512 MB swap.
7. **Network:** bridge `vmbr0`, firewall checked, IPv4 **DHCP**.
8. **DNS:** use host settings.
9. Confirm, then start the container.

If you forgot nesting and the console shows `Systemd 257 detected. You may need to enable nesting`, stop the container, turn on **Options → Features → Nesting**, and start it again.

## Apply the Baseline

Open the container's **Console** and update it:

```bash
apt update
apt full-upgrade -y
```

Set the time zone. Containers start in UTC, so without this, logs and file times in the container are hours off from the host:

```bash
timedatectl set-timezone America/Los_Angeles
timedatectl
```

The container template only has `root`. Create your admin account and give it `sudo`:

- [Linux User Management](../linux/linux-user-management.md)
- [Configure sudo](../linux/linux-configure-sudo.md)

Then install the [Debian Base System Configuration](../debian/debian-baseline.md) packages, **leaving out** the ones that don't work or don't apply in a container:

| Skip | Why |
|---|---|
| `resolvconf` | Proxmox writes the container's `/etc/resolv.conf`. `resolvconf` would take it over |
| `smartmontools` | The container can't see physical disks. Check disk health on the host |
| `cifs-utils` | Unprivileged containers can't mount SMB shares. Mount the share on the host and bind-mount it in |
| `qemu-guest-agent` | VMs only |

The recommended packages for a container, which are the baseline list with the packages above left out:

```bash
sudo apt install -y vim git curl wget htop tree bind9-dnsutils bash-completion rsync unzip ncdu ca-certificates
```

There is also no kernel, GRUB or time sync to manage. The container uses the host's kernel and clock.

In an unprivileged container, `ping` fails for normal users with `Operation not permitted`, because it lacks the raw-socket permission. Use `sudo ping`, or fix it once in the template so every clone inherits it:

```bash
sudo setcap cap_net_raw+p /bin/ping
```

This is optional for the template. It gives `ping` the one privilege it needs to open raw sockets (`CAP_NET_RAW`), rather than running the whole command as root with `sudo`. If an update replaces `ping`, run it again.

Add your public key to the admin account, from your workstation. This is part of SSH hardening: once every host has your key, password logins can be turned off:

```bash
ssh-copy-id <admin-user>@<container-ip>
```

Then confirm SSH works with the admin account and key before going on.

Root has no key, and Debian only allows root over SSH with a key, so the admin account is the only way in over SSH. Root is still available from the container's **Console** in Proxmox, or with `pct enter <ctid>` on the host. Check the effective setting:

```bash
sudo sshd -T | grep -i permitrootlogin   # expect: prohibit-password (or no)
```

## Prepare the Template

Run the [Debian Baseline Check](../../../scripts/debian/debian-baseline-check.sh):

```bash
sudo ./debian-baseline-check.sh --template
```

The script was written for VMs, so expect it to flag `qemu-guest-agent` and the packages skipped above. Everything else should pass.

Then remove machine-specific state:

```bash
sudo apt clean
sudo truncate -s 0 /etc/machine-id
sudo rm -f /var/lib/dbus/machine-id     # only if it's a regular file, not a symlink
history -c && history -w
```

Clear the history this way for both root and the admin account. `history -c` on its own only clears the current shell's memory, so the saved history file survives.

Then shut down the container right away. Don't reboot it, or `/etc/machine-id` is regenerated.

Leave the SSH host keys in place, so the template keeps working SSH when it's converted back for updates. Each clone gets new keys when it's deployed.

An empty `/etc/machine-id` is regenerated on each clone's first boot. Hostname and network settings don't need clearing, because Proxmox rewrites them for each clone.

Keep the template general. Services, data, credentials and role-specific firewall rules belong on the clones.

## Convert to Template

1. Shut down the container.
2. Right-click it and select **Convert to template**.

## Deploy a Container

1. Right-click `debian13-lxc-template` and select **Clone**.
2. Choose **Full Clone**, a new CT ID and the new hostname, for example `utility-lab-01`.
3. Before starting it, set the clone's identity under **Network** and **DNS**:

| Setting | Example |
|---|---|
| IPv4 | Static `10.0.0.30/24`, outside the DHCP range |
| Gateway | `10.0.0.1` |
| DNS servers | `10.0.0.10`, `10.0.0.11` |

4. Adjust CPU, memory and disk under **Resources** if the service needs more:

| Clone | CPU | Memory | Notes |
|---|---|---|---|
| `wireguard-lab-01` | 1 | 512 MB | Template defaults. WireGuard runs in the host kernel |
| `files-lab-01` | 1 | 512 MB–1 GB | Samba share data on a bind mount |
| `urbackup-lab-01` | 2 | 1–2 GB | Compression and deduplication; backup storage on a bind mount |

5. Start the clone and open its **Console** in Proxmox, or run `pct enter <ctid>` on the host.
6. Replace the SSH host keys copied from the template, so each clone has its own identity:

   ```bash
   sudo rm /etc/ssh/ssh_host_*
   sudo dpkg-reconfigure openssh-server
   sudo systemctl restart ssh
   ```

   `dpkg-reconfigure` may print `Could not execute systemctl`. The keys are still generated, and the restart applies them.

   If the clone reuses an address an older container had, clear the old entry on your workstation before connecting: `ssh-keygen -R <container-ip>`.
7. Install the clone's service.

## Validation

On each new clone:

```bash
hostname                                  # the new hostname
ip -4 addr show eth0                      # the static address
getent hosts debian.org                   # DNS and internet access
cat /etc/machine-id                       # not empty, and different from other clones
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub   # different from other clones
```

If the host key fingerprint matches another clone, step 6 of [Deploy a Container](#deploy-a-container) was skipped. Run it now.

Also confirm SSH login with your admin account before closing the console.

## Updating the Template

Don't edit the template in place. Clone it, update the clone, prepare it again, and convert it to a new template with a version number, for example `debian13-lxc-template-v2`. Keep the old one until the new one is proven. For a new Debian release, build a fresh template from the new container template.

## Related Documentation

- [Debian VM Template](./proxmox-debian-vm-template.md)
- [LXC Bind Mounts](./proxmox-lxc-bind-mounts.md)
- [Debian Base System Configuration](../debian/debian-baseline.md)
- [Proxmox Container Toolkit documentation](https://pve.proxmox.com/pve-docs/chapter-pct.html)
