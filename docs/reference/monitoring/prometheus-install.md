# Prometheus Installation

## Overview

How to install Prometheus with Docker Compose, add scrape targets, and check that it's collecting. Prometheus pulls metrics from exporters over HTTP on a schedule and stores them in its own time-series database. Grafana then queries it; see [Grafana Installation](./grafana-install.md).

```text
node_exporter, SNMP Exporter, cAdvisor ──scrape──► Prometheus (monitor-lab-01:9090) ──► Grafana
```

What each exporter does, and how the pieces fit, is in [Monitoring Services Reference](../docker/docker-monitoring-services-reference.md).

Examples use these placeholders:

| Item | Value |
|---|---|
| Monitoring host | `monitor-lab-01`, `10.0.0.70` |
| Project directory | `/opt/docker/prometheus` |
| Web interface | `http://10.0.0.70:9090` |
| Docker network | `monitoring`, shared with Grafana, Loki, Alloy and the exporters |
| A Linux host with node_exporter | `10.0.0.60:9100` |

The Compose file is [configs/docker/prometheus/docker-compose.yaml](../../../configs/docker/prometheus/docker-compose.yaml), and a full example config with every job type is [example-prometheus.yaml](../../../configs/docker/prometheus/example-prometheus.yaml).

## Before You Start

- Docker and Docker Compose are installed; see [Docker Installation](../docker/docker-installation.md).
- The `monitoring` network exists. Create it once per host; every monitoring container joins it, so they can reach each other by container name:

```bash
docker network ls | grep monitoring || docker network create monitoring
```

## Create the Project Directory

```bash
sudo mkdir -p /opt/docker/prometheus/data
sudo chown -R $USER:$USER /opt/docker/prometheus
cd /opt/docker/prometheus
```

Prometheus runs as the `nobody` user inside the container, so it can't write to a data folder owned by your user. Check the image's user, then give the data folder to it:

```bash
docker image inspect prom/prometheus:v3.15.0 --format '{{.Config.User}}'
sudo chown -R 65534:65534 /opt/docker/prometheus/data
```

The first command prints `nobody`, which is UID `65534`. Use whatever it returns if it's different. Don't use `chmod 777`.

## Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  prometheus:
    image: prom/prometheus:v3.15.0
    container_name: prometheus
    restart: unless-stopped

    networks:
      - monitoring

    ports:
      - "9090:9090"

    volumes:
      - ./prometheus.yaml:/etc/prometheus/prometheus.yml:ro
      - ./data:/prometheus

networks:
  monitoring:
    external: true
```

| Line | Why |
|---|---|
| `./prometheus.yaml:/etc/prometheus/prometheus.yml:ro` | The host file can end in `.yaml`, but Prometheus looks for `prometheus.yml` inside the container |
| `./data:/prometheus` | The time-series database, kept outside the container |
| `external: true` | Uses the existing `monitoring` network instead of creating a new one |

## Create the Configuration

```bash
vi prometheus.yaml
```

Start with Prometheus scraping itself and the node_exporter hosts, one job per group of hosts:

```yaml
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: "prometheus"
    static_configs:
      - targets:
          - "localhost:9090"
        labels:
          host: "prometheus"

  - job_name: "node-exporter-proxmox"
    static_configs:
      - targets:
          - "prox-lab-01.lab.example.com:9100"
        labels:
          host: "prox-lab-01"

  - job_name: "node-exporter-vm"
    static_configs:
      - targets:
          - "docker-lab-01.lab.example.com:9100"
        labels:
          host: "docker-lab-01"
```

| Setting | Meaning |
|---|---|
| `scrape_interval: 15s` | How often every target is scraped |
| `evaluation_interval: 15s` | How often alert rules are checked. It has no effect until rules are added; see [Add Alert Rules](#add-alert-rules) |
| `job_name` | Groups targets, for example Proxmox hosts and VMs separately, so dashboards can filter by job |
| `targets` | `host:port` of each exporter, by DNS name or IP. Containers on the `monitoring` network can use the container name, for example `snmp-exporter:9116` |
| `labels: host` | A short, readable name for each target, used in dashboards instead of the full address |

Exporters that need extra settings, such as SNMP Exporter and Blackbox Exporter, use `relabel_configs`. Copy those jobs from [example-prometheus.yaml](../../../configs/docker/prometheus/example-prometheus.yaml) rather than writing them by hand.

Check the config before starting:

```bash
docker run --rm \
  -v "$(pwd)/prometheus.yaml:/etc/prometheus/prometheus.yml:ro" \
  --entrypoint promtool \
  prom/prometheus:v3.15.0 \
  check config /etc/prometheus/prometheus.yml
