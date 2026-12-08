# ⚙️ Infrastructure Automation (IaC)

**Status: 🟡 In Progress**

<img src="./diagrams/infrastructure-automation-banner.png" alt="Infrastructure & Automation Lab Banner" width="1000">

## Overview

Infrastructure automation for the homelab, combining declarative provisioning, configuration management, operational scripting, and CI/CD workflows.

The long-term goal:

> **"I can rebuild my entire lab from this Git repository."**

## Objectives

- Provision infrastructure declaratively with **Terraform / OpenTofu** and **Bicep**
- Configure Linux systems and services with **Ansible**
- Automate administrative tasks with **PowerShell** and **Python**
- Use **Cloud-init** for initial VM configuration
- Version-control infrastructure and configuration changes with **Git**
- Implement automated repository validation with **GitHub Actions**
- Align Terraform projects with **HashiCorp Terraform Associate** objectives

## Automation Model

```text
                  Git Repository
                        │
            ┌───────────┴───────────┐
            │                       │
            ▼                       ▼
     Infrastructure            GitHub Actions
      Automation               CI/CD Validation
            │                       │
            ▼                       ▼
    Terraform / Bicep         Documentation Checks
     Provisioning             Link Validation
            │
            ▼
        Cloud-init
   Initial Configuration
            │
            ▼
         Ansible
   System Configuration
            │
            ▼
    PowerShell / Python
   Operational Automation
```

Infrastructure provisioning and configuration management remain planned. GitHub Actions-based documentation validation is operational.

## Technologies

| Technology | Role | Status |
|---|---|---|
| **Terraform / OpenTofu** | Provision Proxmox VMs and Azure resources | ⚪ Planned |
| **Ansible** | Configure Linux systems, users, SSH, packages, and services | ⚪ Planned |
| **Bicep** | Define Azure-native infrastructure | ⚪ Planned |
| **Cloud-init** | Perform initial Linux VM configuration | ⚪ Planned |
| **PowerShell** | Windows and Microsoft 365 administration: [Entra ID user and group management with Microsoft Graph](../../docs/reference/microsoft/graph/microsoft-entra-user-management.md) and [script deployment through Intune](../microsoft-intune/07-powershell-script-deploy.md) | 🟡 In Progress |
| **Python** | Repository checks in CI ([reference index](../../scripts/ci/check-reference-index.py) and [placeholder IP](../../scripts/ci/check-placeholder-ips.py) checks); operational scripts planned | 🟡 In Progress |
| **Git** | Version control for automation code and configuration | 🟢 Operational |
| **GitHub Actions** | Automated repository validation and CI/CD workflows | 🟢 Operational |
| **Lychee** | Automated Markdown link validation | 🟢 Operational |

## Existing Automation

Automation already running elsewhere in the lab:

| Automation | What it does | Status |
|---|---|---|
| [EC-Builds site pipeline](../../site/README.md) | A push to the repo syncs the docs into the site, then Cloudflare builds and deploys it | 🟢 Operational |
| [Debian scripts](../../scripts/debian/) | Validate the Debian baseline and check template readiness | 🟢 Operational |
| [Hardware inventory](../../scripts/debian/debian-hardware-inventory.sh) | Reports a host's system, CPU, memory slots, disks and filesystems, as text or as Markdown for a Proxmox node's Notes | 🟢 Operational |
| [Docker Compose configs](../../configs/docker/) | Service definitions as code for about 15 services, with secrets in local `.env` files kept out of Git | 🟢 Operational |
| [Proxmox VM templates](../../docs/reference/proxmox/proxmox-debian-vm-template.md) | Debian, Windows Server 2025 and Windows 11 templates for repeatable VM builds, and the base for cloud-init and Terraform | 🟢 Operational |

## Documentation Quality Automation

GitHub Actions provides automated quality checks for the Enterprise Homelab repository.

| Workflow | Trigger | Purpose | Status |
|---|---|---|---|
| Internal Link Validation | Push / Pull Request | Validate local Markdown links and image references | 🟢 Operational |
| External Link Monitoring | Weekly / Manual | Check external URLs and fail the run (GitHub emails the failure) when one is broken | 🟡 Testing |
| Reference Index Check | Push / Pull Request to `docs/reference/` / Manual | Confirm the category table in the reference README matches the guides on disk | 🟢 Operational |

### Internal Link Validation

The `.github/workflows/internal-links.yml` workflow uses Lychee to validate repository documentation automatically.

**Implementation:**

