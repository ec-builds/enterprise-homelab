# Portainer CE Server Installation

## Overview

How to install Portainer Community Edition (CE) Server with Docker Compose on a Debian Docker host. The Server is the web interface and manages its own host's Docker Engine through the Docker socket. Other Docker hosts are added with an Agent, covered in [Portainer Agent Installation](./portainer-agent-install.md).

In the homelab, one Server on `docker-lab-01` manages every Docker host; see [Portainer CE Deployment](../../../projects/containerization-lab/portainer.md).

```text
Browser ──HTTPS 9443──► docker-lab-01 (Portainer Server) ──► local Docker Engine (docker.sock)
                                  │
                                  └──TCP 9001──► Portainer Agents on the other Docker hosts
```

Examples use these placeholders:

| Item | Value |
|---|---|
| Server host | `docker-lab-01`, `10.0.0.60` |
| Project directory | `/opt/docker/portainer` |
| Web interface | `https://10.0.0.60:9443` |
| Portainer version | `2.45.1` (the Server and every Agent must run the same version) |

The Compose file is [configs/docker/portainer/docker-compose.yaml](../../../configs/docker/portainer/docker-compose.yaml). It follows the [official Docker Compose install](https://docs.portainer.io/start/install-ce/server/docker/linux), with port 8000 removed because the lab uses the standard Agent, not the Edge Agent.

## Before You Start

Docker and Docker Compose must be installed; see [Docker Installation](./docker-installation.md). Check:

```bash
docker --version
docker compose version
docker ps
```

`docker ps` should list running containers, or an empty table, without a permission error.

## Create the Project Directory

```bash
sudo mkdir -p /opt/docker/portainer
sudo chown -R $USER:$USER /opt/docker/portainer
cd /opt/docker/portainer
```

## Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  portainer:
    container_name: portainer
    image: portainer/portainer-ce:2.45.1
    restart: always

    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - ./data:/data

    ports:
      - "9443:9443"

    networks:
      - portainer

networks:
  portainer:
    name: portainer
    driver: bridge
```

| Line | Why |
|---|---|
| `image: portainer/portainer-ce:2.45.1` | A fixed version, not `latest`, so upgrades are deliberate and the Agents can be kept on the same version |
| `/var/run/docker.sock` | Lets Portainer manage this host's Docker Engine. This is effectively root access to the host |
| `./data:/data` | Portainer's database, settings and certificates, kept in the project directory so the container can be recreated without losing them |
| `9443:9443` | The HTTPS web interface. Port 8000 (Edge Agent tunnels) and 9000 (plain HTTP) are left out |

Check the file before starting it:

```bash
docker compose config
```

It prints the full configuration, or an error with the line that's wrong.

## Start Portainer

```bash
docker compose up -d
docker compose ps
```

The container should show `Up`. If it doesn't, check the logs:

```bash
docker compose logs portainer
```

## Create the Administrator Account

> [!IMPORTANT]
> Do this within 5 minutes of starting the container. After that, Portainer stops accepting the first admin account for security, and the page shows a timeout message. Restart the container with `docker compose restart portainer` and try again.

1. Open `https://10.0.0.60:9443`. Use `https://`; there's no plain-HTTP port.
2. The browser warns about the certificate, because Portainer uses a self-signed one. Continue to the site.
3. Create the administrator account. Portainer requires a password of at least 12 characters. Store it in the password manager.
4. Choose **Get Started**. Portainer adds this host as an environment named `local`, connected through the Docker socket.

## Name the Local Environment

Rename `local` to match the other environments, so the environment list shows which host each one is:

1. Go to **Environment-related → Environments** and open `local`.
2. Set **Name** to `docker-lab-01 - local` and choose **Update environment**.

Agents are named the same way, for example `monitor-lab-01 - agent`.

## Test

| Check | Expected |
|---|---|
| `docker compose ps` | `portainer` is `Up` |
| `ls /opt/docker/portainer/data` | Contains `portainer.db`, so the data is stored outside the container |
| **Home** in Portainer | `docker-lab-01 - local` shows **Up** |
| Open the environment, then **Containers** | Lists the same containers as `docker ps`, including `portainer` |
| `docker compose down && docker compose up -d`, then sign in again | The account and environment are still there |

## Update Portainer

Update the Server first, then every Agent to the same version.

1. Back up the data (next section).
2. Change the image tag in `docker-compose.yaml`, for example to `portainer/portainer-ce:2.46.0`.
3. Pull and recreate:

```bash
cd /opt/docker/portainer
docker compose pull
docker compose up -d
docker compose ps
```

4. Sign in and check the version in the bottom left of the menu.
5. Update each Agent; see [Portainer Agent Installation](./portainer-agent-install.md#update-the-agent).
6. Update the tag in the repository's Compose file to match.

## Back Up and Restore

Everything Portainer stores is in `/opt/docker/portainer/data`, so a backup of the Docker host's VM includes it. For a Portainer-only backup, use **Settings → General → Backup Portainer** and download the file, with a password set. The backup contains the environment list and settings, so protect it like a credential.

To rebuild the Server: install it with the same Compose file, then choose **Restore Portainer from backup** on the first-run page instead of creating an account.

## Security

- Portainer can start, stop and change any container on every connected host. Treat its admin account like a server admin account.
- Reach port 9443 only from trusted networks or over the VPN. Never forward it on the router.
- Keep the admin password in the password manager, and don't create shared accounts.
- The Docker socket mount gives the container root-level control of the host. Run Portainer only on a host where that's acceptable.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| The page says the instance **timed out for security purposes** | More than 5 minutes passed before the admin account was created. Run `docker compose restart portainer` and create it straight away |
| The browser can't connect | `http://` was used instead of `https://`, the container isn't running (`docker compose ps`), or a host firewall blocks 9443 |
| Chrome won't let you continue past the certificate warning | The address is a name covered by HSTS, for example a subdomain of a domain that sends HSTS with `includeSubDomains`. Use the IP address until the reverse proxy provides a trusted certificate |
| `permission denied` on `/var/run/docker.sock` in the logs | The socket mount is missing or misspelled in the Compose file |
| The local environment shows **Down** | The Docker Engine on the host stopped, or the socket mount changed. Check `sudo systemctl status docker` |
| Settings are gone after recreating the container | The `./data:/data` line is missing, or `docker compose` was run from a different directory |

## Related Documentation

- [Portainer Agent Installation](./portainer-agent-install.md)
- [Docker Installation](./docker-installation.md)
- [Docker Container Deployment](./docker-container-deployment.md)
- [Portainer CE Deployment](../../../projects/containerization-lab/portainer.md)
- [Portainer: Install with Docker on Linux](https://docs.portainer.io/start/install-ce/server/docker/linux)
