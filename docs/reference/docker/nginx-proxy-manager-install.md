# Nginx Proxy Manager Installation

## Overview

How to install Nginx Proxy Manager (NPM) with Docker Compose, get a Let's Encrypt wildcard certificate through Cloudflare, and publish the lab's web interfaces under one HTTPS name each. Instead of remembering `http://10.0.0.70:3000`, you open `https://grafana.svc.example.com`, with a trusted certificate and no port number.

```text
Browser ──HTTPS──► *.svc.example.com (AD DNS) ──► NPM on docker-lab-01 ──► service by IP:port or container name
```

Three pieces work together:

| Piece | Does |
|---|---|
| AD DNS | Resolves every name under `svc.example.com` to NPM, for LAN and VPN clients |
| Cloudflare | Hosts the public DNS zone, where NPM proves it owns the domain to get the certificate |
| NPM | Holds the certificate and forwards each name to its service |

Why the lab uses a separate `svc` namespace, a wildcard certificate and Let's Encrypt instead of self-signed or AD CS certificates is in the [Reverse Proxy Deployment Plan](../../../projects/containerization-lab/TODO-reverse-proxy-deployment-plan.md#certificate-and-naming-decision).

Examples use these placeholders:

| Item | Value |
|---|---|
| NPM host | `docker-lab-01`, `10.0.0.60` |
| Project directory | `/opt/docker/nginx-proxy-manager` |
| Admin interface | `http://10.0.0.60:81` |
| Public domain on Cloudflare | `example.com` |
| Service namespace | `svc.example.com`, certificate `*.svc.example.com` |
| AD domain and DNS servers | `lab.example.com`, `dc-lab-01` and `dc-lab-02` |

The Compose file is [configs/docker/nginx-proxy-manager/docker-compose.yaml](../../../configs/docker/nginx-proxy-manager/docker-compose.yaml).

## Before You Start

- Docker and Docker Compose are installed on the NPM host; see [Docker Installation](./docker-installation.md).
- Nothing else on the host uses ports 80, 443 or 81. Check: `sudo ss -tlnp | grep -E ':(80|443|81)\b'` prints nothing.
- The public domain's DNS is hosted on Cloudflare.
- You can create DNS zones on the domain controllers.

No router port forwards are needed, now or later. The DNS challenge proves ownership through Cloudflare's API, so Let's Encrypt never connects to the network.

## Create the Network and Project Directory

```bash
docker network ls | grep -w proxy || docker network create proxy
sudo mkdir -p /opt/docker/nginx-proxy-manager/{data,letsencrypt}
sudo chown -R $USER:$USER /opt/docker/nginx-proxy-manager
cd /opt/docker/nginx-proxy-manager
```

The `proxy` network lets containers on the same host be reached by name. Docker would create the two folders on first start anyway, but owned by root; creating them first keeps them like the other `/opt/docker` folders.

## Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  app:
    image: 'jc21/nginx-proxy-manager:2.17.1'
    container_name: nginx-proxy-manager
    restart: unless-stopped

    environment:
      TZ: "America/Los_Angeles"

    networks:
      - proxy

    ports:
      - '80:80'
      - '443:443'
      - '81:81'

    volumes:
      - ./data:/data
      - ./letsencrypt:/etc/letsencrypt

networks:
  proxy:
    external: true