- Runs on repository pushes and pull requests.
- Validates relative Markdown links and local image references.
- Uses offline validation to avoid external network dependencies.
- Fails when broken references are detected.
- Provides validation results through GitHub Actions.

**Validation Results:**

| Metric | Result |
|---|---:|
| Total references | 419 |
| Successful | 377 |
| Excluded | 42 |
| Errors | **0** |
| Workflow status | ✅ Passed |

The workflow successfully identified 39 broken references during initial testing. After correcting the documentation, a subsequent run completed with zero errors.

### External Link Monitoring

The `.github/workflows/external-links.yml` workflow is intended to provide scheduled validation of external documentation references.

**Configuration:**

- Runs weekly on Mondays.
- Supports manual execution through GitHub Actions.
- Checks HTTP and HTTPS references.
- Uses retries, a 10-second wait between retries, a 20-second timeout, and at most 4 checks at a time, so
  GitHub doesn't rate-limit the run with 503 errors.
- Accepts 403 and 429 responses, which some sites return to automated checks even when the page exists.
- Fails the run when a broken external link is found; GitHub's failed-workflow email is the alert.

External link monitoring remains under validation until a scheduled run completes with these settings.

### Reference Index Check

The `.github/workflows/reference-index.yml` workflow runs `scripts/ci/check-reference-index.py`, which keeps
the category table in `docs/reference/README.md` accurate.

- Runs on pushes and pull requests that change `docs/reference/` or the script, and by hand from the Actions tab.
- Counts the guides in each category folder and its subfolders (excluding `README.md` files).
- Fails and lists every mismatch: a wrong count, a category missing from the table, or a table row with no folder.
- Leaves the fix to a person, so the table's descriptions stay hand-written.

### Placeholder IP Check

The `.github/workflows/placeholder-ips.yml` workflow runs `scripts/ci/check-placeholder-ips.py`, which keeps
the docs' example addresses consistent with the [Assigned Addresses](../../docs/standards/ip-addressing.md#assigned-addresses)
table in the placeholder IP addressing standard.

- Runs on pushes and pull requests that change docs, configs or scripts, and by hand from the Actions tab.
- Fails when a doc uses a `10.0.0.x` address that isn't in the table, so every example address is assigned once.
- Fails when a host is written next to an address that isn't its own, such as `adguard-lab-01` at another host's address.
- Leaves the fix to a person: correct the doc, or add the new host to the table at the next free address in its block.

## Key Tasks

### Completed

- [x] Establish Git-based version control
- [x] Implement GitHub Actions for internal documentation validation
- [x] Configure automated Markdown link checking with Lychee
- [x] Resolve initial broken internal references
- [x] Validate successful CI execution with zero link errors

### In Progress

- [ ] Validate scheduled external link monitoring and failure email

### Planned

- [ ] Provision Proxmox VMs from templates with Terraform
- [ ] Deploy NUT clients to the Proxmox nodes with Ansible: see [Ansible NUT Client Deployment](./TODO-ansible-nut-clients.md)
- [ ] Build an Ansible server baseline for users, SSH, packages, and security settings
- [ ] Recreate Azure lab resources using Terraform and Bicep
- [ ] Automate Docker host deployment
- [ ] Automate Active Directory administration with PowerShell
- [ ] Implement secure secrets management
- [ ] Document the full rebuild procedure

## Folder Structure

```text
infrastructure-automation/
├── terraform/       # Proxmox and Azure provisioning
├── bicep/           # Azure-native infrastructure
├── ansible/         # Playbooks, roles, and inventories
├── scripts/         # PowerShell and Python utilities
└── docs/            # Runbooks and implementation notes
```

Repository-wide CI/CD workflows are maintained separately:

```text
.github/
└── workflows/
    ├── internal-links.yml
    ├── external-links.yml
    ├── placeholder-ips.yml
    └── reference-index.yml

scripts/ci/
├── check-placeholder-ips.py
└── check-reference-index.py
```

## Security

Credentials, state files, vault passwords, private keys, and other secrets will not be committed to the repository.

Sanitized examples and templates will be used where configuration examples are required.

GitHub Actions workflows use restricted repository permissions appropriate to their functions.

> [!NOTE]
> **Infrastructure automation:** Terraform / Bicep provision infrastructure → Cloud-init performs initial configuration → Ansible configures systems and services → PowerShell / Python automate operational tasks.
>
> **Repository automation:** GitHub Actions executes automated validation → Lychee checks documentation references → Results are reported through CI/CD workflows.