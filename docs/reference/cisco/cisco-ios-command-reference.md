# Cisco IOS Command Reference

Quick reference for common Cisco IOS commands on the lab's Catalyst switch, from read-only checks to hardening and VLAN preparation.

Examples use `switch-lab-01` and its ports from the [port map](../../../projects/network-infrastructure/06-port-map.md). Commands were written for a Catalyst 3560CG on IOS 15; other models and versions may differ slightly.

## Quick Summary

| Category | Task | Command |
|----------|------|---------|
| Ports | Port status and speed | `show interfaces status` |
| Ports | Port descriptions | `show interfaces description` |
| Ports | Errors per port | `show interfaces counters errors` |
| Ports | One port in detail | `show interfaces gi0/2` |
| Addresses | MAC addresses per port | `show mac address-table` |
| Addresses | Management IP | `show ip interface brief` |
| VLANs | VLANs and their ports | `show vlan brief` |
| VLANs | Trunk ports | `show interfaces trunk` |
| System | Version and uptime | `show version` |
| System | Hardware and serials | `show inventory` |
| System | Temperature and power | `show env all` |
| System | PoE use per port | `show power inline` |
| Logs | Local log buffer | `show logging` |
| Time | Clock and NTP | `show clock detail`, `show ntp status` |
| Mirroring | SPAN sessions | `show monitor session all` |
| Config | Running config | `show running-config` |
| Config | One section | `show running-config \| section line vty` |
| Config | Save | `copy running-config startup-config` |
| Safety | Scheduled reboot | `reload in 10` |
| Safety | Cancel it | `reload cancel` |

## Modes

| Prompt | Mode | Enter with | Leave with |
|---|---|---|---|
| `switch-lab-01>` | User EXEC | Log in | `exit` |
| `switch-lab-01#` | Privileged EXEC | `enable` | `disable` |
| `switch-lab-01(config)#` | Global configuration | `configure terminal` | `end` or Ctrl+Z |
| `switch-lab-01(config-if)#` | Interface configuration | `interface gi0/2` | `exit`, or `end` to leave config mode |

Typing another `interface` line in interface mode moves straight to that interface. No `exit` is needed in between.

Commands can be shortened to any unique prefix (`sh int status`), and `?` lists the options at any point. Some commands need an argument on certain IOS versions: `show monitor` returns "Incomplete command" where `show monitor session all` works.

## Ports

```text
show interfaces status
show interfaces description
show interfaces gi0/2
show interfaces counters errors
clear counters gi0/2
```

- `show interfaces status` truncates the description to about 18 characters. Lead descriptions with the device name.
- `status` values: `connected`, `notconnect` (no link, such as a sleeping printer), `monitoring` (a SPAN destination), `err-disabled` (shut down by a protection feature).
- Rising CRC or input errors usually mean a bad cable or port.
- A modest `OutDiscards` count on the router uplink is normal: several 1 Gb/s ports bursting toward one 1 Gb/s uplink briefly overflow its output buffer. Watch for it climbing quickly, not for it being non-zero.

### Label a Port

```text
configure terminal
 interface gi0/2
  description PROX-LAB-01 - Proxmox node
end
```

The description is also exposed over SNMP as `ifAlias`, so monitoring can show device names instead of port numbers.

### Bounce a Port

```text
configure terminal
 interface gi0/9
  shutdown
  no shutdown
end
```

### Err-disabled Ports

```text
show interfaces status err-disabled
show errdisable recovery
```

Fix the cause, then bounce the port.

## Addresses and Neighbors

```text
show mac address-table
show mac address-table interface gi0/2
show mac address-table address <mac>
show ip interface brief
show cdp neighbors
```

A Proxmox node's port shows several MAC addresses: the host and each running VM. Proxmox gives VM network cards addresses starting `bc24.11`, so they're easy to pick out. The router uplink shows every device reached through the router, such as Wi-Fi clients. A SPAN destination port learns no addresses. Cross-check the table against the port map when something has been moved.

`show cdp neighbors` lists only devices that speak Cisco Discovery Protocol, so it's empty when the neighbors are a consumer router and Linux hosts.

## System Health

```text
show version
show inventory
show env all
show power inline
show processes cpu sorted | exclude 0.00
show logging
```

