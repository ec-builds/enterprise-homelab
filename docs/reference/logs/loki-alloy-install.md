# Loki and Alloy Installation

## Overview

How to install Loki and Grafana Alloy with Docker Compose, so the syslog that rsyslog collects can be searched in Grafana. rsyslog receives the logs and writes them to files, Alloy reads those files and sends each line to Loki, and Grafana queries Loki.

```text
Network devices and hosts ──syslog──► rsyslog ──► log files ──► Alloy ──► Loki ──► Grafana
```

rsyslog stays the receiver and keeps its own files, so if Alloy or Loki is down, nothing is lost: Alloy picks up from where it stopped. rsyslog is set up in [Centralized Syslog / rsyslog](./rsyslog.md).

Examples use these placeholders:

| Item | Value |
|---|---|
| Monitoring host | `monitor-lab-01`, `10.0.0.70` |
| Project directories | `/opt/docker/loki`, `/opt/docker/alloy` |
| rsyslog log files | `/opt/docker/rsyslog/logs/*.log` |
| Loki | `http://10.0.0.70:3100`, `http://loki:3100` inside the `monitoring` network |
| Alloy web interface | `http://10.0.0.70:12345` |

The Compose and config files are in [configs/docker/loki/](../../../configs/docker/loki/) and [configs/docker/alloy/](../../../configs/docker/alloy/).

## Before You Start

- Docker and Docker Compose are installed, and the `monitoring` network exists (`docker network create monitoring`).
- rsyslog is running and writing files to `/opt/docker/rsyslog/logs`. Check: `ls -l /opt/docker/rsyslog/logs`.

Install Loki first, then Alloy, because Alloy sends to Loki.

## Install Loki

### 1. Create the Project Directory

```bash
sudo mkdir -p /opt/docker/loki/data
sudo chown -R $USER:$USER /opt/docker/loki
cd /opt/docker/loki
```

Loki runs as UID `10001` inside the container. Give it the data folder:

```bash
docker image inspect grafana/loki:3.7.0 --format '{{.Config.User}}'
sudo chown -R 10001:10001 /opt/docker/loki/data
ls -ldn /opt/docker/loki/data
```

Use whatever the first command returns if it's different. Don't use `chmod 777`.

### 2. Create the Configuration

```bash
vi loki-config.yaml
```

Copy [loki-config.yaml](../../../configs/docker/loki/loki-config.yaml) from the repository. The settings that matter:

| Setting | Value | Why |
|---|---|---|
| `auth_enabled` | `false` | Single user, so no tenant ID is needed on each request |
| `storage.filesystem` | `/loki/chunks`, `/loki/rules` | Logs stored on local disk in the data folder |
| `replication_factor`, `kvstore` | `1`, `inmemory` | One Loki instance, not a cluster |
| `schema_config` | `tsdb`, `v13` | The current recommended index format |
| `retention_period` | `30d` | Logs older than 30 days are deleted |
| `compactor.retention_enabled` | `true` | The compactor is what actually deletes old logs. Without it, `retention_period` does nothing |
| `analytics.reporting_enabled` | `false` | Turns off the usage reports Loki sends to Grafana Labs by default |

### 3. Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  loki:
    image: grafana/loki:3.7.0
    container_name: loki
    restart: unless-stopped

    networks:
      - monitoring

    ports:
      - "3100:3100"

    volumes:
      - ./loki-config.yaml:/mnt/config/loki-config.yaml:ro
      - ./data:/loki

    command:
      - "-config.file=/mnt/config/loki-config.yaml"

networks:
  monitoring:
    external: true
```

### 4. Start Loki

```bash
docker compose config
docker compose up -d
docker compose logs --tail 50 loki
```

Wait about 20 seconds, then check that it's ready:

```bash
curl http://localhost:3100/ready
```

It should print `ready`. Right after starting it can say `Ingester not ready: waiting for 15s after being ready`, and the logs can show `empty ring` once; both are normal while it starts. Retry after 20 seconds.

## Install Alloy

### 1. Create the Project Directory

```bash
sudo mkdir -p /opt/docker/alloy/data
sudo chown -R $USER:$USER /opt/docker/alloy
cd /opt/docker/alloy
```

### 2. Create the Configuration

```bash
vi config.alloy
```

```alloy
logging {
  level  = "info"
  format = "logfmt"
}

local.file_match "rsyslog" {
  path_targets = [
    {
      "__path__" = "/var/log/rsyslog/*.log",
      "job"      = "rsyslog",
    },
  ]
}

loki.source.file "rsyslog" {
  targets    = local.file_match.rsyslog.targets
  forward_to = [loki.write.local.receiver]
}

loki.write "local" {
  endpoint {
    url = "http://loki:3100/loki/api/v1/push"
  }
}
```

| Block | What it does |
|---|---|
| `local.file_match` | Finds every `.log` file in the rsyslog folder and labels its lines `job="rsyslog"` |
| `loki.source.file` | Reads the files as they grow and passes each new line on |
| `loki.write` | Sends the lines to Loki, by container name on the `monitoring` network |

Alloy config uses `//` for comments. A `#` comment fails validation with `illegal character U+0023 '#'`.

Check the file before starting:

```bash
docker run --rm \
  -v "$(pwd)/config.alloy:/etc/alloy/config.alloy:ro" \
  grafana/alloy:v1.19.2 \
  validate /etc/alloy/config.alloy
```

No output means the config is valid.

