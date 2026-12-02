# WireGuard Server in an LXC Container

## Overview

How to run a WireGuard VPN server in a Debian LXC container on Proxmox, so remote devices can reach the whole LAN behind it. WireGuard is much lighter than OpenVPN, so running it on the Proxmox host's CPU instead of a home router's usually gives far higher throughput.

This build runs at the off-site location and in the homelab, where it's the primary remote access, with the router's WireGuard kept as break-glass access; see [WireGuard in an LXC Container](../../../projects/network-security/05-wireguard-lxc-server.md).

The server gets its own container rather than running on the Proxmox host or alongside another service. It's the only thing exposed to the internet, through a single forwarded UDP port.

```text
Mac (anywhere) ──UDP 51821──► router port forward ──► wireguard-lab-01 ──NAT──► LAN
```

Examples use these placeholders:

| Item | Value |
|---|---|
| Container | CT `200`, `wireguard-lab-01`, LAN IP `10.0.0.32` |
| LAN | `10.0.0.0/24`, gateway `10.0.0.1`, DNS `10.0.0.10` |
| Tunnel subnet | `10.0.100.0/24`. Server `10.0.100.1`, Mac `10.0.100.2` |
| Port | UDP `51821` |
| Public address | `<ddns-hostname>` |

The tunnel subnet must not overlap the LAN, any other VPN's client range, or the networks remote devices connect from.

## Create the Container

Clone the [Debian LXC Template](../proxmox/proxmox-debian-lxc-template.md) as a full clone:

| Setting | Value |
|---|---|
| CT ID | `200` |
| Hostname | `wireguard-lab-01` |
| CPU | 1 core |
| Memory | 512 MB, plus 512 MB swap |
| Disk | 4 to 8 GB |
| IPv4 | Static `10.0.0.32/24`, gateway `10.0.0.1`, outside the DHCP range |
| IPv6 | Static, left empty, unless the LAN uses IPv6 |

The Proxmox kernel includes WireGuard as a module, but it isn't loaded at boot, and an unprivileged container can't reliably load it itself. Load it on **every node** the container could run on, so a migration or restore to another node keeps working:

```bash
# On each Proxmox node, as root
echo wireguard > /etc/modules-load.d/wireguard.conf
modprobe wireguard
lsmod | grep wireguard
```

The file loads the module at every boot, and `modprobe` loads it now. `lsmod` should list `wireguard`. Its "used by" count stays `0` even when tunnels are running, because it only counts other modules. Check the tunnel itself with `wg show` inside the container.

## Install WireGuard

```bash
# Inside the container
sudo apt update
sudo apt install -y --no-install-recommends wireguard-tools iptables qrencode
```

`iptables` provides the NAT rule, and `qrencode` turns peer configs into QR codes for phones.

Use `--no-install-recommends`. Without it, `wireguard-tools` pulls in a full Linux kernel package (over 100 MB, plus `initramfs-tools`), because it recommends a kernel that includes the WireGuard module. A container runs on the host's kernel and never uses it. Install `wireguard-tools`, not the `wireguard` package, for the same reason.

If a kernel was installed by mistake, remove it:

```bash
sudo apt purge -y 'linux-image-*'
sudo apt autoremove --purge -y
```

## Turn On IP Forwarding

By default, Linux drops packets addressed to other machines. A VPN gateway has to pass them on, from the tunnel to the LAN and back, so turn on IP forwarding. Without it, the tunnel connects but nothing beyond the container answers:

```bash
# Inside the container
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/99-wireguard.conf
sudo sysctl -p /etc/sysctl.d/99-wireguard.conf
cat /proc/sys/net/ipv4/ip_forward     # 1
```

The file in `/etc/sysctl.d/` applies the setting at every boot, and `sysctl -p` applies it now. In an unprivileged container the setting belongs to the container's own network, so it doesn't turn the Proxmox host into a router.

Apply only this file. `sudo sysctl --system` also works, but it prints `permission denied` for kernel and file system settings an unprivileged container isn't allowed to change. Those errors are expected and harmless. `sysctl` itself isn't in a normal user's path, which is why the check reads `/proc` directly.

## Create the Keys

Open a root shell inside the container, because `/etc/wireguard` belongs to root. Run `sudo -i` on its own: it starts a new shell, and any lines pasted after it in the same paste are lost.

```bash
sudo -i
```

Then, in the root shell:

```bash
umask 077
cd /etc/wireguard
wg genkey | tee server.key | wg pubkey > server.pub
cat server.pub                    # needed for each peer's config
```