- `show version` gives the IOS version, uptime and last reload reason, which are useful before planning an upgrade. After a power cut, the reload reason shows as `Unknown reason` with `Last reset from power-on`.
- The keyword is `env`: `show environment all` returns "Invalid input" on the 3560CG. `show env temperature` and `show env power` show each part separately. The switch is fanless, so watch the temperature in hot weather.
- `| exclude 0.00` hides idle processes. On this switch family, `Hulc LED Process` taking around 10% CPU is normal.
- `show power inline` lists PoE budget and use. Only the eight access ports supply PoE.

## Time

```text
show clock detail
show ntp status
show ntp associations
```

Accurate time matters for syslog timestamps in Loki. The switch has no battery-backed clock, so log entries from early in a boot carry a placeholder date until NTP syncs.

In `show ntp associations`, `*` marks the server in use, `+` a candidate, and `reach 377` means the last eight polls all succeeded.

To set it:

```text
configure terminal
 clock timezone PST -8 0
 clock summer-time PDT recurring
 ntp server <ntp-server-1>
 ntp server <ntp-server-2>
end
```

Use at least two servers from the same provider, so one can drop out without the clock drifting.

## Safety Net for Changes

Schedule a reboot before any change that could cut off access, especially remotely:

```text
reload in 10
```

At `Proceed with reload? [confirm]`, press Enter on its own. The prompt reads a single key: anything other than Enter or `y` cancels it, including the first letter of a command typed too early. Check it was scheduled:

```text
show reload
```

Make the change and confirm access still works, then:

```text
reload cancel
show reload
```

`reload cancel` prints `SHUTDOWN ABORTED`, and `show reload` then reports `No reload is scheduled.`

If the change locks you out, the switch reboots after 10 minutes into the saved startup configuration. Don't save the risky change until it's confirmed.

### Configuration Archive

Keep a copy of the configuration on flash each time it's saved, in its own directory:

```text
mkdir flash:backup
configure terminal
 archive
  path flash:backup/config-
  write-memory
  maximum 10
end
copy running-config startup-config
```

Press Enter at `Create directory filename [backup]?`. A copy is written each time the configuration is saved, up to 10, after which the oldest is replaced. Names include a timestamp, for example `flash:backup/config-Dec--3-14-57-43.040-0`, and each copy is only a few KB.

The separate directory matters: the top level of flash holds the startup configuration (`config.text`) and the IOS image. Archive copies kept at the top level would sit next to `config.text`, one Tab-completion away from deleting it during cleanup.

```text
show archive
dir flash:backup
show archive config differences nvram:startup-config system:running-config
```

### Deleting Files on Flash

```text
dir flash:
delete flash:backup/<file>
```

`delete` asks twice: press Enter at each prompt, after checking the file name it shows. Never delete `config.text`, `private-config.text`, `multiple-fs` or the IOS image directory.

The `differences` command compares the saved and running configurations, which shows anything changed but not yet saved.

To roll back:

```text
configure replace flash:<archive-file> list
```

`configure replace` applies the archived configuration straight away and lists the commands it ran. Schedule `reload in 10` before using it.

## Hardening

Run `reload in 10` first, and save only after confirming access from a second session. At `System configuration has been modified. Save?`, answer `no`.

### Check Current Settings Without Showing Secrets

Filter out password lines, and count the rest instead of printing them:

```text
show running-config | section line | exclude password|secret
show running-config | include ip http|service password|banner|login
show running-config | count ^enable secret
show running-config | count ^enable password
show running-config | count ^username .* secret 5
```

`enable secret` and user `secret` lines show only a hash, but `enable password` and line `password` entries show in plain text unless `service password-encryption` is on, and even then only as reversible type 7.

### Login Banner

The login banner shows before the password prompt, to anyone who connects. Enterprise banners state that the system is for authorized users only, that activity is monitored and logged, that use means consent to monitoring, and that misuse can lead to penalties. They avoid "welcome", and leave out anything useful to an attacker: hostname, model, organization and contacts.

```text
configure terminal
 banner login #
*****************************************************************
*                        NOTICE                                 *
*                                                               *
*  This system is for the use of authorized users only.         *
*  All activity on this system is monitored and logged.         *
*  By accessing this system, you consent to this monitoring.    *
*  Unauthorized access or use is prohibited and may result in   *
*  disciplinary action and civil or criminal penalties.         *
*                                                               *
*  Disconnect now if you are not an authorized user.            *
*****************************************************************
#
end
```

The text can't contain the delimiter (`#` here). Keep lines under 80 characters.

Put the text on its own line between the delimiters. On a single line, the banner has no trailing line break, and an SSH client prints its password prompt over the start of it.