```

It should end with `SUCCESS`.

## Start Prometheus

```bash
docker compose config
docker compose up -d
docker compose ps
docker compose logs --tail 50 prometheus
```

The logs should include `Server is ready to receive web requests.`

## Test

| Check | Expected |
|---|---|
| `curl -s http://localhost:9090/-/ready` | `Prometheus Server is Ready.` |
| `http://10.0.0.70:9090/targets` | Every target is **UP**. A **DOWN** target shows the error next to it |
| **Query** page, run `up` | One result per target, value `1` |
| **Query** page, run `node_load1` | A value for each node_exporter host |
| `docker compose down && docker compose up -d`, then query `up` over the last hour | The graph has no gap before the restart, so the data folder is persistent |

## Add or Change Targets

1. Add the target to `prometheus.yaml`.
2. Check it with the `promtool` command above.
3. Restart Prometheus to load it:

```bash
docker compose restart prometheus
```

4. Check **Status → Target health** for the new target.

Prometheus only reloads its config on a restart, or on a `SIGHUP` (`docker kill -s HUP prometheus`), which reloads without stopping collection.

## Add Alert Rules

Prometheus only collects until it has rules. A rules file holds conditions such as "a target has been down for 5 minutes"; Prometheus checks them every `evaluation_interval` and sends any that are true to Alertmanager, which delivers the notification. Without rules, nothing alerts from Prometheus, though dashboards and queries work normally.

When Alertmanager is deployed:

1. Create the folder: `mkdir /opt/docker/prometheus/rules`.
2. Mount it by adding `- ./rules:/etc/prometheus/rules:ro` under `volumes` in `docker-compose.yaml`.
3. Add to `prometheus.yaml`:

```yaml
alerting:
  alertmanagers:
    - static_configs:
        - targets:
            - alertmanager:9093

rule_files:
  - "/etc/prometheus/rules/*.yaml"
```

4. Put rule files in the folder. [example-test-alert.yaml](../../../configs/docker/prometheus/example-test-alert.yaml) is a test rule that's always true, for checking delivery end to end; delete it after the test.
5. Run `docker compose up -d`, then check **Status → Rule health** and **Alerts**.

## Update Prometheus

1. Read the release notes for anything that changes the config or storage.
2. Change the image tag in `docker-compose.yaml`, and in the `promtool` command.
3. Pull and recreate:

```bash
docker compose pull
docker compose up -d
docker compose logs --tail 50 prometheus
```

4. Check **Status → Target health**, and update the tag in the repository's Compose file.

## Back Up

The data folder holds the metrics history, and `prometheus.yaml` (plus `rules/` once alerting is added) holds the configuration. The config is the part that matters: it's sanitized into the repository, and metrics history can be rebuilt by collecting again. A backup of the monitoring host's VM covers both.

Prometheus keeps 15 days of data by default. To change it, add `--storage.tsdb.retention.time=30d` to the container's `command`, along with the default `--config.file=/etc/prometheus/prometheus.yml` and `--storage.tsdb.path=/prometheus` arguments.

## Security

- Prometheus has no login. Anyone who can reach port 9090 can query every metric, which reveals hostnames, addresses and what's running. Reach it only from the LAN or over the VPN.
- Don't put credentials in `prometheus.yaml` if the file goes into the repository. SNMP credentials stay in SNMP Exporter's own config; see [SNMP Exporter Reference](./snmp-exporter-reference.md).

## Troubleshooting

| Problem | Likely cause |
|---|---|
| The container keeps restarting, with `permission denied` on `/prometheus` | The data folder isn't owned by the container's user. Run the `chown` in [Create the Project Directory](#create-the-project-directory) |
| `network monitoring declared as external, but could not be found` | Create the network: `docker network create monitoring` |
| A target is **DOWN** with `connection refused` | The exporter isn't running, or it listens on a different port |
| A target is **DOWN** with `context deadline exceeded` | A firewall blocks the port, or the address is wrong |
| A container-name target is **DOWN** with `no such host` | That container isn't on the `monitoring` network. Use its IP address, or add it to the network |
| Logs repeat `Error sending alert` for `alertmanager:9093` | The `alerting` block was added before Alertmanager is running. Start Alertmanager, or remove the block until it is |
| **Status → Rule health** is empty after adding rules | The rules folder isn't mounted, or the `rule_files` path doesn't match it |
| A config change doesn't show up | Prometheus wasn't restarted, or the edit was made to a different file than the one mounted |

## Related Documentation

- [Grafana Installation](./grafana-install.md)
- [node_exporter Installation](./node-exporter-installation.md)
- [SNMP Exporter Reference](./snmp-exporter-reference.md)
- [Monitoring Services Reference](../docker/docker-monitoring-services-reference.md)
- [Prometheus project page](../../../projects/containerization-lab/prometheus.md)
- [Prometheus: Installation](https://prometheus.io/docs/prometheus/latest/installation/)
- [Prometheus: Configuration](https://prometheus.io/docs/prometheus/latest/configuration/configuration/)
