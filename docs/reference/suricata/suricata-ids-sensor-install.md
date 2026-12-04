# Suricata IDS Sensor in Docker

Reference guide for running Suricata in Docker as a passive intrusion detection sensor, fed by a switch SPAN port.

> [!NOTE]
> This is a test deployment of IDS on a shared host. Production IDS and IPS are planned on the OPNsense firewall once its hardware is purchased; see the [IDS/IPS Deployment Plan](../../../projects/security-operations/TODO-ids-ips-deployment-plan.md).

> [!WARNING]
> **Draft.** Capture, rules and alerting are validated on the test sensor. The rule update timer, log rotation and reboot recovery aren't yet.

## Overview

Suricata reads a copy of the network's traffic from a dedicated sensor interface and compares it against detection rules. It raises alerts but doesn't block anything, so a fault or overload on the sensor can't affect the network.

```text
switch-lab-01 SPAN (Gi0/1 → Gi0/7)
        │
        ▼
<sensor-if> on monitor-lab-02 (promiscuous, no IP)
        │ AF_PACKET, host networking
        ▼
Suricata container (IDS mode, ET Open rules)
        │
        └── /opt/docker/suricata/logs/
              eve.json    alerts as JSON
              fast.log    alerts, one line each
              stats.log   packets, drops
```

Examples use `monitor-lab-02` as the sensor, `<sensor-if>` for its sensor interface, and `10.0.0.0/24` as the protected network. The Compose file is [`configs/docker/suricata/docker-compose.yaml`](../../../configs/docker/suricata/docker-compose.yaml).

### Why Docker

The sensor shares its host with the NUT UPS server, which runs natively and is the most critical service there. Running Suricata in a container keeps the experiment off the host OS:

- Nothing is installed with `apt`, so system and NUT updates never touch Suricata or its libraries.
- Removing it is `docker compose down` and deleting one folder.
- The image is pinned to an exact version and rolled back by changing the tag.
- The Compose file is versioned in the repo with the lab's other services.

Docker doesn't isolate NUT any more than a native install would. NUT is protected by the container's resource limits, which use the same kernel controls a systemd service would:

| Limit | Setting |
|---|---|
| Memory | `mem_limit` and `memswap_limit` at 1500 MB: a hard cap with no swap |
| CPU | `cpus: 2` and `cpu_shares: 512`, half the default weight |
| Out of memory | `oom_score_adj: 500`: if the host runs low, the kernel stops Suricata first |
| Rules | ET Open with unneeded categories disabled |
| Logging | Alerts and statistics only at first |

Capture needs host networking and the `NET_ADMIN` and `NET_RAW` capabilities, so the container is closer to the host than most. If Docker stops, Suricata stops with it, along with the host's other containers. Network traffic and NUT are unaffected.

## Prerequisites

- Docker and Docker Compose on the sensor host.
- A SPAN session copying the router uplink to the sensor port, and the sensor interface up, promiscuous and without an IP address. See [Cisco IOS SPAN Port Mirroring](../cisco/cisco-span-port-mirroring.md).
- A resource baseline recorded before installing, for comparison afterwards.
- Outbound HTTPS from the host's management interface, to pull the image and download rules.

Confirm the sensor interface is ready:

```bash
ip -br addr show <sensor-if>
ip -d link show <sensor-if> | grep -o 'promiscuity [0-9]*'
```

## Create the Service Folder

```bash
sudo mkdir -p /opt/docker/suricata/{etc,lib,logs}
sudo chown -R "$(id -u):$(id -g)" /opt/docker/suricata
ls -la /opt/docker/suricata
cd /opt/docker/suricata
```

`mkdir -p` creates the service folder and its three subfolders in one step. `chown` hands them from root to the host user, so the configuration and logs can be edited and read without `sudo`. `ls -la` should show that user, not `root`, on all four.

Copy the Compose file from the repo into `/opt/docker/suricata/docker-compose.yaml`, then:

- Replace `<sensor-if>` in `command` with the sensor interface name.
- Set `PUID` and `PGID` to the host user's IDs, from `id -u` and `id -g`, so the files in `etc`, `lib` and `logs` belong to that user.

