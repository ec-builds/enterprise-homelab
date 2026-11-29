# WireGuard: Add a Peer

## Overview

How to add a device, such as a phone, laptop or tablet, to a WireGuard server, and how to remove one. Every device gets its own key pair and its own tunnel address, so any one of them can be revoked without affecting the others. The server is set up in [WireGuard Server in an LXC Container](./wireguard-lxc-server.md).

Examples use these placeholders:

| Item | Value |
|---|---|
| Tunnel subnet | `10.0.100.0/24`, server `10.0.100.1` |
| Remote LAN | `10.0.0.0/24`, DNS `10.0.0.10` |
| Server endpoint | `<ddns-hostname>:51821` |
| New device | `phone`, tunnel address `10.0.100.3` |

There's one server config, `/etc/wireguard/wg0.conf`, with one `[Peer]` block per device. Each device keeps its own client config in its WireGuard app.

## Choose a Method

| Method | Private key created on | Best for |
|---|---|---|
| [QR code from the server](#method-1-qr-code-from-the-server) | The server, then moved to the device by QR code and deleted | Phones and tablets. Nothing to type on the device |
| [Keys created on the device](#method-2-keys-created-on-the-device) | The device. It never leaves it | Laptops, or when the private key should never exist anywhere else |

Never send a client config or private key by email, chat, iCloud or OneDrive. Public keys are safe to send any way.

## Before You Start

Run everything as root in `/etc/wireguard`, starting the root shell on its own line first. A command that starts a new shell swallows the lines pasted after it.

```bash
sudo -i
cd /etc/wireguard
```

Pick the next free tunnel address. This lists the ones already in use:

```bash
grep AllowedIPs wg0.conf
```

## Method 1: QR Code from the Server

### 1. Create the Device's Keys

```bash
umask 077
wg genkey | tee phone.key | wg pubkey > phone.pub
ls -l phone.*
```

`umask 077` makes new files readable by root only, so it has to run first. `wg genkey` creates the private key, `tee` saves it while passing it on, and `wg pubkey` derives the public key. Both files should show `-rw-------`.

### 2. Create the Device's Config

Choose the `AllowedIPs` line for the tunnel type:

| Type | `AllowedIPs` | Add `DNS`? |
|---|---|---|
| Split: remote LAN only | `10.0.0.0/24, 10.0.100.0/24` | Optional |
| Full: all traffic | `0.0.0.0/0, ::/0` | Yes, so DNS lookups go through the tunnel |

Include `::/0` on a full tunnel. Phones on cellular usually have IPv6, which would otherwise bypass the tunnel.

```bash
cat > phone.conf <<EOF
[Interface]
PrivateKey = $(cat phone.key)
Address = 10.0.100.3/32
DNS = 10.0.0.10

[Peer]
PublicKey = $(cat server.pub)
Endpoint = <ddns-hostname>:51821
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
EOF
grep -c 'PrivateKey = .\{40,\}' phone.conf
```

`EOF` is left unquoted so the shell replaces each `$(cat ...)` with the file's contents, which puts the keys in without them being shown or pasted. The `grep` should print `1`, confirming the private key was filled in. A `0` means the key file was missing, so check step 1.

### 3. Show the QR Code

```bash
qrencode -t ansiutf8 < phone.conf
```

The code is drawn in the terminal, so no image file is created. It contains the private key, so don't screenshot or share it. If it won't scan, enlarge the window, or try `-t utf8` or a light terminal theme.

On the device, in the WireGuard app: **+ → Create from QR code**, scan, name the tunnel, and allow the VPN configuration when asked.

### 4. Check the Keys Match

```bash
cat phone.pub
```

This must be identical to the **Public key** shown for the new tunnel in the app. If it isn't, the app's tunnel didn't come from this code. Delete it and scan again.

### 5. Add the Peer to the Server

```bash
cat >> wg0.conf <<EOF

[Peer]
# phone
PublicKey = $(cat phone.pub)
AllowedIPs = 10.0.100.3/32
EOF
systemctl restart wg-quick@wg0
wg show
```

Use `>>` to add to the end of the file. A single `>` would overwrite the whole server config. The `# phone` comment labels the peer, since `wg show` only lists keys. On the server, `AllowedIPs` is the single address this device may use.

### 6. Test and Clean Up

Test from outside the site, for example on cellular with Wi-Fi off. `wg show` should list the new peer with a recent **latest handshake**.

Then delete the temporary files, so the device's private key exists only on the device:

```bash
shred -u phone.key phone.conf phone.pub
```

`shred` overwrites a file before deleting it, so the key can't be recovered from the disk.

## Method 2: Keys Created on the Device

1. In the WireGuard app: **+ → Create from scratch**, or **Add Empty Tunnel** on a Mac, then **Generate keypair**.
2. Fill in the tunnel with the same values as the config in Method 1, step 2: its `Address`, optional `DNS`, and a peer with the server's public key, the endpoint, `AllowedIPs` and `PersistentKeepalive = 25`.
3. Copy the device's **public** key to the server, by AirDrop, a note or the clipboard.
4. Add the peer as in Method 1, step 5, typing the public key in place of `$(cat phone.pub)`.

## Two Tunnels on One Device

A device can have a split and a full tunnel that share one key: copy the whole tunnel, including `PrivateKey`, and change only `AllowedIPs` and `DNS`. Both must show the same public key, and only one can be active at a time. The server needs no extra peer. See [Split and Full Tunnels](./wireguard-lxc-server.md#split-and-full-tunnels).

## Remove a Peer

To find a device's peer block, or match a key from `wg show` to its label:

```bash
grep -n -A2 '# phone' wg0.conf
grep -B1 '<public key>' wg0.conf
```

Delete the device's `[Peer]` block from `wg0.conf`, then restart:

```bash
systemctl restart wg-quick@wg0
wg show
```

The device can no longer connect, even if it still has its config. Delete the tunnel from the device as well if you still have it.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| `cat: phone.key: No such file or directory` | Step 1 didn't run, often because only part of a pasted block ran. Delete the config and start from step 1 |
| `grep -c` prints `0` | The private key is empty. Same fix |
| Files show `-rw-rw-r--` | `umask 077` didn't run first. Delete them and start again |
| Keys in the app and `phone.pub` differ | The app's tunnel wasn't created from this QR code |
| No handshake from the new device | The peer block is missing or has the wrong key, the service wasn't restarted, or you're testing from inside the site's network |

## Related Documentation

- [WireGuard Server in an LXC Container](./wireguard-lxc-server.md)
