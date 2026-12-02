# Homepage Installation

## Overview

How to install Homepage with Docker Compose and set up its links. Homepage is a start page with links to every server, web interface and outside service the lab uses, grouped into sections. In the lab it's a bookmark page only: no service widgets, API keys or Docker access.

Examples use these placeholders:

| Item | Value |
|---|---|
| Docker host | `docker-lab-01`, `10.0.0.60` |
| Project directory | `/opt/docker/homepage` |
| Addresses | `http://homepage.lab.example.com:3000`, `http://docker-lab-01.lab.example.com:3000` or `http://10.0.0.60:3000` |

The Compose file is [configs/docker/homepage/docker-compose.yaml](../../../configs/docker/homepage/docker-compose.yaml), and templates for the page's config files are in [configs/docker/homepage/config/](../../../configs/docker/homepage/config/).

## Before You Start

- Docker and Docker Compose are installed; see [Docker Installation](./docker-installation.md).
- Decide which names you'll use to open the page. Homepage refuses requests for any host name that isn't listed in `HOMEPAGE_ALLOWED_HOSTS`.
- For a friendly name like `homepage.lab.example.com`, create a DNS CNAME pointing to `docker-lab-01` first.

## Create the Project Directory

```bash
sudo mkdir -p /opt/docker/homepage/config/images
sudo chown -R $USER:$USER /opt/docker/homepage
cd /opt/docker/homepage
```

## Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  homepage:
    image: ghcr.io/gethomepage/homepage:v2.4.0
    container_name: homepage
    restart: unless-stopped

    ports:
      - "3000:3000"

    volumes:
      - ./config:/app/config
      - ./config/images:/app/public/images

    environment:
      HOMEPAGE_ALLOWED_HOSTS: docker-lab-01.lab.example.com:3000,homepage.lab.example.com:3000,10.0.0.60:3000

    networks:
      - homepage

networks:
  homepage:
    name: homepage
```

| Line | Why |
|---|---|
| `./config:/app/config` | The YAML files that define the page |
| `./config/images:/app/public/images` | Your own icons and background image, served at `/images/<file>` |
| `HOMEPAGE_ALLOWED_HOSTS` | Every `host:port` the page is opened by, separated by commas: the host's name, the friendly name, and the IP address |
| No Docker socket | Homepage can show container status if given the socket, but the lab doesn't use that, so it gets no access to Docker |

## Start Homepage

```bash
docker compose config
docker compose up -d
docker compose logs --tail 50 homepage
```

On first start, Homepage creates sample config files in `./config`:

```bash
ls config
```

| File | Holds |
|---|---|
| `settings.yaml` | Title, theme, background, layout of the sections |
| `services.yaml` | The main tiles, grouped into sections |
| `bookmarks.yaml` | Smaller link lists, such as outside sites |
| `widgets.yaml` | The top bar: resources, search, weather, date and time |
| `docker.yaml`, `kubernetes.yaml` | Container integrations, left empty here |

## Set Up the Page

Homepage reloads its config files on its own when they change, so edit them and refresh the browser. To start from the lab's layout instead of Homepage's samples, copy the templates from [configs/docker/homepage/config/](../../../configs/docker/homepage/config/) into `./config` and fill in your own services.

A section in `services.yaml`:

```yaml
- Infrastructure:
    - prox-lab-01:
        icon: proxmox.png
        href: https://10.0.0.20:8006
        description: Proxmox VE host

    - Portainer:
        icon: portainer.png
        href: https://10.0.0.60:9443
        description: Docker management
```

A list in `bookmarks.yaml`:

```yaml
- Network and Cloud:
    - Cloudflare:
        - icon: cloudflare.png
          href: https://dash.cloudflare.com
```

Names like `proxmox.png` come from Homepage's built-in icon set. Put your own icons in `config/images` and refer to them as `/images/<file>`.

The top bar in `widgets.yaml`:

```yaml
- resources:
    cpu: true
    memory: true
    uptime: true

- search:
    provider: google
    target: _blank

- datetime:
    format:
      dateStyle: short
      timeStyle: short
```

> [!WARNING]
> The `openmeteo` weather widget shows a place name and uses your coordinates. Leave it out, or blank it in any screenshot, so a published image doesn't show where you live.

When the layout changes, update the templates in the repository to match. Keep them as templates, with placeholder names and addresses, not a copy of the live links.

## Test

| Check | Expected |
|---|---|
| `docker compose ps` | `homepage` is `Up` |
| Open `http://homepage.lab.example.com:3000` | The page loads with your sections |
| Open it by a name not in `HOMEPAGE_ALLOWED_HOSTS` | The page doesn't load, and `docker compose logs homepage` shows a host validation message, which shows the check works |
| Edit a tile's description and refresh | The change shows without restarting |
| Click a few tiles | Each opens the right interface |

## Update Homepage

1. Change the image tag in `docker-compose.yaml`.
2. Pull and recreate:

```bash
docker compose pull
docker compose up -d
```

3. Open the page, and check the release notes if any section stops showing. Then update the tag in the repository's Compose file.

## Back Up

Everything is in `/opt/docker/homepage/config`, and a backup of the Docker host's VM includes it. The sanitized copy in the repository is the second copy.

## Security

- The page is a map of the lab's management interfaces. Reach it only from the LAN or over the VPN.
- Never put passwords, API keys or tokens in the links or config files.
- Each linked interface keeps its own sign-in. Homepage isn't a security boundary.
- Leave out the Docker socket unless container status is really needed. Socket access is effectively root on the host.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| The page doesn't load, and the logs mention host validation | The name and port in the address bar aren't in `HOMEPAGE_ALLOWED_HOSTS`. Add them, then `docker compose up -d` |
| A section or the whole page is blank after an edit | A YAML mistake, usually indentation. `docker compose logs homepage` names the file and line |
| An icon shows as a broken image | The icon name isn't in the built-in set, or a custom icon isn't in `config/images` |
| Port 3000 is already in use | Something else on the host uses 3000. Change the left side of the port line, for example `"3001:3000"`, and the allowed hosts to match |

## Related Documentation

- [Docker Installation](./docker-installation.md)
- [Docker Container Deployment](./docker-container-deployment.md)
- [Homepage project page](../../../projects/containerization-lab/homepage.md)
- [Homepage: Docker installation](https://gethomepage.dev/installation/docker/)
- [Homepage: Services](https://gethomepage.dev/configs/services/)