The key line runs three steps, each passing its output to the next:

| Step | What it does |
|---|---|
| `wg genkey` | Generates a random private key and prints it |
| `tee server.key` | Saves that private key to `server.key` and passes it on |
| `wg pubkey > server.pub` | Works out the matching public key from the private key and saves it to `server.pub` |

The private key proves the server's identity and stays in the container. The public key is safe to share: each peer puts it in its own config so it can recognize the server. A public key can't be turned back into the private key.

`umask 077` makes new files readable by root only, so `server.key` is never readable by other users, even briefly.

Private keys stay on the device that owns them. Never paste one into a document, chat or repository.

## Configure the Server

As root, create `/etc/wireguard/wg0.conf`. The heredoc reads the private key straight from `server.key`, so it's never copied or pasted. Leave `EOF` unquoted so `$(cat ...)` is filled in.

Get the workstation's public key first. Install **WireGuard** on the workstation (from the Mac App Store on a Mac), then click **+ → Add Empty Tunnel**, which creates the workstation's key pair, and copy the **public key**. You'll finish that tunnel in [Configure the Workstation](#configure-the-workstation). Replace `<Mac public key>` below with it: `wg-quick` won't start while a placeholder is left in the file.

```bash
# Inside the container, as root
cat > /etc/wireguard/wg0.conf <<EOF
[Interface]
Address = 10.0.100.1/24
ListenPort = 51821
PrivateKey = $(cat /etc/wireguard/server.key)
PostUp   = iptables -t nat -A POSTROUTING -s 10.0.100.0/24 -o eth0 -j MASQUERADE
PostDown = iptables -t nat -D POSTROUTING -s 10.0.100.0/24 -o eth0 -j MASQUERADE

[Peer]
# Mac
PublicKey = <Mac public key>
AllowedIPs = 10.0.100.2/32
EOF
chmod 600 /etc/wireguard/wg0.conf
```

If you're no longer in the root shell, run `sudo -i` on its own first, as in [Create the Keys](#create-the-keys).

The NAT rule is the `iptables -t nat ... -j MASQUERADE` command in `PostUp`, and `PostDown` removes it when the tunnel stops. It makes tunnel traffic look like it comes from the container's own LAN address (`10.0.0.32` in these examples), so LAN devices reply without any route changes on the router.

Start it and enable it at boot:

```bash
# Inside the container
sudo systemctl enable --now wg-quick@wg0
sudo systemctl status wg-quick@wg0 --no-pager
sudo iptables -t nat -L POSTROUTING -n -v
sudo wg show
```

| Command | What to look for |
|---|---|
| `systemctl enable --now` | Starts the tunnel now and at every boot |
| `systemctl status --no-pager` | `active (exited)`, the normal state, because `wg-quick` sets up the tunnel and exits. If it says `failed`, the last log lines say why, for example a peer key still left as a placeholder. `--no-pager` prints everything without waiting for `q` |
| `iptables -t nat -L POSTROUTING -n -v` | Exactly one `MASQUERADE` rule, for the tunnel subnet. More than one means an older rule was left behind |
| `wg show` | `wg0` listening on `51821`, with each peer listed |

### Manage the Service

The service is named after the interface, `wg-quick@wg0`, so searching for `wireguard` finds nothing.

| Task | Command |
|---|---|
| Status | `systemctl status wg-quick@wg0` |
| Restart after editing `wg0.conf` | `sudo systemctl restart wg-quick@wg0` |
| Load peer changes without dropping connected devices | `sudo bash -c 'wg syncconf wg0 <(wg-quick strip wg0)'` |
| Enabled at boot? | `systemctl is-enabled wg-quick@wg0` |
| Logs | `journalctl -u wg-quick@wg0` |
| Live peers and handshakes | `sudo wg show` |

To change the tunnel subnet in `Address`, `PostUp` and `PostDown`, stop the service first, then edit the file and start it again. Stopping removes only the NAT rule that's in the file at that moment, so editing while it runs leaves the old rule loaded and makes the next stop fail:

```bash
sudo systemctl stop wg-quick@wg0
sudo vi /etc/wireguard/wg0.conf
sudo systemctl start wg-quick@wg0
```

## Configure the Workstation

Examples use a Mac. The WireGuard apps for Windows and Linux take the same config.

