# Reverse Proxy Deployment Plan

**Status: 🟡 In Progress**  
**Type:** Implementation plan  
**Lab:** Containerization / Docker Self-Hosted Services

## Overview

Use Nginx Proxy Manager (NPM) to publish HTTP-only web applications through a centralized HTTPS endpoint.

## Planned Work

1. ✅ Deploy NPM with Docker Compose on `docker-lab-01`.
2. ✅ Inventory web applications and give each a name under `svc.example.com`, a service namespace kept separate from the AD domain. 20 proxy hosts.
3. ✅ Issue a Let's Encrypt wildcard certificate for `*.svc.example.com` in NPM, using the Cloudflare DNS challenge, so it renews automatically and nothing has to be reachable from the internet.
4. 🟡 Place NPM and local backends on scoped Docker networks; avoid publishing unnecessary HTTP ports. NPM has its own `proxy` network; backends are reached by `IP:port` and keep their published ports for the direct-access fallback.
5. 🟡 Configure proxy hosts, redirects, access restrictions, and logging. Proxy hosts and HTTPS redirects are done; access lists and log collection aren't yet.
6. ✅ For remote backends, document residual plaintext risk or add backend TLS where feasible. Services that only answer on HTTPS use `https` backends; the rest are plain HTTP on the LAN, recorded in [Reverse Proxy Container](./reverse-proxy.md#security).
7. 🟡 Keep direct `IP:port` access as the fallback when NPM is down. The Homepage **Direct access** group is in place; the Uptime Kuma check through NPM isn't added yet.
8. 🟡 Once the `svc` names are verified, update Homepage links and remove the old per-service CNAMEs in the AD domain. Homepage is updated; the old CNAMEs are still there.

## Dependencies / Decisions

- A Cloudflare API token limited to DNS edits on the one zone, stored only in NPM
- An AD-integrated `svc.example.com` zone with a wildcard record pointing at NPM
- Docker network and firewall design
- Clients resolving names through the domain controllers, including WireGuard peers that need `svc` names

## Certificate and Naming Decision

Services are named under `svc.example.com`, a namespace separate from the AD domain, and use a Let's Encrypt wildcard certificate.

- **Why not self-signed:** the public site's HSTS header covers every name under the public domain, so browsers that honor it refuse to click past a self-signed certificate on internal names.
- **Why a separate namespace:** every Let's Encrypt certificate is recorded in public Certificate Transparency logs. Using `svc` keeps the AD domain name out of them, and a wildcard keeps individual service names out too.
- **Why not AD CS:** NPM can't renew AD CS certificates automatically, and every non-domain device would need the root CA installed. AD CS covers Windows and identity instead; see the [PKI Implementation Plan](../active-directory-lab/TODO-pki-implementation-plan.md).

## Validation / Completion Criteria

- [x] HTTPS works with a valid padlock in Chrome, with no click-through (Safari not yet checked)
- [ ] Certificate renewal confirmed to run automatically
- [x] Backend ports are not unintentionally exposed or directly reachable from untrusted networks: they're published on the LAN on purpose, for the direct-access fallback, and nothing is forwarded from the internet
- [ ] Direct `IP:port` fallback documented and tested: documented in Homepage; not yet tested with NPM stopped
- [ ] Proxy requests and errors are observable

## Implementation Notes

Deployed December 2026. The architecture, proxied services, test results and findings are in [Reverse Proxy Container](./reverse-proxy.md), and the steps in [Nginx Proxy Manager Installation](../../docs/reference/docker/nginx-proxy-manager-install.md). The Compose file is in [`configs/docker/nginx-proxy-manager/`](../../configs/docker/nginx-proxy-manager/).
