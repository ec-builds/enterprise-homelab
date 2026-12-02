# WireGuard Server in an LXC Container

**Status: 🟡 In Progress**

## Overview

A WireGuard VPN server running in its own small LXC container on Proxmox, instead of on a router. The pattern was first deployed and tested at the off-site location, where it replaced the router's OpenVPN server. The same build now runs in the homelab as primary remote access until OPNsense is in place, with the ASUS WireGuard kept as break-glass access. When OPNsense arrives, the lab container is retired and WireGuard moves there as planned.

Build steps are in the [WireGuard Server in an LXC Container](../../docs/reference/wireguard/wireguard-lxc-server.md) reference guide.

## Why a Container

| Reason | Detail |
|---|---|
| Speed | Router VPNs are limited by the router's CPU. WireGuard on a Proxmox host's CPU isn't |
| Isolation | The only internet-facing service gets its own guest, separate from the hypervisor and from other services |
| Small and rebuildable | 1 core and 512 MB, cloned from the Debian LXC template, so a rebuild takes minutes |
| Quiet | WireGuard doesn't answer packets from unknown keys, so its port looks closed to scanners |

## Deployments

| Location | Role | Status |
|---|---|---|
| Off-site | Permanent remote access, replacing the router's OpenVPN | 🟢 Deployed |
| Homelab | Primary remote access until OPNsense, then retired; ASUS WireGuard kept as break-glass | 🟢 Deployed |

### Off-Site Deployment

An unprivileged Debian 13 container with a static address, a single forwarded UDP port and NAT to the local network. Remote devices use split-tunnel profiles for everyday access and a full-tunnel profile for travel and public Wi-Fi, sharing one key pair per device.

This is the permanent setup for the off-site location, which has no separate firewall planned. The router's OpenVPN server stays enabled until RustDesk, SSH and file transfers have run over WireGuard for a while, then it's turned off.

### Homelab Deployment

The same build, as a faster path that doesn't depend on the ASUS router while OPNsense hardware is pending.

- It uses its own tunnel subnet, separate from the off-site deployment's, so routes and `wg show` output are never ambiguous on a device with tunnels to both.
- The WireGuard kernel module is set to load at boot on every Proxmox node, so the container keeps working after a reboot, migration or restore to another node.
- The backup jobs run in exclude mode, so the container was added to the nightly and weekly backups automatically.

- It runs alongside the ASUS WireGuard, so it uses a different external port.
- It uses NAT like the off-site build. That's fine on the current flat network, but VPN clients appear as the container's address, so a firewall can't tell them apart.
- When OPNsense goes in, WireGuard moves there as described in the [WireGuard VPN Migration](./TODO-wireguard-vpn-deployment-plan.md) plan, where firewall rules can apply per client and per VLAN. The lab container is then retired.

## Validation

### Off-Site

Tested from a remote network:

| Test | Result |
|---|---|
| Handshake and traffic | `wg show` reported a current handshake and growing transfer counters ✅ |
| Reach the remote network | Ping and SSH to hosts behind the container worked, one hop through it ✅ |
| Encryption | A capture on the client's Wi-Fi showed only UDP on the WireGuard port, with no internal addresses or ICMP visible ✅ |
| Throughput, client to site | About 22 Mbps steady with `iperf3`, against about 11 Mbps for the same transfer over the router's OpenVPN ✅ |
| Throughput, site to client | About 11 Mbps, flat, which is the site's internet upload limit |
| External exposure | An `nmap` scan from outside found every common TCP port filtered. The router's OpenVPN port answered the probe and identified itself; the WireGuard port gave no response ✅ |

### Homelab

Tested from outside the network, on a phone hotspot:

| Test | Result |
|---|---|
| Handshake from an outside network | `wg show` reported a current handshake ✅ |
| Split-tunnel profile | Connected, and reached the Homepage dashboard on the LAN in a browser ✅ |
| Full-tunnel profile | Connected ✅ |
| Node reboot, tunnel returns on its own | After rebooting `prox-lab-01`, the WireGuard module loaded and `wg-quick@wg0` started at boot with no manual steps ✅ |

## Findings

- **`wireguard-tools` pulls in a kernel.** By default it installs a full Linux kernel package as a recommendation, which a container never uses. Installing with `--no-install-recommends` avoids it.
- **IP forwarding works in an unprivileged container.** `sysctl --system` prints harmless permission errors for settings a container can't change.
- **The service is `wg-quick@wg0`.** `active (exited)` is its normal state, because the tunnel runs in the kernel.
- **Two VPNs routing the same network conflict on the client.** Disconnect the old one before testing the new one.
- **zsh doesn't treat `#` as a comment** by default, so commented commands copied into the Mac terminal fail.
- **The WireGuard module isn't loaded at boot,** and an unprivileged container can't reliably load it. It's now set in `/etc/modules-load.d/` on every node.
- **A placeholder peer key stops `wg-quick` from starting.** The workstation tunnel is now created first, so its public key is ready for `wg0.conf`.
- **Changing the subnet while the tunnel runs leaves old NAT rules behind,** and the next stop fails. Stop the service before editing `PostUp` and `PostDown`.
- **`sudo -i` swallows lines pasted after it,** so it's run on its own before the key commands.
- **`lsmod` shows a "used by" count of `0` even with tunnels up,** because it only counts other modules. `wg show` is the real check.

The reference guide was corrected for each of these.

## Next Steps

- [ ] Turn off the off-site router's OpenVPN once WireGuard has been stable
- [x] Deploy the homelab container before the trip
- [x] Reboot test on the homelab node
- [ ] Add each device as its own peer, with its own keys
- [ ] Retire the homelab container when WireGuard moves to OPNsense

## Outcome

WireGuard in a dedicated container is deployed at the off-site location and replaces the router's OpenVPN for remote access. It doubled throughput for transfers to the site, its traffic was verified as encrypted on the client's network, and it stays silent to external scans. The same build now provides primary remote access in the homelab.

## Related Documentation

- [WireGuard Server in an LXC Container](../../docs/reference/wireguard/wireguard-lxc-server.md)
- [WireGuard VPN](./02-wireguard-vpn.md)
- [WireGuard VPN Migration](./TODO-wireguard-vpn-deployment-plan.md)
- [Debian LXC Template](../../docs/reference/proxmox/proxmox-debian-lxc-template.md)