```

| Line | Why |
|---|---|
| `80` | Plain HTTP. Each proxy host redirects it to HTTPS |
| `443` | HTTPS for every proxied service |
| `81` | NPM's admin interface. LAN only, never port-forwarded |
| `TZ` | Log and interface times in local time instead of UTC. Doesn't affect certificates |
| `./data` | NPM's database: the admin account, proxy hosts and the Cloudflare API token |
| `./letsencrypt` | Certificates and their private keys |

## Start NPM

```bash
docker compose config
docker compose up -d
docker compose logs -f
```

Wait until the logs settle without errors, then press Ctrl+C.

## Sign In and Secure the Admin Account

1. Open `http://10.0.0.60:81`.
2. On first start, NPM asks you to create the administrator account: your name, an email address and a password. Use a role-style name rather than a personal one, an email address you keep for the lab, and a strong password stored in the password manager. There are no default credentials to change.
3. Sign in with the new account. The sign-in page shows the NPM version underneath. Profile and password changes later are under the account menu (the avatar at the top right): **Edit Profile** and **Change Password**.
4. From the same menu, choose **Two-Factor Auth** and turn it on with your authenticator app. Save the backup codes in the password manager too.

Anyone who signs in to NPM can redirect any service name anywhere, so the admin account is worth protecting like a server admin account.

## Create the Cloudflare API Token

NPM needs a token that can create the temporary DNS record Let's Encrypt checks. Limit it to exactly that.

1. In the Cloudflare dashboard, go to **My Profile → API Tokens → Create Token**.
2. Set **Token name** to something that says what it's for, for example `svc homelab wildcard token`.
3. Under **Policies**, choose **Edit zone DNS**.
4. In the zone policy, set **Include → Specific zone → `example.com`**.
5. Under **DNS & Zones → DNS**, tick **Edit**. The counter next to **DNS & Zones** shows `1/12`, and every other group shows `0`.

> [!WARNING]
> Check that **Edit** is ticked, not only **Read**. With Read alone, the token can't create the challenge record and the certificate request fails.

6. Set **Token expiration** to **No expiration**. NPM uses the token at every renewal, so an expiring token would quietly stop renewals. To rotate it instead, choose **1 year** and set a reminder to replace it in NPM before then.
7. Leave **Client IP address filtering** empty unless your public IP is static. If it changes, a filtered token stops working.
8. Choose **Continue to summary**. It should show **DNS: Edit** on the one zone, **No expiration** and **All IP addresses allowed**.

9. Choose **Create Token** and copy the token. Cloudflare shows it only once. Save it in the password manager, and nowhere else except NPM.

The token can only change DNS records in this one zone. It can't touch other zones, the account or billing. If it leaks, roll or delete it under **API Tokens**.

## Request the Wildcard Certificate

1. In NPM, go to **Certificates** in the top menu, then **Add Certificate → Let's Encrypt via DNS**. Don't use **Let's Encrypt via HTTP**: it needs port 80 reachable from the internet, which the lab doesn't allow.

![NPM Certificates page with the Add Certificate menu open, showing Let's Encrypt via HTTP, Let's Encrypt via DNS and Custom Certificate](../../../diagrams/screenshots/nginx-proxy-manager/npm-add-certificate-dns.png)

2. The **Add Let's Encrypt via DNS** form opens.
3. In **Domain Names**, type `*.svc.example.com` and press Enter to add it.
4. Leave **Key Type** on **ECDSA 256**. It's faster and more secure than RSA, and every current browser supports it. Choose RSA only if an old device can't connect.
5. In **DNS Provider**, choose **Cloudflare**. A **Credentials File Content** box appears with a sample token.
6. Replace the sample value after `dns_cloudflare_api_token=` with your token, keeping the line otherwise as it is:

```ini
# Cloudflare API token
dns_cloudflare_api_token=<cloudflare-api-token>
```

7. Leave **Propagation Seconds** empty to use the plugin's default. If the request fails with a DNS timeout, set it to `60` and try again.

