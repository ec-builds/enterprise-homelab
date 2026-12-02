# Reverse Proxy Deployment Plan

**Status: ⚪ Planned**  
**Type:** Implementation plan / placeholder  
**Lab:** Containerization / Docker Self-Hosted Services

## Overview

Use Nginx Proxy Manager (NPM) to publish HTTP-only web applications through a centralized HTTPS endpoint.

## Planned Work

1. Review existing NPM Docker deployment and record baseline rather than redeploying unnecessarily.
2. Inventory web applications and give each a name under `svc.example.com`, a service namespace kept separate from the AD domain.
3. Issue a Let's Encrypt wildcard certificate for `*.svc.example.com` in NPM, using the Cloudflare DNS challenge, so it renews automatically and nothing has to be reachable from the internet.
4. Place NPM and local backends on scoped Docker networks; avoid publishing unnecessary HTTP ports.
5. Configure proxy hosts, redirects, access restrictions, and logging.
6. For remote backends, document residual plaintext risk or add backend TLS where feasible.
7. Keep direct `IP:port` access as the fallback when NPM is down. Uptime Kuma keeps testing services directly, plus one check for NPM itself.
8. Once the `svc` names are verified, update Homepage links and remove the old per-service CNAMEs in the AD domain.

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

- [ ] HTTPS works with a valid padlock in Chrome and Safari, with no click-through
- [ ] Certificate renewal confirmed to run automatically
- [ ] Backend ports are not unintentionally exposed or directly reachable from untrusted networks
- [ ] Direct `IP:port` fallback documented and tested
- [ ] Proxy requests and errors are observable

## Implementation Notes

> Placeholder: record final architecture, configuration references, test results, screenshots, and lessons learned when implementation begins. Do not mark complete before validation.

**Existing baseline:** NPM already appears in the repository under `configs/docker/nginx-proxy-manager/` and [`reverse-proxy.md`](./reverse-proxy.md). This plan covers security integration and refinement, not an assumed greenfield deployment.