```text
show running-config | begin banner login
```

`| section banner` shows only the first line, because banner text isn't indented.

### Exec Banner

The exec banner shows only after a successful login, so it can hold internal details: the switch name, model, and an operational reminder. `$(hostname)` is replaced with the switch's name.

```text
configure terminal
 banner exec #
=================================================================
 LOGIN SUCCESSFUL
 Switch: $(hostname)
 Model:  Cisco Catalyst WS-C3560CG-8PC-S
 Role:   Lab core switch
=================================================================
 CHANGE PROCEDURE
   1. reload in 10      Press Enter alone at [confirm]
   2. Make the change
   3. Test from a second SSH session
   4. reload cancel
   5. copy running-config startup-config
      A copy is archived to flash:backup/ on every save

 ROLLBACK
   show archive
   reload in 10, then:
   configure replace flash:backup/<file> list
=================================================================
#
end
```

Keep it current when procedures or ports change, and never put credentials in it: banners are stored in the configuration and end up in every backup.

### Console Login

```text
configure terminal
 line con 0
  login local
end
```

Without it, anyone with a console cable gets a prompt. With it, the console asks for a local username and password, like SSH.

### Session Timeouts

```text
configure terminal
 line con 0
  exec-timeout 10 0
 line vty 0 15
  exec-timeout 10 0
end
```

10 minutes is the IOS default, so `exec-timeout 10 0` doesn't appear in the running configuration. The running configuration hides settings left at their defaults.

### Brute-Force Protection

```text
configure terminal
 login block-for 120 attempts 5 within 60
 login on-failure log
end
```

After 5 failed logins within 60 seconds, logins are blocked for 120 seconds, including your own. `show login` shows the settings and the current state.

### Unused Services

```text
configure terminal
 no ip http server
 no ip http secure-server
 service password-encryption
end
```

### SSH

```text
configure terminal
 ip ssh version 2
 ip ssh dh min size 2048
end
show ip ssh
```

### Password Hashing

Type 5 (MD5) hashes are old and crackable. Check for type 9 (scrypt) support inside configuration mode, since at the `#` prompt `enable` means something else:

```text
configure terminal
 enable algorithm-type ?
end
```

If `scrypt` is listed, re-set the enable secret and each local user:

```text
configure terminal
 enable algorithm-type scrypt secret <enable-password>
 username <admin-user> privilege 15 algorithm-type scrypt secret <login-password>
end
show running-config | count secret 9
show running-config | count secret 5
```

Use different passwords for the enable secret and the login. Keep `privilege 15` on the admin user. The passwords are typed in plain text and stored as hashes, but they stay in the session's command history, so log out with `exit` when done.

### Unused Ports

```text
configure terminal
 vlan 999
  name UNUSED
 interface gi0/10
  description UNUSED
  switchport mode access
  switchport access vlan 999
  shutdown
end
```

Run `no shutdown` and set the right VLAN before using the port.

### Avoid on Hypervisor Ports

- `switchport port-security`: a Proxmox node carries many VM MAC addresses, and the port would be shut down.
- BPDU guard on the router uplink, until the network design is settled.

## VLAN Preparation

Create planned VLANs in the switch's database without assigning ports. Traffic doesn't change.

```text
configure terminal
 vlan 10
  name MGMT
 vlan 20
  name TRUSTED
 vlan 30
  name SERVERS
 vlan 40
  name IOT
 vlan 50
  name GUEST
end
show vlan brief
```

IDs follow the [VLAN implementation plan](../../../projects/network-security/TODO-vlan-implementation-plan.md). Moving ports and configuring the trunk to the firewall comes with the segmentation work.

```text
show interfaces trunk
```

This stays empty until a port is configured as a trunk.

## Saving

```text
copy running-config startup-config
```

Press Enter to accept the default `startup-config` name. `Building configuration... [OK]` confirms the save. `write memory` does the same.

## Related Documentation

- [Port Map](../../../projects/network-infrastructure/06-port-map.md)
- [Cisco Switch Console Connection](./cisco-switch-console-connection.md)
- [Cisco Switch SSH Configuration](./cisco-switch-ssh-config.md)
- [Cisco IOS Remote Syslog Forwarding](./cisco-syslog-forwarding.md)
- [Cisco IOS SPAN Port Mirroring](./cisco-span-port-mirroring.md)
- [Cisco Switch Factory Reset](./cisco-switch-factory-reset.md)