### 3. Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  alloy:
    image: grafana/alloy:v1.19.2
    container_name: alloy
    restart: unless-stopped

    networks:
      - monitoring

    ports:
      - "12345:12345"

    volumes:
      - ./config.alloy:/etc/alloy/config.alloy:ro
      - ./data:/var/lib/alloy/data
      - /opt/docker/rsyslog/logs:/var/log/rsyslog:ro

    command:
      - run
      - --server.http.listen-addr=0.0.0.0:12345
      - --storage.path=/var/lib/alloy/data
      - /etc/alloy/config.alloy

networks:
  monitoring:
    external: true
```

| Line | Why |
|---|---|
| `/opt/docker/rsyslog/logs:/var/log/rsyslog:ro` | rsyslog's files, mounted read-only so Alloy can't change them |
| `./data:/var/lib/alloy/data` | Records how far into each file Alloy has read, so a restart doesn't send lines twice or skip any |
| `12345` | Alloy's web interface, which shows each component and any errors |

### 4. Start Alloy

```bash
docker compose config
docker compose up -d
docker compose logs --tail 50 alloy
```

The logs should show `Alloy is running`, then `start tailing file` once for each rsyslog file.

## Test

| Check | Expected |
|---|---|
| `curl http://localhost:3100/ready` | `ready` |
| `docker exec alloy ls -l /var/log/rsyslog` | The rsyslog `.log` files |
| `http://10.0.0.70:12345` | Every component is healthy |
| The Loki query below | `"status":"success"` and recent log lines |
| In Grafana, **Explore**, Loki, `{job="rsyslog"}` | Recent log lines; see [Grafana Installation](../monitoring/grafana-install.md) to add the data source |
| Send a test message, then search for it | It appears in Grafana within a few seconds |

Query Loki directly, without Grafana:

```bash
curl -sG 'http://localhost:3100/loki/api/v1/query_range' \
  --data-urlencode 'query={job="rsyslog"}' \
  --data-urlencode 'limit=5'
```

Send a test message from any Linux host that forwards to rsyslog, then search for `{job="rsyslog"} |= "loki-test"` in Grafana:

```bash
logger "loki-test from $(hostname)"
```

## Useful LogQL Queries

| Query | Shows |
|---|---|
| `{job="rsyslog"}` | Every collected line |
| `{job="rsyslog", filename="/var/log/rsyslog/<source>.log"}` | One source's file |
| `{job="rsyslog"} \|= "error"` | Lines containing `error` |
| `{job="rsyslog"} != "debug"` | Lines that don't contain `debug` |

Labels like `job` and `filename` select which streams to read, and the `|=` and `!=` filters search inside them. Keep labels to a few stable values. Labels made from changing values, such as IP addresses or message text, slow Loki down badly.

## Update

Update Loki first, then Alloy. For each:

1. Read the release notes for config changes.
2. Change the image tag in `docker-compose.yaml`, and for Alloy in the `validate` command.
3. Run `docker compose pull && docker compose up -d`, then check the logs.
4. Run the [Test](#test) checks, and update the tags in the repository's Compose files.

## Back Up

- The configs (`loki-config.yaml`, `config.alloy`, both Compose files) are in the repository.
- `/opt/docker/loki/data` holds up to 30 days of logs. rsyslog's own files are the longer-term copy, so losing Loki's data loses search history, not the logs.
- `/opt/docker/alloy/data` only records read positions. If it's lost, Alloy rereads the files from the start, which can send old lines again.

## Security

- Loki has `auth_enabled: false` and no login. Anyone who can reach port 3100 can read every log line and push fake ones. Reach it only from the LAN, and consider not publishing port 3100 at all, since Grafana and Alloy reach it over the `monitoring` network.
- The same goes for Alloy's port 12345, which shows its config.
- Raw syslog contains internal addresses, hostnames, MAC addresses and sign-in events. Never publish raw log exports or unredacted screenshots of them.

## Troubleshooting

Check the pipeline in order: rsyslog file, Alloy mount, Alloy component, Loki, Grafana.

| Problem | Likely cause |
|---|---|
| Loki keeps restarting, with `mkdir /loki/rules: permission denied` | The data folder isn't owned by UID `10001`. Run the `chown` in the Loki install step |
| `/ready` says `Ingester not ready` for more than a minute | Check `docker compose logs loki` for errors after `empty ring` |
| Alloy fails with `illegal character U+0023 '#'` | A `#` comment in `config.alloy`. Use `//` |
| Alloy shows no `start tailing file` lines | The rsyslog mount path is wrong, or rsyslog writes somewhere else. Check `docker exec alloy ls -l /var/log/rsyslog` |
| Alloy logs show errors sending to Loki | Loki isn't running, or Alloy and Loki aren't both on the `monitoring` network |
| Grafana finds nothing for `{job="rsyslog"}` | The time range is too short, the data source URL is wrong, or no new lines have arrived since Alloy started |
| Old log lines show up again | Alloy's data folder was deleted or not mounted, so it reread the files |

## Related Documentation

- [Centralized Syslog / rsyslog](./rsyslog.md)
- [rsyslog Forwarding](./rsyslog-forwarding.md)
- [logrotate](./logrotate.md)
- [Grafana Installation](../monitoring/grafana-install.md)
- [Log Monitoring project page](../../../projects/infrastructure-monitoring/log-monitoring.md)
- [Loki: Install with Docker](https://grafana.com/docs/loki/latest/setup/install/docker/)
- [Loki: Retention](https://grafana.com/docs/loki/latest/operations/storage/retention/)
- [Alloy: Run in Docker](https://grafana.com/docs/alloy/latest/set-up/install/docker/)
