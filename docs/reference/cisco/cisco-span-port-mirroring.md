# Cisco IOS SPAN Port Mirroring

Reference guide for copying switch traffic to an IDS sensor with a local SPAN (Switched Port Analyzer) session on a Cisco Catalyst switch.

## Overview

A SPAN session copies the traffic on one or more source ports to a destination port. A sensor connected to the destination port sees that traffic without being in its path, so it can't slow or interrupt it.

```text
Router ──── Gi0/1 (source) ──── switch-lab-01 ──── other lab hosts
                                     │
                                     │ copy of Gi0/1 traffic
                                     ▼
                             Gi0/7 (destination)
                                     │
                                     ▼
                     monitor-lab-02 sensor interface (no IP)
                                     │
                                     ▼
                                IDS (Suricata)
```

Examples use `switch-lab-01`, the router uplink on `Gi0/1`, and the sensor interface of `monitor-lab-02` on `Gi0/7`. See the [port map](../../../projects/network-infrastructure/06-port-map.md).

## Prerequisites

- Administrative access to the switch (see [Cisco Switch SSH Configuration](./cisco-switch-ssh-config.md))
- A free switch port for the destination, cabled to the sensor
- A sensor interface that is up and has no IP address
- A second interface on the sensor for its own management traffic, because the destination port stops passing normal traffic

## Choose the Source

| Source | Sees | Trade-off |
|---|---|---|
| The router uplink port | Everything entering or leaving the network | Misses traffic between lab hosts |
| A whole VLAN | Traffic between every host on the VLAN as well | Backups and VM migrations can exceed the destination port's 1 Gb/s, so the switch drops copied packets, and the sensor has far more to process |

Start with the router uplink. It covers the traffic an IDS cares about most, internet-bound and inbound, and stays well within one port's capacity.

## Review Existing Sessions

```text
show monitor session all
show interfaces gi0/7 status
```

`show monitor session all` should return no sessions. If one exists, check what it's for before reusing its session number.

The destination port should be connected. Before SPAN is configured, its counters show almost nothing received, because the sensor interface sends no traffic of its own.

## Configure the Session

```text
configure terminal
 interface gi0/7
  description IDS sensor - SPAN destination
 exit
 interface gi0/1
  description Uplink to router
 exit
 monitor session 1 source interface gi0/1 both
 monitor session 1 destination interface gi0/7
end
```

- `both` copies traffic received and sent on the source port.
- The destination port stops forwarding normal traffic and doesn't take part in spanning tree. Only use a port reserved for the sensor.
- By default the destination port doesn't accept traffic from the sensor, which is what a passive IDS needs.

## Verify on the Switch

```text
show monitor session 1
show interfaces gi0/7
```

`show monitor session 1` lists the source port, the direction (`Both`) and the destination port.

On `show interfaces gi0/7`, the output rate rises to roughly the traffic level of the source port, because the switch is now sending the copy out of the destination port.

## Prepare the Sensor Interface

### Identify the Interface

A SPAN destination port learns no MAC addresses, so the switch can't show which sensor interface is cabled to it. Find it on the sensor instead:

```bash
ip -br link
ip -br addr
```

The management interface has the IP address. Candidates for the sensor are the Ethernet interfaces with no address. Bring them up and check which gets a link:

```bash
sudo ip link set <candidate-1> up
sudo ip link set <candidate-2> up
sleep 10
cat /sys/class/net/<candidate-1>/carrier /sys/class/net/<candidate-2>/carrier
sudo dmesg | grep -i 'link is up' | tail
```

The cabled interface reports `1`, and `dmesg` shows `Link is up at 1000 Mbps`. Gigabit links can take several seconds to come up, so wait before concluding there's no link. Take the others back down.

### Enable Promiscuous Mode

Replace `<sensor-if>` with the interface found above.

```bash
sudo ip link set <sensor-if> up promisc on
ip -d link show <sensor-if> | grep -o 'promiscuity [0-9]*'
```

Promiscuous mode lets the interface accept frames addressed to other hosts, which is all the mirrored traffic.

### Make It Persistent

On Debian with ifupdown (check that `NetworkManager` and `systemd-networkd` are inactive), give the sensor its own file, so the management interface's configuration isn't touched:

```bash
sudo tee /etc/network/interfaces.d/<sensor-if>-ids-sensor > /dev/null <<'EOF'
# IDS sensor: receives mirrored traffic from the switch SPAN port. No IP address.
auto <sensor-if>
iface <sensor-if> inet manual
    up ip link set dev $IFACE up promisc on
    down ip link set dev $IFACE promisc off down
EOF
```

This relies on `source /etc/network/interfaces.d/*` in `/etc/network/interfaces`, which Debian includes by default. `inet manual` brings the link up without an address.

Disable IPv6 on it, so it doesn't configure a link-local address, then apply both:

```bash
echo 'net.ipv6.conf.<sensor-if>.disable_ipv6 = 1' | sudo tee /etc/sysctl.d/90-ids-sensor.conf
sudo sysctl --system | grep <sensor-if>
sudo ifup <sensor-if>
ip -br addr show <sensor-if>
```

The interface shows `UP` with no addresses at all.

## Verify Mirrored Traffic

```bash
sudo tcpdump -i <sensor-if> -n -c 30
```

Every packet captured on the sensor interface was copied by the switch, since the sensor's own traffic uses its management interface.

When the admin workstation is on Wi-Fi behind the router, its SSH session to the sensor crosses the router uplink and is mirrored too, filling the capture. Exclude it to see the rest:

```bash
sudo tcpdump -i <sensor-if> -n -c 30 'not broadcast and not multicast and not port 22'
```

Expect a mix of traffic crossing the router uplink: HTTPS to the internet, DNS queries from Wi-Fi clients to the domain controllers, syslog from the router, NTP and DNS-over-HTTPS from the DNS servers.

With only the router uplink as the source, traffic between two hosts on the switch (a hypervisor and the NAS, for example) doesn't cross the mirrored port and doesn't appear.

If only broadcasts appear, the session isn't copying the source. See Troubleshooting.

## Save the Configuration

```text
copy running-config startup-config
```

## Remove the Session

```text
configure terminal
 no monitor session 1
end
copy running-config startup-config
```

The destination port returns to a normal switch port.

## Troubleshooting

### `show monitor` Returns "Incomplete command"

Some IOS versions need a session argument. Use `show monitor session all` or `show monitor session 1`.

### tcpdump Shows Only Broadcasts

- Check `show monitor session 1` lists the expected source and destination ports.
- Confirm the source port is the one carrying the traffic, using the port map or `show mac address-table`.
- Confirm the sensor interface is in promiscuous mode: `ip -d link show <sensor-if>` shows `promiscuity 1` or higher.

### tcpdump Shows Nothing

- Check the cable and that the destination port is up: `show interfaces gi0/7 status`.
- Check the sensor interface is up: `ip -br link show <sensor-if>`.

### The Sensor Lost Its Network Connection

The session's destination is the sensor's management port. Remove the session, then recreate it with the port reserved for the sensor interface.

## Security Considerations

- The sensor interface has no IP address, so it can't be reached through the mirrored segment.
- Mirrored traffic includes everything crossing the source port. Treat the sensor and its logs as sensitive.
- Leave ingress disabled on the destination port, so the sensor can't inject traffic onto the network.

## Validation Checklist

- [x] `show monitor session all` reviewed before configuring
- [x] Session lists the expected source, direction and destination
- [x] Destination port shows `monitoring` in `show interfaces status`
- [x] Sensor interface is up, promiscuous and has no IP address
- [x] tcpdump on the sensor shows traffic between other hosts and the internet
- [x] Sensor interface settings persist after a reboot
- [x] Running configuration saved to startup configuration

## Reference Configuration

```text
interface GigabitEthernet0/1
 description Uplink to router
!
interface GigabitEthernet0/7
 description IDS sensor - SPAN destination
!
monitor session 1 source interface Gi0/1 both
monitor session 1 destination interface Gi0/7
```

## Related Documentation

- [Port Map](../../../projects/network-infrastructure/06-port-map.md)
- [Cisco Switch SSH Configuration](./cisco-switch-ssh-config.md)
- [Cisco IOS Remote Syslog Forwarding](./cisco-syslog-forwarding.md)
- [IDS/IPS Deployment Plan](../../../projects/security-operations/TODO-ids-ips-deployment-plan.md)
