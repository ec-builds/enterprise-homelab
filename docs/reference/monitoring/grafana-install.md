# Grafana Installation

## Overview

How to install Grafana with Docker Compose, connect it to Prometheus and Loki, and import the lab's dashboards. Grafana stores no metrics or logs of its own: it queries Prometheus for metrics and Loki for logs, and shows both on the same dashboards.

```text
Prometheus (metrics) ──┐
                       ├──► Grafana (monitor-lab-01:3000) ──► browser
Loki (logs) ───────────┘
```

Examples use these placeholders:

| Item | Value |
|---|---|
| Monitoring host | `monitor-lab-01`, `10.0.0.70` |
| Project directory | `/opt/docker/grafana` |
| Web interface | `http://10.0.0.70:3000` |
| Docker network | `monitoring`, shared with Prometheus and Loki |
| Data source URLs | `http://prometheus:9090` and `http://loki:3100` |

The Compose file and dashboard exports are in [configs/docker/grafana/](../../../configs/docker/grafana/).

## Before You Start

- Docker and Docker Compose are installed, and the `monitoring` network exists (`docker network create monitoring`).
- Prometheus is running; see [Prometheus Installation](./prometheus-install.md).
- For the log dashboards, Loki is running; see [Loki and Alloy Installation](../logs/loki-alloy-install.md).

## Create the Project Directory

```bash
sudo mkdir -p /opt/docker/grafana/data
sudo chown -R $USER:$USER /opt/docker/grafana
cd /opt/docker/grafana
```

Grafana runs as a non-root user inside the container, so it can't write to a data folder owned by your user. Check the image's user, then give the data folder to it:

```bash
docker image inspect grafana/grafana:13.2.1 --format '{{.Config.User}}'
sudo chown -R 472:472 /opt/docker/grafana/data
```

`472` is the Grafana user in the official image. Use whatever the first command returns if it's different. Don't use `chmod 777` or run Grafana as root.

## Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  grafana:
    image: grafana/grafana:13.2.1
    container_name: grafana
    restart: unless-stopped

    networks:
      - monitoring

    ports:
      - "3000:3000"

    volumes:
      - ./data:/var/lib/grafana

networks:
  monitoring:
    external: true
```

`./data` holds Grafana's database: users, data sources, dashboards and settings. Keep it out of Git.

## Start Grafana

```bash
docker compose config
docker compose up -d
docker compose ps
docker compose logs --tail 50 grafana
curl -I http://localhost:3000/login
```

The last command should return `HTTP/1.1 200 OK`.

## Sign In

1. Open `http://10.0.0.70:3000`.
2. Sign in as `admin` with the password `admin`. Grafana asks for a new password straight away.
3. Set a strong password and store it in the password manager.

## Add the Data Sources

Add both before importing dashboards, because the dashboards look for a Prometheus and a Loki data source.

### Prometheus

1. Go to **Connections → Data sources → Add data source → Prometheus**.
2. Set **Prometheus server URL** to `http://prometheus:9090`.
3. Choose **Save & test**. It should report that it queried the Prometheus API.

### Loki

1. Go to **Connections → Data sources → Add data source → Loki**.
2. Set **URL** to `http://loki:3100`.
3. Choose **Save & test**.

Use the container names, not `localhost`. Inside the Grafana container, `localhost` is Grafana itself; Docker's DNS resolves `prometheus` and `loki` on the shared `monitoring` network.

## Import the Dashboards

The repository has exports of the lab's dashboards:

| File | Dashboard | Data source |
|---|---|---|
| `homelab-overview.json` | Overview of hosts, services and recent logs | Prometheus and Loki |
| `metrics-overview-full.json` | Host and service metrics | Prometheus |
| `logs-overview-full.json` | Log volume, sources, errors and warnings | Loki |
| `cisco-switch.json` | Switch ports, traffic and errors | Prometheus (SNMP Exporter) |

To import one:

1. Copy the file to the computer you're browsing from.
2. Go to **Dashboards → New → Import**.
3. Upload the JSON file, check the name and folder, and choose **Import**.

The exports refer to data sources by type rather than by a specific ID, so they use the Prometheus and Loki data sources added above. If panels show **No data**, open a panel's query and check the data source selected there.

## Export a Dashboard Back to the Repository

After changing a dashboard, save a new export so the repository stays the source of truth:

1. Open the dashboard and choose **Export → Export as JSON**.
2. Save it over the matching file in `configs/docker/grafana/`.
3. Check the file for anything that shouldn't be public, such as real hostnames or addresses in panel titles or queries, before committing.

## Test

| Check | Expected |
|---|---|
| **Save & test** on each data source | Both succeed |
| **Explore**, Prometheus, query `up` | One series per Prometheus target |
| **Explore**, Loki, query `{job="rsyslog"}` | Recent log lines |
| Open each imported dashboard | Panels show data, not **No data** |
| `docker compose down && docker compose up -d`, then sign in | Data sources and dashboards are still there |

## Update Grafana

1. Back up the data folder (next section).
2. Change the image tag in `docker-compose.yaml`.
3. Pull and recreate:

```bash
docker compose pull
docker compose up -d
docker compose logs --tail 50 grafana
```

4. Sign in and open each dashboard, then update the tag in the repository's Compose file.

## Back Up

Everything is in `/opt/docker/grafana/data`, and a backup of the monitoring host's VM includes it. The dashboard exports in the repository are the second copy: with them and the two data sources, Grafana can be rebuilt from scratch in a few minutes.

## Security

- Change the default `admin` password at first sign-in, and don't share the admin account.
- Grafana shows every metric and log line, which can include internal addresses, hostnames and sign-in events. Reach it only from the LAN or over the VPN.
- Never commit the data folder, and check dashboard exports before committing them.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| The container keeps restarting, with `GF_PATHS_DATA='/var/lib/grafana' is not writable` | The data folder isn't owned by the container's user. Run the `chown` in [Create the Project Directory](#create-the-project-directory) |
| **Save & test** fails with `connection refused` or `no such host` | The URL uses `localhost` or an IP instead of the container name, or the target container isn't on the `monitoring` network. Check with `docker network inspect monitoring` |
| An imported dashboard shows **No data** | A data source is missing, the panel picked the wrong one, or that exporter isn't collecting yet. Check the query in **Explore** |
| A Loki query returns nothing | No logs in the time range, or a wrong label. Try `{job="rsyslog"}` over the last hour |
| Locked out of the admin account | Reset it from the host: `docker exec -it grafana grafana cli admin reset-admin-password <new-password>` |

## Related Documentation

- [Prometheus Installation](./prometheus-install.md)
- [Loki and Alloy Installation](../logs/loki-alloy-install.md)
- [Monitoring Services Reference](../docker/docker-monitoring-services-reference.md)
- [Grafana project page](../../../projects/containerization-lab/grafana.md)
- [Grafana: Run Grafana Docker image](https://grafana.com/docs/grafana/latest/setup-grafana/installation/docker/)
- [Grafana: Loki data source](https://grafana.com/docs/grafana/latest/datasources/loki/)