The three folders are bind mounts beside the Compose file, like the lab's other Docker services, so a backup of the host includes the configuration, rules and logs.

The image is pinned to `jasonish/suricata:8.0.8`. To upgrade, change it to a newer exact patch tag from the [image's Docker Hub tags](https://hub.docker.com/r/jasonish/suricata/tags). The `8.0` tag follows the newest 8.0 patch automatically, and `latest` follows the newest release, so neither is pinned.

## First Start: Default Configuration

On its first start with an empty `./etc`, the image fills it with Suricata's default configuration. This works with a bind mount as well as a Docker volume. If `PUID` and `PGID` aren't set, the files may belong to another user, so edit them with `sudo`:

```bash
sudo docker compose up -d
sleep 20
sudo docker compose logs --tail 30
ls -l etc/
sudo docker compose down
```

`etc/` should now contain `suricata.yaml` and related files. The container is stopped again until the configuration is edited.

## Configure

Back up the default configuration first:

```bash
cp etc/suricata.yaml etc/suricata.yaml.orig
```

Edit `etc/suricata.yaml`. Each setting below already exists in the file; change its value rather than adding a second copy.

### Home Network

```yaml
vars:
  address-groups:
    HOME_NET: "[192.168.0.0/16,10.0.0.0/8,172.16.0.0/12]"
```

`HOME_NET` tells rules which addresses are inside. Keep the default, which covers all private ranges. It already includes `10.0.0.0/24`, and it stays correct if VLANs or other private subnets are added later. Narrow it to specific subnets only if rules need to tell internal networks apart.

### Capture Interface

```yaml
af-packet:
  - interface: <sensor-if>
    threads: 2
    cluster-id: 99
    cluster-type: cluster_flow
    defrag: yes
```

Two threads match the container's two-core limit and leave the rest for the host. Remove or comment out any other `- interface:` entries in the `af-packet` section, apart from the `default` one.

### Rule Location

`suricata-update` writes its combined rule file to `/var/lib/suricata/rules/` inside the container, which is `./lib/rules/` on the host. Check the configuration points there:

```yaml
default-rule-path: /var/lib/suricata/rules
rule-files:
  - suricata.rules
```

### Logging

The default `eve-log` records every connection (`http`, `dns`, `tls`, `flow` and more), which grows the logs quickly. Rather than commenting out its long `types` list, turn it off and add a second, alerts-only `eve-log` above it in `outputs`:

```yaml
outputs:
  # Alerts-only EVE log for the light sensor deployment. The full eve-log
  # below is disabled; add types here, or re-enable it, once disk use is known.
  - eve-log:
      enabled: yes
      filetype: regular
      filename: eve.json
      types:
        - alert:
            tagged-packets: no

  # ... fast and the default eve-log follow
  - eve-log:
      enabled: no
```

Find the default with `grep -n "eve-log" etc/suricata.yaml` and change its `enabled:` to `no`. Leave `fast.log` and `stats.log` enabled as they are; `stats.log` writes counters every 8 seconds by default.

## Rules

### Disable Unneeded Categories

Before the first download, create `etc/disable.conf` with categories that don't apply to the network, for example:

```text
group:emerging-games.rules
group:emerging-chat.rules
group:emerging-icmp_info.rules
```

`suricata-update` reads `/etc/suricata/disable.conf` by default. Single rules can be listed by signature ID, one per line (see [Noisy Alerts](#noisy-alerts)).

### Download the Rules

Start the container, wait for it to finish starting, then download the ET Open rule set inside it:

```bash
sudo docker compose up -d
sleep 10
sudo docker exec suricata id suricata
sudo docker exec -it --user "$(id -u):$(id -g)" suricata suricata-update -f
ls -lh lib/rules/suricata.rules
```

- **Wait before `docker exec`.** On each start, the image's entrypoint changes the container's `suricata` user to the `PUID` and `PGID` in the Compose file. Run `suricata-update` too soon and it fails with `Permission denied` on `suricata.yaml`. `id suricata` should show the host user's IDs.
- **Run it as the numeric IDs**, not `--user suricata`, so it always matches the owner of `etc/` and `lib/`.
- **Use `-it` for manual runs.** Without a terminal, Python buffers the output and the command looks hung until it finishes.
- `-f` forces a fresh download.

`suricata-update` then tests the new rules with `suricata -T` and, if the test passes, loads them into the running Suricata with `reload-rules`, without stopping capture. A failed test leaves the old rules in place. On the test sensor, the summary was:

| | Count |
|---|---|
| Rules in ET Open and the built-in event rules | ~69,600 |
| Enabled | ~53,600 |
| Disabled by `disable.conf` | ~90 |
| Rule file | ~45 MB |

The test and reload take about a minute each, and a few packets may be dropped during the reload. Record the counts; they change with each ET Open release.

### Daily Rule Updates

`/etc/systemd/system/suricata-update.service`:

```ini
[Unit]
Description=Update Suricata rules in the suricata container
Requires=docker.service
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/bin/docker exec --user 1000:1000 suricata suricata-update -f
```

Set `--user` to the `PUID:PGID` in the Compose file. `suricata-update` tests and reloads the rules itself, so no separate reload step is needed.

`/etc/systemd/system/suricata-update.timer`:

```ini
[Unit]
Description=Daily Suricata rule update

[Timer]
OnCalendar=*-*-* 03:30:00
RandomizedDelaySec=15m
Persistent=true

[Install]
WantedBy=timers.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now suricata-update.timer
systemctl list-timers suricata-update.timer
```

The timer runs at 03:30, after the nightly backups.

## Start and Check

`suricata-update` already tested the configuration with the rules. Restart to apply any configuration changes made since, wait for the rules to load, then check:

```bash
sudo docker compose restart
sleep 60
grep -E "rules successfully loaded|rules failed|<sensor-if>|Engine started" logs/suricata.log | tail -n 10
```

The newest lines should show:

- `53592 rules successfully loaded, 0 rules failed` (the count varies);
- `<sensor-if>: creating 2 threads`;
- `Threads created -> W: 2 ... Engine started.`

`suricata.log` keeps every run, so read the last lines. The `drops` figure Suricata logs when a run stops is only meaningful for a run that lasted more than a few minutes.

To test the configuration on its own after editing it, without disturbing the running sensor, use a separate container:

```bash
sudo docker compose run --rm suricata -T -c /etc/suricata/suricata.yaml -v
```

This loads the full rule set a second time, so check `free -h` first.

## Generate a Test Alert

From any device whose traffic crosses the router uplink, such as a laptop on Wi-Fi:

```bash
curl http://testmyids.com
```

The page returns `uid=0(root) gid=0(root) groups=0(root)`, the output of the `id` command run as root, which an ET Open rule flags as a possible compromise. It's harmless. The sensor host itself also works, since its own internet traffic crosses the uplink. (The often-quoted `testmynids.org` is now a parked domain and no longer triggers the rule.) On the sensor:

```bash
grep -v 2200121 /opt/docker/suricata/logs/fast.log | tail -n 5
sudo jq 'select(.event_type=="alert") | {timestamp, src_ip, dest_ip, alert: .alert.signature}' /opt/docker/suricata/logs/eve.json | tail -n 20
```

The alert should name `GPL ATTACK_RESPONSE id check returned root`, with the test device and the test site as source and destination. Install `jq` on the host for the second command if it isn't there: `sudo apt install jq`.

## Check Capacity

```bash
sudo tail -n 40 /opt/docker/suricata/logs/stats.log | grep -E 'capture.kernel_(packets|drops)'
sudo docker stats suricata --no-stream
free -h
sudo du -sh /opt/docker/suricata/logs
```

- `capture.kernel_drops` should stay under 1% of `capture.kernel_packets`. `stats.log` leaves out counters that are zero, so no `kernel_drops` line means no drops. Rising drops mean the sensor can't keep up: reduce rules or threads, or raise the memory cap if there's headroom.
- `docker stats` shows memory against the 1500 MB limit.
- Record the figures in the deployment plan's baseline table.

## Log Rotation

The container doesn't rotate its own logs. Rotate them on the host with `/etc/logrotate.d/suricata-docker`:

```text
/opt/docker/suricata/logs/*.log /opt/docker/suricata/logs/*.json {
    daily
    rotate 14
    compress
    delaycompress
    missingok
    notifempty
    sharedscripts
    postrotate
        /usr/bin/docker kill --signal=HUP suricata > /dev/null 2>&1 || true
    endscript
}
```

The `HUP` signal makes Suricata reopen its log files after rotation. Test the rule without rotating anything:

```bash
sudo logrotate --debug /etc/logrotate.d/suricata-docker
```

## Forward Alerts to Loki

Planned: ship `eve.json` to Loki so alerts can be searched and graphed in Grafana alongside the other logs. Grafana Alloy on the sensor reads `/opt/docker/suricata/logs/eve.json`, mounted read-only, and labels it `job="suricata"`. Setup follows [Loki and Alloy Installation](../logs/loki-alloy-install.md), with Loki on the monitoring host as the destination.

## Stop or Remove

Stopping Suricata has no effect on network traffic or NUT:

```bash
cd /opt/docker/suricata
sudo docker compose down
sudo systemctl disable --now suricata-update.timer
```

To remove it entirely, also delete `/opt/docker/suricata`, the two `suricata-update` systemd files and `/etc/logrotate.d/suricata-docker`, then `sudo systemctl daemon-reload`.

## Troubleshooting

### No Alerts and No Packets

- Check `capture.kernel_packets` in `stats.log` is rising. If not, Suricata isn't receiving traffic.
- Confirm the interface name matches `<sensor-if>` exactly, in both `command` and the `af-packet` section.
- Confirm traffic reaches the interface: `sudo tcpdump -i <sensor-if> -n -c 10`.
- Check `sudo docker compose logs` for capture or permission errors. Capture needs `network_mode: host` and the `NET_ADMIN` and `NET_RAW` capabilities.

### Packets but No Test Alert

- Confirm the test device's traffic crosses the router uplink. Traffic between two hosts on the switch isn't mirrored.
- Check the rule is loaded: `grep -c 'id check returned root' /opt/docker/suricata/lib/rules/suricata.rules`.
- Check `HOME_NET` covers the test device.

### Permission Denied from suricata-update

- `docker exec` ran before the entrypoint had changed the `suricata` user's IDs. Wait 10 seconds after starting, check `sudo docker exec suricata id suricata`, and run it with `--user "$(id -u):$(id -g)"`.

### Noisy Alerts

- `SURICATA Ethertype unknown` (2200121) every few seconds, with a raw packet to `01:80:C2:00:00:0E` and ethertype `88 CC`, is LLDP from the device on the mirrored port. Suricata doesn't decode LLDP. Add `2200121` to `etc/disable.conf` and run `suricata-update` again.
- For a rule that's useful in general but noisy for one host pair, suppress it for those addresses in `etc/threshold.config` instead of disabling it everywhere.

### Container Restarts

- `sudo docker inspect suricata --format '{{.State.OOMKilled}}'` returns `true` if it hit the memory cap. Disable more rule categories, or raise `mem_limit` if `free -h` shows headroom.
- `sudo docker compose logs --tail 50` shows startup errors.

### Rule Load Errors

- `sudo docker compose run --rm suricata -T -c /etc/suricata/suricata.yaml -v` names the failing rule or setting.

## Validation Checklist

- [x] Image pinned to an exact release tag
- [x] Configuration test passes
- [x] Suricata running with AF_PACKET threads on the sensor interface
- [x] `capture.kernel_packets` rising in `stats.log`
- [x] Test alert appears in `fast.log`
- [x] Test alert appears in `eve.json`
- [ ] Kernel drops under 1% of captured packets over several days
- [ ] Memory below the 1500 MB limit; NUT and Uptime Kuma unaffected
- [ ] Rule update timer runs and reloads rules
- [ ] Log rotation verified
- [ ] Container and sensor interface come back after a reboot

## Related Documentation

- [IDS/IPS Deployment Plan](../../../projects/security-operations/TODO-ids-ips-deployment-plan.md)
- [Cisco IOS SPAN Port Mirroring](../cisco/cisco-span-port-mirroring.md)
- [Loki and Alloy Installation](../logs/loki-alloy-install.md)
- [NUT Server Installation](../nut/nut-server-installation.md)