![NPM Add Let's Encrypt via DNS form with Cloudflare selected, the sample credentials, and Propagation Seconds empty](../../../diagrams/screenshots/nginx-proxy-manager/npm-letsencrypt-dns-form.png)

8. Choose **Save**.

NPM warns under the credentials box that the token is stored as plain text in its database and in a file. That's why `./data` is treated as a secret, and why the token is scoped to DNS edits on one zone.

NPM creates a `_acme-challenge.svc.example.com` record through the API, Let's Encrypt checks it, and NPM removes it. It takes about a minute. The certificate then shows in **Certificates** with **Provider** `Let's Encrypt – cloudflare` and an expiry about 90 days out, and NPM renews it automatically before then. Its **Status** shows **Not Used** until a proxy host uses it.

Every certificate Let's Encrypt issues is published in public Certificate Transparency logs. The wildcard means only `*.svc.example.com` appears there, not the name of each service.

## Point the Names at NPM

On a domain controller, create an AD-integrated zone for `svc.example.com` with a wildcard record pointing at NPM. Use either DNS Manager or PowerShell.

**In DNS Manager:**

1. Open **DNS Manager**, expand the server, right-click **Forward Lookup Zones** and choose **New Zone**.
2. Choose **Primary zone**, and keep **Store the zone in Active Directory** ticked.
3. For replication, choose **To all DNS servers running on domain controllers in this forest**, or **in this domain** to keep it on this domain's DCs.
4. Set **Zone name** to `svc.example.com`.
5. Choose **Allow only secure dynamic updates**, then **Finish**.
6. Right-click the new `svc.example.com` zone and choose **New Alias (CNAME)**.
7. Set **Alias name** to `*`, and **Fully qualified domain name (FQDN) for target host** to `docker-lab-01.lab.example.com`. The **Fully qualified domain name (FQDN)** line shows `*.svc.example.com.`. Leave **Allow any authenticated user to update all DNS records with the same name** unticked, then choose **OK**.

**In PowerShell** as a domain admin, the same two steps:

```powershell
Add-DnsServerPrimaryZone -Name "svc.example.com" -ReplicationScope "Forest"
Add-DnsServerResourceRecordCName -ZoneName "svc.example.com" -Name "*" -HostNameAlias "docker-lab-01.lab.example.com"
```

Check from any LAN client:

```bash
nslookup grafana.svc.example.com
```

It should return `docker-lab-01` and `10.0.0.60`.

| Note | Why |
|---|---|
| The zone is internal only | Nothing under `svc.example.com` needs to exist in Cloudflare. The challenge record is created and removed there automatically |
| VPN clients need the DCs as DNS | WireGuard peers must use the domain controllers' addresses as `DNS`, or `svc` names won't resolve over the tunnel |
| One record covers every service | New proxy hosts work as soon as they're added in NPM, with no DNS change |

## Add a Proxy Host

1. Go to **Hosts → Proxy Hosts → Add Proxy Host**. The form has three tabs: **Details**, **Custom Locations** and **SSL**.

![NPM Add Proxy Host form, Details tab, with Domain Names, Scheme, Forward Hostname / IP, Forward Port, Access List and the three options](../../../diagrams/screenshots/nginx-proxy-manager/npm-add-proxy-host.png)

2. Fill in the **Details** tab. Example for Grafana:

| Field | Example: Grafana |
|---|---|
| Domain Names | `grafana.svc.example.com`, then press Enter so it becomes a tag |
| Scheme | `http` |
| Forward Hostname / IP | `10.0.0.70` |
| Forward Port | `3000` |
| Access List | **Publicly Accessible**. Nothing is forwarded on the router, so this still means LAN and VPN only. See [Security](#security) to limit it further |
| Cache Assets | Off. Caching can serve stale pages from dashboards and admin interfaces |
| Block Common Exploits | On |
| Websockets Support | On. Grafana's live panels use it |

![NPM Add Proxy Host Details tab filled in for Grafana: grafana.svc.example.com, http, 10.0.0.70, port 3000, Block Common Exploits and Websockets Support on](../../../diagrams/screenshots/nginx-proxy-manager/npm-proxy-host-grafana-example.png)

**Block Common Exploits** and **Websockets Support** are on for every lab host: neither breaks a service that doesn't need it, and leaving websockets on avoids consoles and live pages failing later. For other services, change the name, scheme, address and port using the table below. A service on the same Docker host as NPM can use its container name as **Forward Hostname / IP** if it's on the `proxy` network.

3. Leave the **Custom Locations** tab empty. It's for sending one path, such as `/api`, to a different backend, which none of the lab's services need.
4. On the **SSL** tab, open **SSL Certificate** and choose the existing `*.svc.example.com` certificate. Don't choose **Request a new Certificate**: that issues a separate certificate for this one name, which puts the service's name in the public Certificate Transparency logs. Then turn on **Force SSL** and **HTTP/2 Support**. Leave **HSTS Enabled** and **HSTS Sub-domains** off; they stay greyed out until **Force SSL** is on. If the public domain already sends HSTS with `includeSubDomains`, as `example.com` does for its public site, browsers already insist on HTTPS for every `svc` name, so per-host HSTS adds nothing. Under **Advanced**, leave **Trust Upstream Forwarded Proto Headers** off: it's only for when another proxy sits in front of NPM, which isn't the case here.
5. Choose **Save**, then open `https://grafana.svc.example.com`.

Settings for the lab's services:

| Service | Forward to | Scheme | Websockets | Also |
|---|---|---|---|---|
| Grafana | `10.0.0.70:3000` | `http` | On | |
| Prometheus | `10.0.0.70:9090` | `http` | Off | |
| Uptime Kuma | `10.0.0.70:3001` | `http` | On | Its live updates need websockets |
| Jellyfin | `10.0.0.80:8096` | `http` | On | |
| Portainer | `10.0.0.60:9443` | `https` | On | Portainer only answers on HTTPS |
| Proxmox VE | `10.0.0.20:8006` | `https` | On | The console needs websockets |
| Homepage | `homepage:3000` if on the `proxy` network, else `10.0.0.60:3000` | `http` | Off | Add `homepage.svc.example.com` to `HOMEPAGE_ALLOWED_HOSTS`, with no port, then run `docker compose up -d` |
| Home Assistant | `10.0.0.43:80` | `http` | On | Trust NPM first, or Home Assistant answers **400 Bad Request**. On current versions, go to **Settings → System → Network**, then the **HTTP server** section: under **Reverse proxy**, turn on **Trust X-Forwarded-For** and add NPM's host as `10.0.0.60/32` |

Services on other hosts are reached by `IP:port`, so the traffic between NPM and them is plain HTTP on the LAN for the `http` ones. The browser-to-NPM part is always encrypted.

## Keep Direct Access

NPM becomes the usual way in, so plan for it being down:

- Keep every service's own port published, so `IP:port` still works without NPM.
- Keep NPM's admin interface on `http://10.0.0.60:81`, even after proxying it through itself.
- In Homepage, point the main tiles at the `svc` names, and keep a **Direct access** bookmark group with `IP:port` links for the systems you'd need to fix NPM: the Proxmox nodes, NPM's admin interface, the router, the DNS servers and Uptime Kuma. See [Homepage Installation](./homepage-install.md).
- Keep Uptime Kuma checking services directly by `IP:port`, plus one check for NPM itself, so a proxy outage doesn't show up as every service failing.

## Test

| Check | Expected |
|---|---|
| `nslookup grafana.svc.example.com` | Returns NPM's address |
| `https://grafana.svc.example.com` in Chrome and Safari | Opens with a padlock, no warning to click past |
| `http://grafana.svc.example.com` | Redirects to `https://` |
| The certificate check below | Issuer is Let's Encrypt, name is `*.svc.example.com` |
| **Certificates** in NPM | The certificate shows an expiry about 90 days out, and **Status** is **In Use** once a proxy host uses it |
| Stop NPM, then open `http://10.0.0.70:3000` | The service still works directly |

Check the certificate from a terminal:

```bash
echo | openssl s_client -connect grafana.svc.example.com:443 -servername grafana.svc.example.com 2>/dev/null | openssl x509 -noout -issuer -subject -dates
```

## Update NPM

1. Back up both folders (next section). NPM's release notes ask for this before every update.
2. Change the image tag in `docker-compose.yaml`.
3. Pull and recreate:

```bash
docker compose pull
docker compose up -d
docker compose logs --tail 50
```

4. Open a few proxy hosts, check the certificate list, and update the tag in the repository's Compose file.

## Back Up

| Folder | Holds | Notes |
|---|---|---|
| `./data` | The database, proxy hosts, access lists, the admin account and the Cloudflare token | Back it up; a backup of the host's VM covers it |
| `./letsencrypt` | Certificates and private keys | Can be reissued, but back it up with `./data` so a restore works straight away |

Both contain secrets. Never commit them, and protect backups like credentials.

## Security

- Port 81 is LAN only, and so are 80 and 443. Nothing is forwarded on the router.
- The Cloudflare token can only edit DNS in one zone. If it leaks, revoke it in Cloudflare and create a new one.
- Per-host HSTS is left off. The public domain's own HSTS header already covers the `svc` names in browsers that have visited the public site, and **Force SSL** redirects everyone else. If you turn it on for a host, do it only after that host works over HTTPS: once a browser has seen HSTS, it refuses plain HTTP to that name until the HSTS time runs out.
- NPM isn't a login wall. Every service keeps its own sign-in. For an extra layer, NPM's **Access Lists** can limit a host to LAN and VPN addresses.
- The hop from NPM to a service on another host is plain HTTP for `http` backends. That's accepted for the LAN; use `https` backends where the service supports them.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| `docker compose up` fails with `network proxy declared as external, but could not be found` | Create it: `docker network create proxy` |
| `bind: address already in use` | Something else on the host uses 80, 443 or 81. Find it with `sudo ss -tlnp` |
| Certificate request fails with an authentication or permission error | The token is wrong, or it isn't allowed to edit DNS in that zone |
| Certificate request fails with a DNS or timeout error | Cloudflare's DNS hadn't updated yet. Set **Propagation Seconds** to `60` and try again |
| The name doesn't resolve | The `svc.example.com` zone or wildcard record is missing, or the client isn't using the DCs for DNS. Check `nslookup` |
| **502 Bad Gateway** | Wrong forward address or port, the service is down, or the wrong scheme. Portainer and Proxmox need `https` |
| Proxmox console or Uptime Kuma live updates don't work | **Websockets Support** is off on that proxy host |
| Homepage won't load through NPM | The `svc` name isn't in `HOMEPAGE_ALLOWED_HOSTS` |
| Home Assistant shows **400: Bad Request** through NPM, and its log says a request from a reverse proxy was received but the HTTP integration isn't set up for reverse proxies | Home Assistant doesn't trust NPM yet. Turn on **Trust X-Forwarded-For** and add NPM's host as a trusted proxy under **Settings → System → Network → HTTP server → Reverse proxy**. On current versions, an `http:` block in `configuration.yaml` is ignored |
| A browser keeps forcing HTTPS on a name that doesn't have it | HSTS was turned on too early. Clear that site's HSTS entry in the browser, or wait for it to expire |

## Related Documentation

- [Reverse Proxy Deployment Plan](../../../projects/containerization-lab/TODO-reverse-proxy-deployment-plan.md)
- [Reverse Proxy Container](../../../projects/containerization-lab/reverse-proxy.md)
- [Homepage Installation](./homepage-install.md)
- [Docker Installation](./docker-installation.md)
- [Windows Server DNS Validation](../windows/windows-server-DNS-validation.md)
- [WireGuard: Add a Peer](../wireguard/wireguard-add-peer.md)
- [Nginx Proxy Manager: Setup](https://nginxproxymanager.com/setup/)
- [Cloudflare: Create an API token](https://developers.cloudflare.com/fundamentals/api/get-started/create-token/)
