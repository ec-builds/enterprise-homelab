# Portainer Agent Installation

## Overview

How to install the Portainer Agent with Docker Compose on a Docker host, then add that host to the Portainer Server as an environment. The Agent gives one Portainer Server control of the host's Docker Engine, so every Docker host is managed from one place while the workloads stay on separate VMs. The Server is set up in [Portainer CE Server Installation](./portainer-server-install.md).

The Server connects to the Agent, not the other way around:

```text
docker-lab-01 (Portainer Server) ──TCP 9001──► monitor-lab-01 (Portainer Agent) ──► Docker Engine
```

Examples use these placeholders:

| Item | Value |
|---|---|
| Portainer Server | `docker-lab-01`, `10.0.0.60`, `https://10.0.0.60:9443` |
| Agent host | `monitor-lab-01`, `10.0.0.70` |
| Project directory | `/opt/docker/portainer-agent` |
| Agent port | TCP `9001` |
| Portainer version | `2.45.1`, the same as the Server |

The Compose file is [configs/docker/portainer-agent/docker-compose.yaml](../../../configs/docker/portainer-agent/docker-compose.yaml), based on the [official Agent instructions](https://docs.portainer.io/admin/environments/add/docker/agent).

### Agent or Edge Agent

Portainer recommends the Edge Agent, where the remote host connects out to the Server. The lab uses the standard Agent instead:

| | Agent (used here) | Edge Agent |
|---|---|---|
| Who connects | The Server connects to the Agent on TCP 9001 | The Agent connects to the Server on 9443 and 8000 |
| Good for | Hosts on the same LAN as the Server | Hosts behind NAT or at another site |
| Extra on the Server | Nothing | Port 8000 open for the tunnel |

Every Docker host is on the same LAN as `docker-lab-01`, so the standard Agent is simpler and keeps port 8000 closed on the Server.

## Before You Start

- Docker and Docker Compose are installed on the Agent host; see [Docker Installation](./docker-installation.md).
- The Portainer Server is running, and you know its version: it's shown in the bottom left of Portainer's menu. The Agent must be the same version.

## Install the Agent

Run these on the Agent host, `monitor-lab-01`.

### 1. Create the Project Directory

```bash
sudo mkdir -p /opt/docker/portainer-agent
sudo chown -R $USER:$USER /opt/docker/portainer-agent
cd /opt/docker/portainer-agent
```

### 2. Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  portainer-agent:
    image: portainer/agent:2.45.1
    container_name: portainer-agent
    restart: always

    ports:
      - "9001:9001"

    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - /var/lib/docker/volumes:/var/lib/docker/volumes

    networks:
      - portainer-agent

networks:
  portainer-agent:
    name: portainer-agent
    driver: bridge
```

| Line | Why |
|---|---|
| `image: portainer/agent:2.45.1` | Must match the Server's version |
| `9001:9001` | The port the Server connects to |
| `/var/run/docker.sock` | Lets the Agent manage this host's Docker Engine. Effectively root access to the host |
| `/var/lib/docker/volumes` | Lets Portainer browse the files inside this host's Docker volumes |

The Agent keeps no data of its own, so it needs no data folder.

### 3. Start the Agent

```bash
docker compose config
docker compose up -d
docker compose ps
```

`portainer-agent` should show `Up`.

### 4. Check the Port from the Server

On `docker-lab-01`, confirm the Agent's port is reachable:

```bash
timeout 3 bash -c '</dev/tcp/10.0.0.70/9001' && echo "9001 open" || echo "9001 not reachable"
```

This uses Bash's built-in TCP test, so it needs no extra tools. If it prints `not reachable`, fix that before adding the environment; see [Troubleshooting](#troubleshooting).

## Add the Environment in Portainer

1. Sign in to `https://10.0.0.60:9443`.
2. Go to **Environment-related → Environments** and choose **Add environment**. This opens the Environment Wizard.
3. Under **Connect to existing environments**, select **Docker Standalone**, then choose **Start Wizard**.

![Portainer Environment Wizard with Docker Standalone selected](../../../diagrams/screenshots/portainer/portainer-add-environment-01.png)

4. Open **More options** and select **Agent**. Leave **Edge Agent Standard** unselected.

![Docker Standalone connection options with Agent selected under More options](../../../diagrams/screenshots/portainer/portainer-add-environment-02.png)

5. The page shows a `docker run` command for installing the Agent. Don't run it: the Agent is already running from the Compose file.
6. Fill in the environment details below the command:

| Field | Value |
|---|---|
| Name | `monitor-lab-01 - agent` |
| Environment URL | `10.0.0.70:9001`, the address and port only, no `https://` |

![Agent selected, with the install command, the Name and Environment URL fields, and the Connect button below it](../../../diagrams/screenshots/portainer/portainer-add-environment-03.png)

7. Choose **Connect**, then **Close**.

Portainer's command also mounts the whole host filesystem (`-v /:/host`), which its host file browser uses. The lab's Compose file doesn't, so the Agent can reach Docker on the host but not the rest of its files.

## Test

| Check | Expected |
|---|---|
| **Home** in Portainer | `monitor-lab-01 - agent` shows **Up**, with the right container count |
| Open the environment, then **Containers** | Lists the same containers as `docker ps` on `monitor-lab-01`, including `portainer-agent` |
| Open a container's logs from Portainer | Matches `docker logs <container>` on the host |
| **Volumes**, then **Browse** on a volume | Shows the volume's files, so the volumes mount works |
| `docker compose restart portainer-agent` on the host | The environment comes back **Up** within a minute |

## Update the Agent

Update the Server first, then each Agent to the same version.

```bash
cd /opt/docker/portainer-agent
vi docker-compose.yaml      # change the tag, for example to portainer/agent:2.46.0
docker compose pull
docker compose up -d
docker compose ps
```

Check that the environment shows **Up** in Portainer, then update the tag in the repository's Compose file.

## Remove an Agent

1. In Portainer, go to **Environment-related → Environments**, select the environment, and choose **Remove**. This removes it from Portainer only; the host's containers keep running.
2. On the host, stop and remove the Agent:

```bash
cd /opt/docker/portainer-agent
docker compose down
```

## Security

- Whatever can reach TCP 9001 can try to manage Docker on that host. Reach it only from the LAN, never through a router port forward. To go further, allow 9001 only from the Server's address with a host firewall.
- The Agent is part of the privileged management plane: through the Docker socket it has root-level control of the host.
- Remove the environment in Portainer and stop the Agent when a host is retired, so no unused Agent is left listening.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| The port test prints `not reachable` | The Agent isn't running (`docker compose ps`), the port line is missing, or a firewall between the hosts blocks 9001 |
| **Connect** fails, or the environment shows **Down** | Wrong address or port, the address was entered with `https://`, or the Agent host is off |
| The environment connects but some pages show errors | The Agent and Server versions don't match. Set both to the same tag |
| **Browse** on a volume fails | The `/var/lib/docker/volumes` mount is missing from the Compose file |
| The environment went **Down** after the host's IP changed | Update **Environment URL** under **Environment-related → Environments** |

## Related Documentation

- [Portainer CE Server Installation](./portainer-server-install.md)
- [Docker Installation](./docker-installation.md)
- [Docker Container Deployment](./docker-container-deployment.md)
- [Portainer CE Deployment](../../../projects/containerization-lab/portainer.md)
- [Portainer: Add a Docker Standalone environment with the Agent](https://docs.portainer.io/admin/environments/add/docker/agent)
