# Reverse Proxy Container

**Status: 🟢 Operational**

Nginx Proxy Manager (NPM) on `docker-lab-01` gives every web interface in the lab one HTTPS name under `svc.example.com`, with a trusted Let's Encrypt certificate and no port numbers. Instead of `http://10.0.0.70:3000`, Grafana is `https://grafana.svc.example.com`.

Install and configuration steps are in [Nginx Proxy Manager Installation](../../docs/reference/docker/nginx-proxy-manager-install.md). The naming and certificate decisions are in the [Reverse Proxy Deployment Plan](./TODO-reverse-proxy-deployment-plan.md#certificate-and-naming-decision).

## Architecture

```text
Browser (LAN or WireGuard)
      │  https://<service>.svc.example.com
      ▼
AD DNS: svc.example.com zone, wildcard CNAME → docker-lab-01
      │
      ▼
Nginx Proxy Manager on docker-lab-01 (80, 443; admin on 81)
      │  wildcard certificate *.svc.example.com
      ▼
Service by IP:port (http, or https for services that only answer on HTTPS)
```

| Piece | Role |
|---|---|
| NPM 2.17.1 | Docker Compose on `docker-lab-01`, on its own `proxy` Docker network |
| AD DNS | An AD-integrated `svc.example.com` zone with one wildcard CNAME pointing at `docker-lab-01`, so new names need no DNS change |
| Let's Encrypt | One wildcard certificate, `*.svc.example.com`, issued and renewed through the Cloudflare DNS challenge |
| Cloudflare | Hosts the public zone. NPM's API token can only edit DNS records in that one zone |

Nothing is forwarded on the router. The DNS challenge proves ownership through Cloudflare's API, so Let's Encrypt never connects to the network, and the `svc` names only resolve inside the LAN and over the VPN.

## Proxied Services

| Area | Services | Backend scheme |
|---|---|---|
| Network and DNS | Router, AdGuard 01 and 02 | `https` for the router, `http` for AdGuard |
| Proxy | NPM's own admin interface | `http` to itself |
| Virtualization and backup | Three Proxmox VE nodes, Proxmox Backup Server | `https` |
| Storage | Synology NAS | `https` |
| Docker | Portainer, Homepage | `https` for Portainer, `http` for Homepage |
| Monitoring | Uptime Kuma 01 and 02, Grafana, Prometheus, Alloy | `http` |
| Applications | Jellyfin, Home Assistant, CertStudy, LangStudy | `http` |

20 proxy hosts in all, every one using the wildcard certificate with **Force SSL**, **HTTP/2**, **Block Common Exploits** and **Websockets Support** on. Loki, the exporters, rsyslog and the Portainer Agent aren't proxied: they aren't interfaces people open.

## Direct Access

NPM is now the usual way in, so every service still answers on its own `IP:port`:

- Homepage's tiles use the `svc` names, and a **Direct access** bookmark group at the bottom lists `IP:port` links to the systems needed to fix a proxy or DNS outage: the router, both DNS servers, NPM's admin, the Proxmox nodes, the backup server, the NAS and both Uptime Kuma instances.
- NPM's admin interface stays reachable on `IP:81` as well as through its own proxy host.
- Uptime Kuma keeps checking services directly, so an NPM outage doesn't look like every service failing.

## Validation

| Test | Result |
|---|---|
| Certificate issued through the Cloudflare DNS challenge | `*.svc.example.com`, issued by Let's Encrypt, valid 90 days ✅ |
| Wildcard name resolves on the LAN | `grafana.svc.example.com` returns `docker-lab-01` through the domain controllers ✅ |
| HTTPS in Chrome | Padlock, no warning to click past. The public domain's HSTS no longer blocks internal names ✅ |
| HTTP redirects to HTTPS | **Force SSL** redirects `http://` to `https://` ✅ |
| All proxy hosts reachable | 20 of 20 **Online** in NPM ✅ |
| Live features through the proxy | Grafana dashboards load with live panels, and the console works through the proxy on all three Proxmox nodes and the backup server ✅ |
| Home Assistant behind the proxy | Works once NPM's host is a trusted proxy ✅ |
| `svc` names over WireGuard | ⏳ Pending |
| Uptime Kuma check through NPM, with certificate expiry alerts | ⏳ Pending |
| Automatic renewal | ⏳ Pending, due about 30 days before expiry |

## Findings

- **NPM 2.17 has no default login.** The first visit asks for the admin's name, email and password, instead of the `admin@example.com` / `changeme` that older guides describe. Two-factor authentication is in the account menu.
- **The Cloudflare template can come out as Read only.** The token needs **DNS: Edit**; with Read alone the challenge record can't be created.
- **Pick the existing wildcard, not "Request a new Certificate".** The SSL tab offers both, and a per-host certificate would put that service's name in the public Certificate Transparency logs.
- **Home Assistant ignores the YAML `http:` block on current versions.** Its reverse-proxy trust is set under **Settings → System → Network → HTTP server**. Until NPM's host is trusted there, it answers **400 Bad Request**.
- **Homepage needs its new name allowed.** `HOMEPAGE_ALLOWED_HOSTS` takes the `svc` name with no port, since HTTPS uses the standard port, and the change needs `docker compose up -d`, not `restart`.
- **Per-host HSTS adds nothing here.** The public domain already sends HSTS with `includeSubDomains`, so browsers already insist on HTTPS for every `svc` name.

## Security

- No router port forwards. Ports 80, 443 and the admin port 81 are reachable only from the LAN and the VPN.
- The NPM admin account has a strong password and two-factor authentication.
- NPM stores the Cloudflare token in plain text in its data folder, so the token is limited to DNS edits on one zone, and the data folder is never committed.
- The wildcard certificate keeps individual service names out of the public Certificate Transparency logs.
- Traffic from NPM to `http` backends is unencrypted on the LAN. Services that support HTTPS use it.
- Every service keeps its own sign-in. NPM isn't a login wall.

## Next Steps

- Test the `svc` names over WireGuard.
- Add an Uptime Kuma check through NPM, with certificate expiry notifications.
- Confirm the first automatic renewal, about 30 days before the certificate expires.
- Remove the old per-service CNAMEs in the AD domain.
- Consider NPM access lists to limit sensitive interfaces to the LAN and VPN address ranges.