1. Install the WireGuard app if you haven't already.
2. Open the tunnel created in [Configure the Server](#configure-the-server). Its public key is already in the server's `[Peer]` block. If you're adding the workstation later, click **+ → Add Empty Tunnel**, copy its public key into the server's `[Peer]` block, then restart the server with `sudo systemctl restart wg-quick@wg0`.
3. Complete the tunnel config:

```ini
[Interface]
PrivateKey = <generated by the app>
Address = 10.0.100.2/32

[Peer]
PublicKey = <contents of server.pub>
Endpoint = <ddns-hostname>:51821
AllowedIPs = 10.0.0.0/24, 10.0.100.0/24
PersistentKeepalive = 25
```

`AllowedIPs` sends only traffic for the remote LAN and the tunnel through WireGuard. Everything else uses the Mac's normal internet connection.

To use the remote site's DNS while connected, add `DNS = 10.0.0.10` under `[Interface]`. Leave it out to keep using your local DNS.

The order of lines within a section doesn't matter, but each line must be in the right section: `PrivateKey`, `Address` and `DNS` under `[Interface]`, and `PublicKey`, `Endpoint`, `AllowedIPs` and `PersistentKeepalive` under `[Peer]`.

### Split and Full Tunnels

`AllowedIPs` decides what goes through the tunnel. The tunnel's name in the app is only a label.

| Tunnel | `AllowedIPs` | Use |
|---|---|---|
| Split | `10.0.0.0/24, 10.0.100.0/24` | Everyday access to the remote LAN. Other traffic uses the local internet connection |
| Full | `0.0.0.0/0, ::/0` | Public Wi-Fi and travel. All traffic is encrypted back to the site and leaves through its internet connection |

A full tunnel only adds protection on an untrusted local network. On a trusted home network it moves your traffic onto the site's connection, which is slower and uses its bandwidth, without making it more private.

Both can use the same keys. To make the full tunnel, copy the split tunnel's whole config, including `PrivateKey`, into a new empty tunnel, then change `AllowedIPs` to `0.0.0.0/0, ::/0` and add `DNS = 10.0.0.10` so DNS goes through the tunnel too. Check that both tunnels show the same public key; a different one means the new tunnel still has the key the app generated. Activate only one at a time. The server needs no change.

Give other devices, such as a phone, their own key pair and peer instead of reusing this one, so each can be revoked separately.

### IPv6

This build is IPv4-only: the tunnel, the NAT rule and the remote LAN have no IPv6. That's fine as long as full tunnels also capture IPv6:

- **Full tunnel:** include `::/0` in `AllowedIPs`. Without it, a device on a network with IPv6, which includes most cellular networks, sends IPv6 traffic outside the tunnel. With it, IPv6 goes into the tunnel, finds no route out, and the device falls back to IPv4 through the tunnel.
- **Split tunnel:** nothing needed, since only the remote LAN's IPv4 range goes through the tunnel.

Adding real IPv6 inside the tunnel, with an IPv6 address on `wg0` and IPv6 NAT or routing, is only worth doing if the remote site's LAN and internet connection use IPv6.

## Forward the Port

On the site's router, forward **UDP** `51821` to `10.0.0.32` port `51821`. Routers name this differently, for example **Port Forwarding**, **Virtual Servers** or **NAT Forwarding**. Use UDP only, not TCP or both.

Then confirm:

- **The container's IP can't change.** Reserve it in the router's DHCP settings, or rely on the static address set on the container.
- **The router has a real public IP.** If its WAN address starts with `100.64`–`100.127`, `10.`, `172.16`–`172.31` or `192.168`, the ISP or another router is in front of it, and the forward won't work from outside.
- **The public IP has a stable name.** Set up dynamic DNS, for example the router's built-in service, and use that name as the Mac's `Endpoint`.

If the Proxmox firewall is turned on for the container, allow UDP 51821 in.

## Test

Test from **outside** the site, for example on a phone hotspot. Testing from inside the LAN doesn't prove the port forward works. Disconnect any other VPN that routes the same LAN first, or it may carry the traffic instead.

The Mac blocks in this section have no comments, because zsh, the Mac's default shell, doesn't treat `#` as a comment unless `setopt interactivecomments` is set.

With the tunnel active, ping the server through the tunnel, then a device on the remote LAN through NAT, then log in over SSH:

```bash
ping -c 5 10.0.100.1
ping -c 5 10.0.0.1
ssh <user>@10.0.0.32
```

A `ttl` one lower than usual on the LAN pings, for example `63`, shows the packets passed through the WireGuard container.

On the server, `sudo wg show` should list the Mac with a **latest handshake** a few seconds old and growing transfer counters.

### Speed Test

Measure the tunnel with `iperf3`:

```bash
# Inside the container
sudo apt install -y --no-install-recommends iperf3
iperf3 -s
```

On the Mac, install it with `brew install iperf3`. The first test measures your upload to the site through the tunnel, and `-R` measures the site's upload to you:

```bash
iperf3 -c 10.0.100.1
iperf3 -c 10.0.100.1 -R
```

If the install asks whether to start iperf3 as a daemon, choose **No**. Stop the server with Ctrl+C when done. Run the same test over any old VPN to compare.

Read the per-second lines as well as the summary. A burst of retransmits (`Retr`) in the first few seconds is TCP finding the connection's limit and is normal. The steady rate after that is the real speed. A rate that stays flat at the same number, for example in the `-R` test, usually means that direction is capped by the internet plan's upload speed, not by WireGuard.

### Verify Encryption

Check which interface carries the traffic. The remote LAN should use the WireGuard interface (`utun…`). Other traffic uses `en0` on a split tunnel and `utun…` on a full tunnel:

```bash
route -n get 10.0.0.1 | grep interface
route -n get 1.1.1.1 | grep interface
```

Then watch the Wi-Fi interface while pinging the remote LAN, in two Terminal windows:

```bash
sudo tcpdump -ni en0 'udp port 51821 or host 10.0.0.1'
```

```bash
ping -c 5 10.0.0.1
```

`tcpdump` should show only UDP packets between the Mac and the site's public IP on port 51821, and never `10.0.0.1` or ICMP. That's WireGuard's encrypted traffic. These captures show both public IPs, so don't share them unedited.

## Back Up and Rebuild

The container's normal Proxmox backup covers everything WireGuard needs: `/etc/wireguard/wg0.conf`, which includes every peer, and `server.key`. Restoring that backup brings the server back with the same keys, so existing devices reconnect without any change.

If you rebuild from scratch instead, copy `server.key` and `wg0.conf` back into the new container. Generating a new server key means updating the `PublicKey` in every device's config.

## Add Another Device

Each device gets its own key pair and peer. See [WireGuard: Add a Peer](./wireguard-add-peer.md) for adding a device by QR code or with keys made on the device, and for removing one.

## Security

- Only UDP 51821 is exposed, and WireGuard doesn't answer packets that aren't from a known key, so the port looks closed to scanners.
- Every device gets its own key pair, so one lost device can be revoked on its own.
- Keep `/etc/wireguard` readable by root only.
- Proxmox backups of the container include the server's private key. Protect them like any other credential.
- `AllowedIPs = 10.0.0.0/24` gives VPN clients the whole LAN. To limit what they can reach, add firewall rules in the container's `FORWARD` chain.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| `wg-quick` fails to start, with `Unknown device type` or `RTNETLINK answers: Operation not supported` | The WireGuard module isn't loaded on the node running the container. Load it as shown in [Create the Container](#create-the-container) |
| No handshake in `wg show` | Port forward missing or not UDP, wrong `Endpoint`, an ISP or second router in front, or a wrong public key |
| Handshake works, but nothing past the server responds | IP forwarding off, or the NAT rule missing. Check `cat /proc/sys/net/ipv4/ip_forward` and `sudo iptables -t nat -L POSTROUTING -n -v` |
| Connection stops after the router reboots or the site's public IP changes | Wait for dynamic DNS to update, then reconnect. `PersistentKeepalive` reconnects on its own once the name resolves to the new address |
| Small requests work, but large pages, file copies or SSH sessions stall | The tunnel's packet size is too big for the path. Add `MTU = 1380` under `[Interface]` on the device |
| IPv6 sites bypass a full tunnel | `::/0` is missing from `AllowedIPs` |
| Some LAN addresses unreachable | The Mac's own network uses the same subnet as the remote LAN |
| **DNS resolution failure** when activating the tunnel | The `Endpoint` hostname is misspelled or still a placeholder, or the Mac's DNS is unreachable, for example after disconnecting another VPN. Test with `dig +short <ddns-hostname>` |
| Names inside the site don't resolve | Add `DNS = 10.0.0.10` to the Mac config, or use IP addresses |

## Related Documentation

- [WireGuard: Add a Peer](./wireguard-add-peer.md)
- [Debian LXC Template](../proxmox/proxmox-debian-lxc-template.md)
- [Naming Conventions](../../standards/naming-conventions.md)
- [WireGuard quick start](https://www.wireguard.com/quickstart/)
