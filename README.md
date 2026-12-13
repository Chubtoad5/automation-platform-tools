# Automation Platform Tools

An unofficial prerequisite toolkit for deploying [Dell Automation Platform](https://www.dell.com/en-us/lp/dt/automation-platform) on-premise. The `ap-tools` script automates provisioning of a single- or multi-node RKE2 Kubernetes cluster together with the supporting infrastructure services (registry, storage, backups, monitoring) required by the Automation Platform bundle.

> **Disclaimer** &mdash; This repository is not associated with Dell Technologies and is not officially supported. The tooling is based on system requirements from official Dell Automation Platform documentation and leverages open-source components. While it follows common best practices, it may not be suitable for every enterprise environment. Consult the upstream vendor documentation (linked at the bottom) for production guidance.

---

## Table of Contents

- [Quick Start (single-node)](#quick-start-single-node)
- [Using the Integrated Skills](#using-the-integrated-skills)
- [Manual Installation Guides](#manual-installation-guides)
- [Architecture Overview](#architecture-overview)
- [Feature Summary](#feature-summary)
- [CLI Reference](#cli-reference)
- [Configuration Variables](#configuration-variables)
- [Usage Examples](#usage-examples)
- [Host Prerequisites](#host-prerequisites)
- [Registry CA Certificate guidance](#registry-ca-certificate-guidance)
- [Single Sign-On (OIDC)](#single-sign-on-oidc)
- [Network Requirements](#network-requirements)
- [Operational Notes](#operational-notes)
- [Open-Source References](#open-source-references)
- [Dell Technologies References](#dell-technologies-references)
- [Author Notes](#author-notes)

---

## Quick Start (single-node)

New to this tool? This is the fastest path to a working **single-node** Dell Automation Platform (DAP)
install. Multi-node and the advanced components are covered later — start here.

> **Single node or multi-node?** A single node is simplest and is the right choice for labs, demos, and
> most proofs-of-concept. Choose **multi-node** only when you need high availability or more capacity
> than one host provides. If unsure, start single-node and see [Going multi-node](#multi-node-clusters)
> when you're ready.

### Step 1 — Prepare a host

Provision **one Linux VM or server** — on vSphere, Proxmox, a cloud, or bare metal, your choice — that
meets:

| Requirement | Value |
|:--|:--|
| CPU | **18 vCPU** |
| RAM | **36 GB** — the `install ap-bundle` pre-flight measures **allocatable** memory and requires **34 GB**; RKE2 + the OS reserve ~2 GB, so provision 36 GB. A host provisioned with exactly 34 GB fails the check. |
| Disk | **1 TB SSD minimum.** DAP 2.1.1.3 (like 2.1.1.0) enforces **850 GB of allocatable *ephemeral-storage*** on every node. Allocatable is always below the raw filesystem size, so a host with exactly 850 GB will not reliably pass — 1 TB is the safe target. |
| OS | Ubuntu 22.04+, RHEL 9.2+, or SLES 15 SP7 (x86_64) |
| Network | A **static IP** (or DHCP reservation) |
| Hostname | Lowercase letters, numbers, and hyphens only (DNS-1123) |

### Step 2 — Create DNS records

Pick a base domain (e.g. `mydomain.lab`) and create **A records pointing at the host's IP**. The
`portal`/`orchestrator` names are required; the two `mtls-` names are **hard requirements** for device
authentication:

| Record | Example |
|:--|:--|
| Portal | `portal.myhost.mydomain.lab` |
| Orchestrator | `orchestrator.myhost.mydomain.lab` |
| Orchestrator mTLS | `mtls-orchestrator.myhost.mydomain.lab` |
| Orchestrator mTLS recovery | `mtls-recovery-orchestrator.myhost.mydomain.lab` |

> **Tip:** a single wildcard record — `*.myhost.mydomain.lab` → host IP — covers all of these at once.
> Avoid `.local` domains. (Multi-node also needs a shared cluster/API name — see
> [Network Requirements](#network-requirements).)

> **No DNS server?** `ap-tools` can run one for you. On a **separate** small host:
> `sudo BASE_DOMAIN=mydomain.lab HOST_FQDN=myhost.mydomain.lab DNS_DAP_IP=<DAP host IP> ./ap-tools install dns-server`
> installs a Technitium DNS Server and seeds all four records (plus the registry / SeaweedFS names when you
> give `DNS_REGISTRY_IP` / `DNS_SWFS_IP`). Then point the DAP host at it and continue — see
> [DNS Server (Technitium)](#dns-server-technitium).

### Step 3 — Have a container registry ready

DAP pulls its images from an OCI registry. Either:
- **Don't have one?** Let `ap-tools` install Harbor for you (step 4b below), or
> **Tip:** `ap-tools` can install Harbor on this host, or you can use a separate host if you would like to separate the registry from the DAP orchestrator
- **Already have one** (Harbor or any OCI registry)? Have its `host:port`, username, and password ready.

### Step 4 — Install

```bash
# Get the tool
git clone https://github.com/Chubtoad5/automation-platform-tools.git
cd automation-platform-tools
chmod +x ap-tools

# a) Install the RKE2 Kubernetes cluster (minimum: just the subcommand; set BASE_DOMAIN so the
#    generated service FQDNs match the DNS records you created in Step 2)
sudo BASE_DOMAIN=mydomain.lab ./ap-tools install rke2

# b) ONLY if you need a registry — install Harbor on this host. Choose its admin password here (without
#    SWFS_HARBOR_PASS it's 'changeme') and give the same one to -registry in step c.
#    NOTE: if you would rather the registy live on a separate host, clone this repo to a separate host and install harbor there, then continue to step c. 
sudo BASE_DOMAIN=mydomain.lab SWFS_HARBOR_PASS='My-Registry-Pass1' ./ap-tools install harbor

# c) Stage the DAP bundle. Required: -registry <host:port> <user> <pass>. Recommended: BASE_DOMAIN
#    plus your admin identity. (If you ran step 4b, the registry is registry.<hostname>.<domain>:8443.)
sudo BASE_DOMAIN=mydomain.lab ORG_NAME="My Org" EMAIL=admin@mydomain.lab \
  ./ap-tools install ap-bundle -registry registry.myhost.mydomain.lab:8443 admin 'My-Registry-Pass1'
```

> `install ap-bundle` tries the `-registry` login before it downloads the bundle, and stops if the registry refuses it.

> **Important:** `install ap-bundle` **does not deploy DAP**. It downloads and stages the bundle, then
> writes a ready-to-run command to `ap-install-upgrade-cmd.txt`. Open that file and run the
> `install-upgrade.sh` command it contains to actually deploy — this final step takes 20–40 minutes.

### Step 5 — Log in

When `install-upgrade.sh` reports success, open `https://portal.myhost.mydomain.lab` and sign in with
the initial credentials `administrator` / `Temporary@123` — **you must change the password on first
login**.

### Step 6 (optional) — Add Dell Distributed Private Cloud

[Dell Distributed Private Cloud](https://www.dell.com/en-us/lp/dt/automation-platform) (DDPC) is an
add-on bundle that installs **into the running DAP orchestrator** (same cluster, same namespace). Once
DAP is up and healthy:

```bash
# Stages the DDPC bundle: pre-checks the cluster, the DAP version, the registry and the free headroom,
# downloads + extracts the bundle, and writes a ready-to-run command to ddpc-install-upgrade-cmd.txt.
sudo BASE_DOMAIN=mydomain.lab ./ap-tools install ddpc-bundle -registry registry.myhost.mydomain.lab:8443 admin 'My-Registry-Pass1'
```

Then run the `install-upgrade.sh` command from `ddpc-install-upgrade-cmd.txt`. `-registry` is optional
here — without it the orchestrator's existing `docker-secret` registry is reused. See
[Dell Distributed Private Cloud Add-on](#dell-distributed-private-cloud-add-on).

> **Prefer to do it by hand?** The [manual installation guides](docs/README.md) walk through the same
> install step by step without the script — starting with
> [DAP + DDPC on Ubuntu 24.04](docs/dap-install/ubuntu-dap-ddpc-manual-install.md).

That is the single-node happy path. For multi-node, the optional components (Velero backups,
monitoring, SeaweedFS), air-gapped installs, the full CLI reference, and every configuration variable,
read on.

---

## Using the Integrated Skills

Prefer to let an AI coding agent drive the deployment instead of running the commands by hand? This
repository ships a portable, **intake-first** deployment skill so an agent can interview you for your
topology, hosts, DNS, registry, and identity, confirm a plan, run a preflight check, and then install
the components in the correct order. The same procedure is packaged for several agent tools — pick the
one you use.

### Claude Code

Install it as a plugin from this repo's bundled marketplace:

```bash
/plugin marketplace add Chubtoad5/automation-platform-tools
/plugin install deploy-dell-ap@Chubtoad5/automation-platform-tools
```

Then start it with `/deploy-dell-ap:deploy-dell-ap`.

Or skip the marketplace and copy the skill folder directly — globally (all projects) or scoped to one
project:

```bash
# Global (available everywhere)
cp -r skills/deploy-dell-ap ~/.claude/skills/deploy-dell-ap

# Project-scoped (run from your project root)
cp -r skills/deploy-dell-ap .claude/skills/deploy-dell-ap
```

Copied this way it is invoked as `/deploy-dell-ap`.

### Devin

Paste the contents of [`devin/deploy-dell-ap.devin.md`](devin/deploy-dell-ap.devin.md) into Devin as a
Playbook, then ask Devin to deploy Dell Automation Platform.

### Cursor, Codex, and other agents

Point your agent at the repository-root [`AGENTS.md`](AGENTS.md). It routes the agent to the same skill
and its `reference/` files, and spells out the conventions (run as root on the target host, the install
order, and "verify after exit 0").

### What every path does

All four entry points run the **same** procedure and never install before you confirm: intake
(topology → SSH key or password → DNS → registry → identity) → echo the plan back and wait for your go
→ preflight validation on each host → ordered install (`install rke2` → optional `install harbor` →
`install ap-bundle` → run the generated `install-upgrade.sh`). The skill is documentation plus a
preflight script — it does **not** modify `ap-tools` itself.

---

## Manual Installation Guides

The [`docs/`](docs/README.md) folder holds step-by-step guides for installing DAP **by hand**, using the
same versions and settings as `ap-tools`:

- [Manual Install: DAP + DDPC on Ubuntu 24.04 (connected, single-node)](docs/dap-install/ubuntu-dap-ddpc-manual-install.md)

Guides for Harbor, air-gapped installs, other Linux distributions and multi-node clusters are planned.

---

## Architecture Overview

`ap-tools` orchestrates several helper scripts pulled at runtime from companion repositories from [Chubtoad5](https://github.com/Chubtoad5):

| Helper | Repository | Purpose |
|:-------|:-----------|:--------|
| `install_packages.sh` | `install-packages` | OS package installation (online/offline/save) |
| `image_pull_push.sh` | `images-pull-push` | Container image pull, push, and registry cert handling |
| `rke2_installer.sh` | `rke2-installer` | RKE2 install, join, push, save, upgrade, Velero, and monitoring |
| `install_harbor.sh` | `harbor-registry-installer` | Harbor OCI registry deployment |
| `install-seaweedfs` | `seaweedfs-installer` | SeaweedFS object/file storage deployment |
| `technitium_dns_installer.sh` | `technitium-dns-installer` | Bare-metal Technitium DNS Server (zones/records, forwarders, DNSSEC, DHCP) |

## Feature Summary

| Capability | Description |
|:-----------|:------------|
| **RKE2 Kubernetes** | Single- or multi-node RKE2 cluster with Calico CNI, Longhorn storage, MetalLB load balancer, and HAProxy ingress. |
| **Dell AP Bundle** | Downloads, extracts, and prepares the Automation Platform install bundle; outputs the final install command. |
| **Harbor Registry** | Deploys a Harbor OCI registry with self-signed TLS and pre-created project paths. |
| **SeaweedFS** | Deploys a single-node SeaweedFS instance providing S3, Filer, SMB, and NFS interfaces for artifact storage. |
| **DNS Server** | Deploys a bare-metal Technitium DNS Server on a dedicated host and seeds the DAP portal/orchestrator/`mtls-*`, registry and SeaweedFS A records from a few IP inputs — no hand-made records needed. |
| **Velero Backup** | Installs Velero with AWS/S3 plugin, Longhorn CSI snapshot support, and scheduled backups to SeaweedFS S3. |
| **Monitoring** | Deploys kube-prometheus-stack and Fluent Bit with remote-write to an external Prometheus/Loki host and ServiceMonitor auto-discovery. |
| **Air-Gapped / Offline** | Packages all binaries, images, and charts into `ap-offline.tar.gz` for fully disconnected installations. |
| **Registry Push** | Pulls all required container images and pushes them to a user-specified registry. |
| **DAP and DDPC Upgrade** | Checks a running DAP or its DDPC add-on, stages the new bundle, writes the upgrade command, and verifies the result afterwards. |
| **RKE2 Upgrade** | Upgrades RKE2 cluster nodes (server, agent, or both) to a target version using system-upgrade-controller. |
| **Cluster Join** | Joins additional server or agent nodes to an existing RKE2 cluster. |
| **Uninstall** | Per-component `uninstall` flows that revert only what ap-tools and its sub-installers changed, driven by recorded install state (`/var/lib/ap-tools/state.env`). |
| **Host Config Helpers** | `config hostname` (FQDN + marker-tagged `/etc/hosts`) and `config static-ip` (generate-first; apply with `netplan try` / NetworkManager auto-revert). |
| **inputs.env** | Optional sourced inputs file with `CLI env > inputs.env > defaults` precedence; template in `inputs.env.example`. |
| **Re-run / Reconcile** | `install rke2` on an already-running node reconciles instead of failing: unchanged config no-ops, changed config applies with `RKE2_RECONFIGURE=true`, and add-ons re-apply via `helm upgrade --install`. |

---

## CLI Reference

### Synopsis

```
ap-tools [COMMAND] [OPTIONS]
```

The script must be run as **root** (or via `sudo`), except `version` on its own. Air-gapped mode is auto-detected when `ap-offline.tar.gz` is present in the working directory.

### Commands

#### `install <component>`

Installs a component and its dependencies. When `ap-offline.tar.gz` is present, installation runs in air-gapped mode automatically.

| Component | Description | Required Options |
|:----------|:------------|:-----------------|
| `rke2` | Provisions an RKE2 server node with Helm, MetalLB, HAProxy ingress, Longhorn, and k9s. | None (optional: `-registry`, `-tls-san`, `push`) |
| `ap-bundle` | Extracts the Dell AP install bundle, runs preflight checks, configures the host, and outputs the `install-upgrade.sh` command. | `-registry` |
| `ddpc-bundle` | Stages the **Dell Distributed Private Cloud** add-on on top of an existing, healthy DAP install: pre-checks the cluster, the deployed DAP version, the registry and the resource headroom, extracts the bundle, and outputs its `install-upgrade.sh` command (`ddpc-install-upgrade-cmd.txt`). | None (optional: `-registry` — omitted, the orchestrator's `docker-secret` registry is reused) |
| `harbor` | Deploys a Harbor registry with auto-generated self-signed certificates and pre-created projects. | None |
| `swfs` | Deploys a single-node SeaweedFS server with S3, Filer, optional SMB/NFS, and Caddy reverse proxy. | None (optional: `-registry`, `push`) |
| `dns-server` | Deploys a bare-metal **Technitium DNS Server** on this host via `technitium_dns_installer.sh` and seeds the DAP / registry / SeaweedFS A records from `DNS_DAP_IP`, `DNS_REGISTRY_IP`, `DNS_SWFS_IP`, `DNS_EXTRA_RECORDS`. Meant for a **dedicated** host: it binds `:53` and takes over the host resolver, so an active RKE2 node is refused unless `DNS_ALLOW_COLOCATION=true`. | None. `-registry`, `push` and `-tls-san` are rejected (no images, no cluster role). |
| `velero` | Installs Velero with CSI snapshot support, Longhorn integration, and SeaweedFS S3 backend. | Requires `VELERO_S3_URL`, `VELERO_S3_ACCESS_KEY`, `VELERO_S3_SECRET_KEY` set in script. Optional: `push`, `-registry`. |
| `monitoring` | Deploys kube-prometheus-stack and Fluent Bit; configures remote-write and ServiceMonitor auto-discovery. | Requires `MONITORING_HOST` set in script. |

#### `offline-prep`

Creates `ap-offline.tar.gz` containing all binaries, container images, Helm charts, OS packages and the Technitium DNS Server bundle for a fully disconnected installation. Cannot be combined with `install`, `push`, or `join`. Requires an active internet connection (including `download.technitium.com` and `dot.net` for the DNS bundle, which is always included).

**For a cluster that already runs.** The bundle's RKE2 is `RKE2_VERSION` at the time of `offline-prep`, v1.36.6 by
default, and an air-gapped node can install only that version. To re-run `install rke2` on, or join a node to, a
cluster on another version (v1.34.5 for clusters built by ap-tools v1.3.0 or earlier), build the bundle with that
version: `sudo RKE2_VERSION=v1.34.5+rke2r1 ./ap-tools offline-prep`. With the default bundle, rke2-installer refuses
before it changes anything.

#### `version`

Prints the `ap-tools` version and the release of each sub-tool it fetches, plus the releases an extracted
`ap-offline.tar.gz` holds. It changes nothing, needs no root, and can't be combined with other commands or options. See
[Sub-tool releases](#sub-tool-releases).

#### `upgrade dap [verify]` and `upgrade ddpc [verify]`

Upgrades a running Dell Automation Platform, or its DDPC add-on, to the version in `AP_BUNDLE_URL` or `DDPC_BUNDLE_URL`. Like `install ap-bundle`, they check, stage the bundle and write the command; you run it. With `verify`, they check the result afterwards. See [Upgrading DAP and DDPC](#upgrading-dap-and-ddpc).

`upgrade dap` needs an API client with an **orchestrator** admin role (`DAP_CLIENT_ID`, `DAP_CLIENT_SECRET`). `upgrade ddpc` needs none. `-registry` is only for `upgrade ddpc`, and rarely needed.

#### `upgrade rke2 <server|agent|both> <stable|version>`

Upgrades RKE2 cluster nodes using the system-upgrade-controller. Delegates to `rke2_installer.sh`.

| Parameter | Description |
|:----------|:------------|
| `server` | Upgrades control-plane nodes only. |
| `agent` | Upgrades worker nodes only. |
| `both` | Upgrades all nodes (servers first, then agents). |
| `stable` | Uses the latest stable RKE2 release channel. Refused when that's more than one Kubernetes minor version ahead of the cluster. |
| `<version>` | A specific RKE2 version (e.g., `v1.35.10+rke2r1`). |

Optional: `-registry` to pull/push upgrade images through a private registry.

Upgrade **one Kubernetes minor version at a time**. rke2-installer v2.0.0 refuses a step that skips one, and names the
version in between. A cluster built by ap-tools v1.3.0 or earlier runs v1.34.5, so it goes v1.34.5 → v1.35.10 → v1.36.6.
The move to 1.36 also keeps Traefik off on a single-server cluster. With more than one server, the upgrade stops first
and prints a `rke2-traefik` line to add to each server's `/etc/rancher/rke2/config.yaml`; add it on every server, then
run the upgrade again. Upgrading an existing DAP cluster to 1.36 hasn't been tested end to end yet.

#### `push`

Pulls all RKE2 and utility container images from upstream registries and pushes them to a specified local registry. Does **not** push Dell Automation Platform images (those are handled by `install-upgrade.sh`).

Requires: `-registry`

#### `join <server|agent> <server-fqdn> <join-token>`

Joins the current host to an existing RKE2 cluster.

| Role | Description |
|:-----|:------------|
| `server` | Joins as a control-plane node. Supports `-tls-san` and `-registry`. |
| `agent` | Joins as a worker-only node. Supports `-registry`. |

#### `uninstall <component> [--purge-cache]`

Mirrors `install`: removes the component while reverting **only** what ap-tools and its
sub-installers changed. ap-tools records host state at install time in
`/var/lib/ap-tools/state.env` (mode 0600): prior multipathd/iscsid enablement, whether
docker/`/etc/multipath.conf` pre-existed, and what ap-tools itself installed (helm, k9s,
longhornctl, registry CA trust, sysctl file, NTP config). The sub-installers keep their
own state files for the same purpose.

| Component | Behavior |
|:----------|:---------|
| `rke2` | **Destructive.** Delegates to `rke2_installer.sh uninstall` (tears down the node; on the last server this destroys ALL Longhorn PVs, i.e. all of DAP's data), deletes Longhorn's data on this host (`/var/lib/longhorn`; in a custom `PVC_DATA` only Longhorn's own entries, never the folder or anything else in it), then reverts ap-tools' own host changes per the state file. |
| `harbor` | **Destructive.** Delegates to `install_harbor.sh uninstall-harbor`. Only explicitly-set env values are forwarded so Harbor's own recorded `.install-env` stays authoritative. `PURGE_DATA=true` passes through. |
| `swfs` | **Destructive.** Delegates to `install-seaweedfs uninstall` (its recorded install state governs SMB/NFS/user cleanup). `SWFS_REMOVE_IMAGES=true` passes through. |
| `dns-server` | **Destructive.** Delegates to `technitium_dns_installer.sh uninstall`: stops and removes the DNS server and restores this host's resolver from the installer's own recorded state. Zone/config data in `/etc/dns` is kept unless `PURGE_DATA=true`; the .NET runtime stays unless `DNS_REMOVE_DOTNET=true`. Only explicitly-set values are forwarded. Hosts that resolve through this server lose name resolution. **Reinstalling after a keep-data uninstall:** the preserved `/etc/dns` still holds the admin password, so the next `install dns-server` must use the same `DNS_ADMIN_PASSWORD` (or pass the old one as `DNS_ADMIN_CURRENT_PASSWORD`); `PURGE_DATA=true` resets to factory. |
| `velero` | Removes Velero from the cluster (namespace, CRDs, VolumeSnapshotClass, CLI). **S3 backups are kept.** |
| `monitoring` | `helm uninstall` of kube-prometheus-stack + Fluent Bit and removal of the `monitoring` namespace. The external monitoring host is not touched. |
| `ap-bundle` | Removes the DAP **staging**: registry CA from the system trust store, the docker `certs.d` entry, the extracted `bundle/` tree, `ap-install-upgrade-cmd.txt`, and what `upgrade dap` staged. It does **not** uninstall DAP itself — DAP runs inside the cluster and is removed with `uninstall rke2` (or Dell's own procedure) — and does **not** remove docker. |
| `ddpc-bundle` | Removes the DDPC **staging**: the extracted `ddpc-bundle/` tree, `ddpc-install-upgrade-cmd.txt`, what `upgrade ddpc` staged (the zip is kept unless `--purge-cache`), and the registry CA / docker `certs.d` entry **only if** `install ddpc-bundle -registry` targeted a registry other than the one DAP itself uses (the ap-bundle registry trust stays). It does **not** uninstall DDPC itself — it prints the `helm uninstall` + configmap/secret cleanup commands that do. |

Destructive targets (`rke2`, `harbor`, `swfs`, `dns-server`) require typing `yes-destroy` at a prompt.
Set `AP_ASSUME_YES=true` to skip the prompt in automation.

`--purge-cache` additionally deletes the ~20 GB working cache (`$PWD/ap-install`: bundle
zip, cached sub-installers, Helm charts, staged images). Valid with any uninstall target.

#### `config hostname <fqdn>`

Host-preparation helper: sets the hostname via `hostnamectl` and reconciles a
marker-tagged `/etc/hosts` entry (the `127.0.1.1` line on Debian-family systems;
`<MGMT_IP> <fqdn> <short>` on Rocky/RHEL/Leap). Validates the FQDN and **refuses to run
while an RKE2 service is active** — the hostname is the node's identity. Run it before
`install rke2`/`join`.

#### `config static-ip ...`

```
config static-ip -ip <addr>/<prefix> -gw <gateway> -dns <srv1[,srv2]> [-domain <search>] [-interface <if>] [--apply] [--force-ssh-interface]
config static-ip commit
```

By default this **generates and validates only** — it prints exactly what would be
applied (netplan YAML on Ubuntu/Debian; `nmcli` commands on Rocky/RHEL/Leap 16) and
changes nothing. Add `--apply` to activate it:

- **Ubuntu/Debian:** writes `/etc/netplan/99-ap-tools-static.yaml` and runs
  `netplan try --timeout 120` — confirm interactively to keep it; a lost session
  auto-reverts after 120 s.
- **Rocky/RHEL/Leap 16:** applies via NetworkManager after scheduling a 120 s
  auto-revert to the previous settings; confirm the change with
  `config static-ip commit` before the timer fires.

The interface defaults to the detected management interface. The helper **refuses to
modify the interface carrying your SSH session** unless `--force-ssh-interface` is given.

### Options

#### `-tls-san <fqdn-or-ip>`

Adds an additional Subject Alternative Name to the RKE2 API server certificate. Required for multi-node clusters where nodes connect through a shared cluster FQDN or VIP.

Valid with: `install rke2`, `join server`.

#### `-registry <host:port> <username> <password>`

Configures a private registry for container images. The value must be an FQDN or IPv4 address with a port (e.g., `registry.lab:8443`). Do not include `https://`.

Valid with: `install rke2`, `install ap-bundle`, `install ddpc-bundle`, `install swfs`, `push`, `join`, `upgrade rke2`, `upgrade ddpc`.

Any password works as typed (spec 21): ap-tools passes it to each sub-tool as one argument, so spaces, `*`, `?`, `[`
and every other symbol arrive whole. Put it in single quotes on the command line, so your shell leaves it alone, for
example `-registry reg.lab:443 admin 'Pa$$ w0rd!'`; a `'` inside is written `'\''`. The user name can't contain `:` or
start or end with a space, because a registry login can't carry them. The command block `install ap-bundle` and
`install ddpc-bundle` write for Dell's installer single-quotes every value too, so pasting it into a terminal keeps a
`!`, `$` or quote in the password.

#### `-h`, `--help`

Prints the usage summary and exits.

### Valid Command Combinations

The script validates argument combinations at startup. The following table shows supported permutations:

| Command | Example |
|:--------|:--------|
| `install rke2` | `./ap-tools install rke2` |
| `install rke2 -tls-san <fqdn>` | `./ap-tools install rke2 -tls-san cluster.lab` |
| `install rke2 -registry <r> <u> <p>` | `./ap-tools install rke2 -registry reg.lab:443 admin 'pass'` |
| `install rke2 -registry <r> <u> <p> -tls-san <fqdn>` | `./ap-tools install rke2 -registry reg.lab:443 admin 'pass' -tls-san cluster.lab` |
| `install rke2 push -registry <r> <u> <p>` | `./ap-tools install rke2 push -registry reg.lab:443 admin 'pass'` |
| `install rke2 push -registry <r> <u> <p> -tls-san <fqdn>` | `./ap-tools install rke2 push -registry reg.lab:443 admin 'pass' -tls-san cluster.lab` |
| `install ap-bundle -registry <r> <u> <p>` | `./ap-tools install ap-bundle -registry reg.lab:443 admin 'pass'` |
| `install ddpc-bundle` | `./ap-tools install ddpc-bundle` (reuses the orchestrator's `docker-secret` registry) |
| `install ddpc-bundle -registry <r> <u> <p>` | `./ap-tools install ddpc-bundle -registry reg.lab:443 admin 'pass'` |
| `install harbor` | `./ap-tools install harbor` |
| `install swfs` | `./ap-tools install swfs` |
| `install dns-server` | `DNS_DAP_IP=10.0.0.50 ./ap-tools install dns-server` (no `push`/`-registry`/`-tls-san`) |
| `install velero` | `./ap-tools install velero` |
| `install monitoring` | `./ap-tools install monitoring` |
| `push -registry <r> <u> <p>` | `./ap-tools push -registry reg.lab:443 admin 'pass'` |
| `join server <fqdn> <token>` | `./ap-tools join server node1.lab K10...` |
| `join server <fqdn> <token> -tls-san <fqdn>` | `./ap-tools join server node1.lab K10... -tls-san cluster.lab` |
| `join server <fqdn> <token> -registry <r> <u> <p>` | `./ap-tools join server node1.lab K10... -registry reg.lab:443 admin 'pass'` |
| `join server <fqdn> <token> -registry <r> <u> <p> -tls-san <fqdn>` | `./ap-tools join server node1.lab K10... -registry reg.lab:443 admin 'pass' -tls-san cluster.lab` |
| `join agent <fqdn> <token>` | `./ap-tools join agent node1.lab K10...` |
| `join agent <fqdn> <token> -registry <r> <u> <p>` | `./ap-tools join agent node1.lab K10... -registry reg.lab:443 admin 'pass'` |
| `upgrade dap` | `./ap-tools upgrade dap` |
| `upgrade dap verify` | `./ap-tools upgrade dap verify` |
| `upgrade ddpc` | `./ap-tools upgrade ddpc` |
| `upgrade ddpc -registry <r> <u> <p>` | `./ap-tools upgrade ddpc -registry reg.lab:443 admin 'pass'` (only when DDPC was installed with `-registry`) |
| `upgrade ddpc verify` | `./ap-tools upgrade ddpc verify` |
| `upgrade rke2 server <version>` | `./ap-tools upgrade rke2 server v1.35.10+rke2r1` |
| `upgrade rke2 agent <version>` | `./ap-tools upgrade rke2 agent v1.35.10+rke2r1` |
| `upgrade rke2 both <version>` | `./ap-tools upgrade rke2 both v1.36.6+rke2r1` |
| `upgrade rke2 both <version> -registry <r> <u> <p>` | `./ap-tools upgrade rke2 both v1.36.6+rke2r1 -registry reg.lab:443 admin 'pass'` |
| `upgrade rke2 both stable` | `./ap-tools upgrade rke2 both stable` (only when the cluster is one minor version behind stable) |
| `offline-prep` | `./ap-tools offline-prep` |
| `version` | `./ap-tools version` |
| `uninstall <component>` | `./ap-tools uninstall rke2` |
| `uninstall <component> --purge-cache` | `./ap-tools uninstall ap-bundle --purge-cache` |
| `config hostname <fqdn>` | `./ap-tools config hostname node1.edge.lab` |
| `config static-ip ...` | `./ap-tools config static-ip -ip 10.0.0.50/24 -gw 10.0.0.1 -dns 10.0.0.2` |
| `config static-ip commit` | `./ap-tools config static-ip commit` |

---

## Configuration Variables

All user-configurable variables are defined at the top of the `ap-tools` script using the
override-friendly `VAR="${VAR:-default}"` form — **every** variable below can be set via
the environment (e.g., `sudo MGMT_IP=10.0.0.5 ./ap-tools install rke2`) without editing
the script.

**inputs.env:** ap-tools also sources an optional inputs file before applying defaults.
Copy `inputs.env.example` (shipped in the repo and inside `ap-offline.tar.gz`) to
`inputs.env` in the directory you run ap-tools from — or point `AP_TOOLS_ENV_FILE=<path>`
at it — and uncomment the variables you want. Because the file keeps the same
`VAR="${VAR:-value}"` form, precedence is always:

```
CLI environment  >  inputs.env  >  script defaults
```

There is zero behavior change when the file is absent. ap-tools refuses to source a
world-writable inputs file; keep it `chmod 600` if it holds credentials.

**Passwords in inputs.env** use single quotes: `SWFS_HARBOR_PASS=${SWFS_HARBOR_PASS:-'my pa$$word!'}`.
Everything inside them is taken as typed; write a `'` inside as `'\''`. In the double-quoted form, bash would
expand `$` and `` ` `` and change `"`, `\` and `}`. ap-tools checks the file with `bash -n` first, and stops with a
message naming it if bash can't read it, for example with a quote left open. Before 1.3.0 such a file was read only up
to the problem, and the rest fell back to the defaults, `changeme` among them.

### Global

| Variable | Default | Description |
|:---------|:--------|:------------|
| `DEBUG` | `1` | Debug output. `1` = verbose, `0` = suppress helper output. |
| `MGMT_IP` | Auto-detected (`hostname -I`) | Primary management IP. Used as the RKE2 node-ip and service bind address. Override for multi-homed hosts. |
| `LB_IP` | `$MGMT_IP` | **Ingress** VIP for the portal/orchestrator (MetalLB pool) — *not* an API-server load balancer. Single-node: defaults to the node's own IP (leave it). **Multi-node:** set to a dedicated free IP in the nodes' L2 subnet (outside DHCP, not a node IP) so the portal/orchestrator stay reachable if the owning node fails (MetalLB re-elects a speaker). Point `portal.*`/`orchestrator.*`/`mtls-*` DNS at it. |
| `LB_VIP` | _(empty)_ | **Deprecated alias for `LB_IP`** — still honored if set (it overrides `LB_IP`), but prefer `LB_IP`. |
| `NTP_SERVERS` | _(empty)_ | Optional space/comma-separated NTP server list. Forwarded to `rke2_installer.sh`, which now owns NTP configuration on cluster nodes during `install rke2` and every `join` (chrony if present, else systemd-timesyncd; same `# ap-tools NTP` marker, so hosts configured by earlier ap-tools versions reconcile). Re-verified during `install ap-bundle`. Clock skew across nodes breaks etcd, TLS, and DAP tokens. When empty, the OS default time source is left unchanged. |
| `COREDNS_HOSTS` | _(empty)_ | Optional in-cluster DNS pins for `install rke2`, as `<fqdn>=<ipv4>` (comma or space separated). Forwarded to `rke2_installer.sh`, which renders them as an extra CoreDNS server block (kept on re-runs). Only needed for **split-horizon** DNS: when LAN DNS points `portal.<HOST_FQDN>` / `orchestrator.<HOST_FQDN>` at a TLS-terminating reverse proxy (e.g. one with a publicly trusted certificate), pin both names to the ingress VIP so DAP's own services keep reaching the platform directly — they trust only DAP's CA, and routing them through the proxy makes every plugin call fail with 403. Example: `COREDNS_HOSTS="portal.dap.example.com=10.0.0.50,orchestrator.dap.example.com=10.0.0.50"`. |
| `BASE_DOMAIN` | `edge.lab` | Base DNS domain appended to hostnames. |
| `HOST_FQDN` | `$(hostname).$BASE_DOMAIN` (a hostname that is already an FQDN is used as-is) | Base FQDN the portal/orchestrator/`mtls-*`, registry and SeaweedFS names derive from (see [Naming Conventions](#naming-conventions)). **Multi-node: set this to the cluster name on `install ap-bundle`** so those FQDNs match the DNS pointing at the ingress VIP (otherwise the pre-flight checks `portal.<hostname>` and aborts). |
| `SWFS_HARBOR_USER` | `admin` | Shared username for Harbor and SeaweedFS basic auth. On Harbor, another name becomes a second system administrator, because Harbor can't rename `admin`. That needs a `SWFS_HARBOR_PASS` stronger than the default: 8 or more characters, with a lowercase letter, an uppercase letter and a number. |
| `SWFS_HARBOR_PASS` | `changeme` | Shared password for Harbor and SeaweedFS basic auth. Any 8 to 128 printable characters work as typed, spaces and every symbol included (spec 21). Control characters are refused. Harbor sets one its own setup files can't carry (a `$` before a letter, `_`, `{` or `$`; a `#` after a space; a space at either end; a leading quote) through its API, which needs a lowercase letter, an uppercase letter and a digit: any complex password has them. In `inputs.env`, write it as `SWFS_HARBOR_PASS=${SWFS_HARBOR_PASS:-'value'}`. |
| `KEEP_LONGHORN_DATA` | `false` | `uninstall rke2` deletes Longhorn's data on this host. The warning names the folder and its size. `true` keeps it. |
| `AP_ASSUME_YES` | `false` | Set `true` to skip the typed `yes-destroy` confirmation on destructive `uninstall` commands (for automation). |

### Dell Automation Platform

| Variable | Default | Description |
|:---------|:--------|:------------|
| `AP_BUNDLE_URL` | Dell download URL (**v2.1.1.3**) | URL to the AP on-premise bundle `.zip`. Set to a local filename if the bundle was downloaded manually into `ap-install/`. The `dl.dell.com` `FOLDER…` path changes with every release, so replace the whole URL — editing only the version string yields a 404. |
| `DOWNLOAD_AP_BUNDLE` | `false` | When `true`, the bundle is downloaded during `offline-prep` or `install rke2`. |
| `AP_FORCE_ONLINE` | `false` | When `true`, a run goes online even though `ap-install/` holds an extracted offline bundle and `ap-offline.tar.gz` isn't beside `ap-tools`. Without it, such a run stops. |
| `SKIP_IMAGES_LOADER` | `false` | When `true`, skips pushing AP images to the registry during `install-upgrade.sh`. |
| `IMAGE_LOADER_THREAD_COUNT` | `5` | Parallel image-push threads used by `install-upgrade.sh`. Dell's default is 5 and the maximum is 20 (values outside `1-20` are rejected by the installer itself). The image push is typically the longest phase of a DAP install — roughly 35 of 56 minutes in a validated single-node run — so raising this is the most direct way to shorten it. Supported by DAP 2.0.0.0 as well as 2.1.1.0 - `ap-tools` simply did not pass it before. |
| `REGISTRY_PROJECT_NAME` | `dell-automation` | Project/namespace on the registry for AP container images. |
| `ORCHESTRATOR_NAMESPACE` | `dell-orchestrator` | Kubernetes namespace for the Orchestrator. |
| `PORTAL_NAMESPACE` | `dell-portal` | Kubernetes namespace for the Portal. |
| `PORTAL_COOKIE_DOMAIN` | `$BASE_DOMAIN` | Cookie domain for Portal. Use the base domain or an IP for IP-based installs. |
| `ORCHESTRATOR_FQDN` | `orchestrator.$HOST_FQDN` | FQDN (or IP) for the Orchestrator endpoint. |
| `PORTAL_FQDN` | `portal.$HOST_FQDN` | FQDN (or `IP:Port`) for the Portal endpoint. Port must be >30000 for IP-based installs. |
| `PORTAL_INGRESS_CLASS_NAME` | `haproxy` | Ingress class for Portal. Change if using a non-default ingress controller. |
| `ORG_NAME` | `changeme` | Organization name for AP initial setup. |
| `ORG_DESC` | `changeme` | Organization description. |
| `FIRST_NAME` | `changeme` | Admin user first name. |
| `LAST_NAME` | `changeme` | Admin user last name. |
| `USERNAME` | `administrator` | Admin username. |
| `EMAIL` | `changeme@example.com` | Admin user email. |

### Dell Distributed Private Cloud (DDPC) add-on

Used by `install ddpc-bundle`. DDPC's `install-upgrade.sh` accepts exactly these parameters — `DAPO_HOST`,
`NAMESPACE`, `IMAGE_REG_URL`, `IMAGE_REG_USERNAME`, `IMAGE_REG_PASSWORD`, `REGISTRY_CERT_FILE_PATH`,
`SKIP_IMAGES_LOADER`, `IMAGE_LOADER_PARALLEL_JOBS`, `INSTALL_TYPE`, `INSTALL_TIMEOUT` — plus two env-only
knobs (`IMAGE_LOADER_MAX_RETRIES`, `LOG_LEVEL`). Every one of them is exposed here; `DAPO_HOST` and
`NAMESPACE` come from `ORCHESTRATOR_FQDN` / `ORCHESTRATOR_NAMESPACE` above, and the registry from
`-registry` (or the orchestrator's `docker-secret`).

| Variable | Default | Description |
|:---------|:--------|:------------|
| `DDPC_BUNDLE_URL` | Dell download URL (**v4.4.0.0**) | URL to the DDPC add-on bundle `.zip` (~6 GB). Set to a local filename if the bundle was placed manually into `ap-install/`. As with `AP_BUNDLE_URL`, the `dl.dell.com` `FOLDER…` path changes with every release — replace the whole URL. |
| `DOWNLOAD_DDPC_BUNDLE` | `false` | When `true`, the DDPC bundle is included in `offline-prep` (`ap-offline.tar.gz`). |
| `DDPC_REQUIRED_DAP_VERSION` | `2.1.1.3` | DAP orchestrator app version the DDPC bundle must be installed on top of. DDPC 4.4.0.0 ships with DAP 2.1.1.3; the bundle itself names no version. The pre-flight compares it **exactly** against the deployed `native-edge-orchestrator` helm release and aborts on a mismatch. Override for a different pairing, or set `any` to disable the gate. |
| `DDPC_SKIP_IMAGES_LOADER` | `$SKIP_IMAGES_LOADER` | `true` if the 19 DDPC images are already in the registry (skips the push). Defaults to whatever `SKIP_IMAGES_LOADER` is. |
| `DDPC_IMAGE_LOADER_PARALLEL_JOBS` | `5` | Parallel image pushes in the DDPC image loader (`IMAGE_LOADER_PARALLEL_JOBS`). |
| `DDPC_IMAGE_LOADER_MAX_RETRIES` | `3` | Per-image push retries (`IMAGE_LOADER_MAX_RETRIES`, env-only in Dell's script — emitted as an `env` prefix in the generated command). |
| `DDPC_INSTALL_TYPE` | `KUBERNETES` | `KUBERNETES` = DDPC inside the orchestrator's own cluster (this tool's model). `VIRTUAL_MACHINE` is Dell's OVA variant and is not exercised by `ap-tools`. |
| `DDPC_INSTALL_TIMEOUT` | `600` | Helm install/upgrade timeout in seconds (`INSTALL_TIMEOUT`). When it isn't set, `upgrade ddpc` uses `1800`. |
| `DDPC_LOG_LEVEL` | _(empty)_ | Set to `DEBUG` to make Dell's installer echo its helm command (`LOG_LEVEL`, env-only). |
| `DDPC_REQUIRED_CPU_HEADROOM` | `2` | Pre-flight gate: cores of **unrequested** CPU (allocatable minus what running pods already request) the cluster must have free. DDPC's own installer has no resource check, and a node that passed the DAP gate can still be fully committed by DAP. |
| `DDPC_REQUIRED_MEM_HEADROOM_GB` | `4` | Pre-flight gate: GB of unrequested memory the cluster must have free. |
| `DDPC_REQUIRED_DISK_GB` | `30` | Pre-flight gate: free disk under `ap-install/` — 6 GB zip + 6 GB extraction + ~9 GB transient docker load + ~9 GB of DDPC images pulled into containerd (a validated install grew the node by 23 GB). |

### Upgrading DAP and DDPC

Used by `upgrade dap` and `upgrade ddpc`, together with `AP_BUNDLE_URL` and `DDPC_BUNDLE_URL` above.

| Variable | Default | Description |
|:---------|:--------|:------------|
| `DAP_CLIENT_ID` | _(empty)_ | ID of the API client `upgrade dap` uses. Create it in the DAP **portal**, with an **orchestrator** role: `Orchestrator Administrator` or `Orchestrator Operational Manager`. A portal role alone isn't enough. |
| `DAP_CLIENT_SECRET` | _(empty)_ | That client's secret. It's written to `dap-upgrade-cmd.txt`, which only root can read. |
| `UPGRADE_BACKUP_CONFIRMED` | `false` | `true` when you have a backup other than a recent Velero one, such as a snapshot of every node. |
| `UPGRADE_BACKUP_MAX_AGE_HOURS` | `24` | How old a Velero backup of both DAP namespaces may be. |
| `UPGRADE_UNTESTED_PATH` | `false` | `true` allows an upgrade between versions this ap-tools wasn't tested with. An older bundle is always refused. |
| `UPGRADE_VERIFY_TIMEOUT` | `1800` | Seconds `verify` waits for DAP to settle. |
| `DAP_UPGRADE_REQUIRED_DISK_GB` | `50` | Free disk needed under `ap-install/` to stage the DAP bundle. |

### RKE2 Kubernetes

| Variable | Default | Description |
|:---------|:--------|:------------|
| `RKE2_VERSION` | `v1.36.6+rke2r1` | RKE2 release to install. When it isn't set, a re-run of `install rke2` keeps the version already running, and `join` takes the cluster's version (or the air-gap bundle's). v1.3.0 and earlier defaulted to `v1.34.5+rke2r1`. |
| `CLUSTER_TYPE` | `single-node` | Set to `multi-node` when planning to join additional nodes (adjusts Longhorn replica count). |
| `MAX_PODS` | `250` | Maximum pods per node. |
| `CNI_TYPE` | `calico` | CNI plugin (`calico` or `canal`). |
| `CLUSTER_CIDR` | `10.42.0.0/16` | Pod CIDR range. |
| `SERVICE_CIDR` | `10.43.0.0/16` | Service CIDR range. |
| `INSTALL_DNS_UTILITY` | `true` | Deploy the `dnsutils` pod in the default namespace for DNS troubleshooting. |
| `INSTALL_LOCAL_PATH_PROVISIONER` | `false` | When `true`, uses Local Path Provisioner instead of Longhorn. Single node only: see [Local-path storage](#local-path-storage-single-node-only). |
| `LOCAL_PATH_PROVISIONER_VERSION` | `v0.0.35` | Local Path Provisioner version (only relevant when enabled). |
| `LONGHORN_VERSION` | `1.11.1` | Longhorn Helm chart version. |
| `LONGHORN_UI_PORT` | `31000` | NodePort for the Longhorn UI. |
| `METALLB_VERSION` | `0.15.3` | MetalLB Helm chart version. |
| `INSTALL_METALLB` | `true` | Install MetalLB load balancer. |
| `KUBERNETES_INGRESS_VERSION` | `1.49.0` | HAProxy kubernetes-ingress Helm chart version. |
| `HAPROXY_APP_VERSION` | `3.2.6` | HAProxy application/image version. |
| `INSTALL_HAPROXY` | `true` | Install HAProxy ingress controller. Must be `false` for IP-based installs. |
| `HELM_VERSION` | `4.0.1` | Helm CLI version to download (overridable; same default as rke2-installer). |
| `RKE2_RECONFIGURE` | `false` | Forwarded to `rke2_installer.sh`: set `true` to let `install rke2`/`join` apply a **changed** config to an already-running node (service restart). With unchanged config, re-runs reconcile as a no-op. |
| `RKE2_DATA` | `default` | Custom path for etcd, containerd, and RKE2 data. Set to a valid local path or leave as `default`. |
| `KUBELET_DATA` | `default` | Custom path for kubelet data. |
| `PVC_DATA` | `default` | Custom path for PVC storage (Longhorn's data path, or local-path's folder; `default` is `/opt/local-path-provisioner` for local-path). |

**The HAProxy ingress passes TLS through.** ap-tools sets `ssl-passthrough: "true"` for every Ingress on it, which Dell
Automation Platform needs: its Ingresses carry no annotation of their own, and their nginx gateways end TLS themselves.
Don't change it. An app of your own that serves **plain HTTP** behind this HAProxy gets no reply unless its Ingress opts
out, which leaves DAP and every other Ingress as they are:

```yaml
metadata:
  annotations:
    haproxy.org/ssl-passthrough: "false"
```

### Harbor Registry

| Variable | Default | Description |
|:---------|:--------|:------------|
| `HARBOR_VERSION` | `2.15.0` | Harbor release version. |
| `HARBOR_PORT` | `8443` | HTTPS port for Harbor. |
| `ROTATE_CA`, `HARBOR_ALLOW_DOWNGRADE`, `HARBOR_DB_PASSWORD`, `HARBOR_FORCE_ONLINE`, `HARBOR_FORCE_REDEPLOY` | _(unset)_ | Passed to `install_harbor.sh` when you set them, on the command line or in `inputs.env`. Harbor's own messages say when you need one. Take `ROTATE_CA` out of `inputs.env` again afterwards: each `install harbor` makes a new CA with it. |
| `COUNTRY` | `US` | Certificate subject: country code. |
| `STATE` | `MA` | Certificate subject: state. |
| `LOCATION` | `EDGE` | Certificate subject: locality. |
| `ORGANIZATION` | `LAB` | Certificate subject: organization. |
| `HARBOR_COMMON_NAME` | `registry.$HOST_FQDN` | Certificate CN / Harbor FQDN. On a host already named `registry.` the default is `HOST_FQDN` itself (see [Naming Conventions](#naming-conventions)). |
| `DURATION_DAYS` | `730` | Harbor server certificate validity (days). Harbor lowers a larger value to 730, because Apple devices reject a server certificate valid for more than 825 days; its CA keeps 10 years. An existing certificate is kept until it is renewed. |
| `METALLB_APPLY_TRIES` | `12` | `install rke2`: how many times to apply MetalLB's config while its webhook comes up. |
| `METALLB_APPLY_WAIT` | `10` | Seconds between those tries. |
| `PROJECTS` | *(see script)* | Space-separated list of Harbor projects created at install time. |

### SeaweedFS

| Variable | Default | Description |
|:---------|:--------|:------------|
| `SWFS_IMAGE` | *(empty)* | SeaweedFS container image. Empty uses the seaweedfs-installer's pinned version, the same one `offline-prep` bundles; set it (e.g. `chrislusf/seaweedfs:4.48`) to override, and set it identically for `offline-prep` and the air-gapped install. |
| `CADDY_IMAGE` | *(empty)* | Caddy reverse-proxy container image. Empty uses the seaweedfs-installer's pinned version; same override rule as `SWFS_IMAGE`. |
| `SWFS_ADMIN_FQDN` | `admin.$HOST_FQDN` | FQDN for the SeaweedFS Admin UI / Caddy landing page. |
| `SWFS_MASTER_FQDN` | `master.$HOST_FQDN` | FQDN for the SeaweedFS Master API. |
| `SWFS_FILER_FQDN` | `filer.$HOST_FQDN` | FQDN for the SeaweedFS Filer API. |
| `SWFS_S3_FQDN` | `s3.$HOST_FQDN` | FQDN for the SeaweedFS S3 API. For all four SeaweedFS names: on a host already named after the service (e.g. `s3.`) the default is `HOST_FQDN` itself. |
| `ENABLE_SMB` | `true` | Enable an SMB share with basic auth. |
| `ENABLE_NFS` | `true` | Enable an NFS export (NFSv3, no auth). |
| `SWFS_ADMIN_PORT` | `9443` | Caddy / Admin UI HTTPS port. |
| `SWFS_MASTER_PORT` | `9333` | SeaweedFS Master port. |
| `SWFS_FILER_PORT` | `8888` | SeaweedFS Filer port. |
| `SWFS_S3_PORT` | `8333` | SeaweedFS S3 port. |
| `S3_BUCKET` | `velero` | Default S3 bucket created at startup. |
| `EXTRA_BUCKETS` | `""` | Space-separated list of additional S3 buckets to pre-create on the SeaweedFS host (forwarded to `install-seaweedfs`). Useful for per-cluster Velero buckets. |
| `DEFAULT_FILER_DIR_NAME` | `artifacts` | Default Filer directory name. |
| `ARTIFACTS_TO_DOWNLOAD` | `""` | Space-separated URLs of files to put in the Filer directory, on `install swfs` and in the `offline-prep` bundle. A download that fails stops the run. |
| `ENABLE_MONITORING` | `true` | Expose Prometheus metrics from the SeaweedFS instance. |
| `MON_CLUSTER_NAME` | `edge-lab` | Cluster label applied to SeaweedFS metrics. |

### DNS Server (Technitium)

`install dns-server` delegates to [`technitium_dns_installer.sh`](https://github.com/Chubtoad5/technitium-dns-installer)
(bare-metal, no containers). Where the installer's own variable name is generic (`ENABLE_HTTPS`,
`ENABLE_DNSSEC`, `ENABLE_DHCP`, `DISABLE_SYSTEMD_RESOLVED`, `REMOVE_DOTNET`) ap-tools exposes it with a `DNS_`
prefix; everything else passes through under its own name.

| Variable | Default | Description |
|:---------|:--------|:------------|
| `DNS_ADMIN_PASSWORD` | `$SWFS_HARBOR_PASS` | Password set on Technitium's built-in `admin` console account. Never printed or logged. |
| `DNS_ADMIN_CURRENT_PASSWORD` | _(empty)_ | Rotation: when re-running with a **new** `DNS_ADMIN_PASSWORD`, the previous one so the installer can authenticate. |
| `DNS_WEB_PORT` | `5380` | Web console HTTP port. |
| `DNS_ENABLE_HTTPS` / `DNS_HTTPS_PORT` | `false` / `53443` | Serve the console over self-signed HTTPS. |
| `DNS_FORWARDERS` / `DNS_FORWARDER_PROTOCOL` | _(empty)_ / `Udp` | Comma list of upstream resolvers (e.g. `1.1.1.1, 8.8.8.8`) and the protocol (`Udp` / `Tcp` / `Tls` / `Https`). Empty = root-hint recursion (an air-gapped site normally sets its own resolver here, or leaves it empty). |
| `DNS_ENABLE_DNSSEC` / `DNSSEC_ALGORITHM` / `DNSSEC_CURVE` | `false` / `ECDSA` / `P256` | Sign the zones created from the template. |
| `DNS_RECORD_TTL` | `3600` | TTL of the A records created from the template. |
| `DNS_DISABLE_SYSTEMD_RESOLVED` | `true` | Stop `systemd-resolved` and point this host's own resolver at `127.0.0.1` (upstream behaviour). |
| `DNS_ALLOW_COLOCATION` | `false` | Allow `install dns-server` on a host where `rke2-server`/`rke2-agent` is active. **Not recommended** — see [Co-location Constraints](#co-location-constraints). |
| `DNS_ZONES_TEMPLATE` | _(empty)_ | Path to your **own** Technitium zone/record template (format in the installer's `zones.template.txt`). When set it replaces the generated template and the seeding inputs below are ignored. |
| `DNS_ENABLE_DHCP` + `DHCP_*` | `false` | Create and enable a DHCP scope (`DHCP_SCOPE_NAME`, `DHCP_START_ADDRESS`, `DHCP_END_ADDRESS`, `DHCP_SUBNET_MASK`, `DHCP_ROUTER`, `DHCP_DNS_SERVERS`, `DHCP_DOMAIN`, `DHCP_DNS_SEARCH`, `DHCP_NTP_SERVERS`, `DHCP_DNS_UPDATES`, `DHCP_LEASE_DAYS`, `DHCP_SCOPE_ENABLED`). Passed through unchanged. |
| `DNS_REMOVE_DOTNET` | `false` | `uninstall dns-server` also deletes `/opt/dotnet`. `PURGE_DATA=true` (shared with Harbor) also deletes `/etc/dns`. |
| `dns_feature_branch` | *(none)* | Branch of `technitium-dns-installer` to fetch, for testing pre-merge changes. Wins over the pinned release; see [Sub-tool releases](#sub-tool-releases). |

Other installer knobs (`DNS_ADMIN_USER`, `FORCE_ONLINE`, `DOTNET_VERSION`, `DOTNET_INSTALL_URL`, `TECHNITIUM_*_URL`, `INSTALL_PACKAGES_URL`) are not defined by ap-tools; they reach `technitium_dns_installer.sh` only when exported in the environment.

**Record seeding.** ap-tools writes the installer's zone template itself from the inputs below, so the DAP
pre-flights pass without hand-made records. Every seeded name must sit under `DNS_ZONE`; the template is
regenerated on every run and the installer converges each name's A-record set to it, so a changed IP replaces
the stale record.

| Variable | Default | Description |
|:---------|:--------|:------------|
| `DNS_ZONE` | `$BASE_DOMAIN` | Primary zone to create. |
| `DNS_DAP_FQDN` | `$HOST_FQDN` | The DAP host (single-node) or cluster (multi-node) FQDN the `portal.` / `orchestrator.` / `mtls-orchestrator.` / `mtls-recovery-orchestrator.` names hang off. On a dedicated DNS host set this (or `HOST_FQDN`) explicitly — the default is the DNS host's own name. |
| `DNS_DAP_IP` | _(empty)_ | The DAP **ingress** IP those four names point at: the DAP host IP (single-node) or `LB_IP` (multi-node). Empty = the DAP records are not seeded. |
| `DNS_DAP_NODE_IPS` | `$DNS_DAP_IP` | Space/comma list of node IPs for the **bare** `DNS_DAP_FQDN` record — the multi-node `-tls-san` / API name, one A record per IP (round-robin). |
| `DNS_REGISTRY_IP` | _(empty)_ | IP for `HARBOR_COMMON_NAME` (default `registry.$HOST_FQDN`). |
| `DNS_SWFS_IP` | _(empty)_ | IP for the four `SWFS_*_FQDN` names (default `admin.`/`master.`/`filer.`/`s3.$HOST_FQDN`). |
| `DNS_FDO_RV_IP` | _(empty)_ | IP for `rv.dell.fdo` (zone `dell.fdo`) — the local FDO rendezvous for air-gapped device onboarding. |
| `DNS_EXTRA_RECORDS` | _(empty)_ | Any other A records as `name=ip,name=ip` — a FQDN under `DNS_ZONE`, a bare zone-relative label, or a single-level `*.label` wildcard (deeper relative names such as `portal.aio` must be written as FQDNs); repeat a name for round-robin. |

### Velero Backup

| Variable | Default | Description |
|:---------|:--------|:------------|
| `VELERO_VERSION` | `v1.18.4` | Velero release version. |
| `VELERO_AWS_PLUGIN_VERSION` | `v1.14.4` | Velero AWS S3 plugin version. |
| `VELERO_BUCKET` | `velero` | S3 bucket for backup storage. In a multi-cluster environment set this per cluster (e.g. to match `CLUSTER_NAME`) to avoid backup collision. `install velero` warns if left at the default `velero` while `CLUSTER_NAME` is customised. |
| `VELERO_S3_URL` | *(empty)* | **Required.** SeaweedFS S3 endpoint (e.g., `https://s3.example.com:8333`). |
| `VELERO_S3_ACCESS_KEY` | *(empty)* | **Required.** S3 access key for the Velero bucket. |
| `VELERO_S3_SECRET_KEY` | *(empty)* | **Required.** S3 secret key for the Velero bucket. |
| `VELERO_BACKUP_TTL` | `720h` | Backup retention period (30 days). |
| `VELERO_BACKUP_SCHEDULE` | `0 2 * * *` | Cron schedule for automated backups (daily at 02:00). |
| `VSC_NAME` | `longhorn-snapshot-vsc` | VolumeSnapshotClass name for Longhorn CSI snapshots. |
| `VSC_DRIVER` | `driver.longhorn.io` | CSI driver for the VolumeSnapshotClass. |
| `VELERO_BACKUP_NAMESPACES` | `dell-portal,dell-orchestrator,haproxy-controller,metallb-system` | Comma-separated namespaces included in scheduled backups. |

### Monitoring

| Variable | Default | Description |
|:---------|:--------|:------------|
| `MONITORING_HOST` | *(empty)* | **Required for `install monitoring`.** FQDN or IP of the external monitoring host running Prometheus and Loki. |
| `CLUSTER_NAME` | `edge-lab` | Label attached to all metrics and logs for multi-cluster identification. |
| `KUBE_PROMETHEUS_STACK_VERSION` | `92.22.0` | kube-prometheus-stack Helm chart version. |
| `FLUENT_BIT_CHART_VERSION` | `0.58.3` | Fluent Bit Helm chart version (fluent/fluent-bit, `0.x.x` scheme). |
| `FLUENT_BIT_VERSION` | `5.1.5` | Fluent Bit application/image version. |
| `PROMETHEUS_RETENTION` | `48h` | In-cluster Prometheus data retention (short; long-term storage is on the external host). |
| `PROMETHEUS_STORAGE_SIZE` | `50Gi` | PVC size for in-cluster Prometheus. |
| `PROMETHEUS_STORAGE_CLASS` | `longhorn` | StorageClass for Prometheus PVCs. Left unset on a cluster with no `longhorn` class, Prometheus uses the cluster's default class. |
| `MONITOR_CONFIGS_DIR` | *(empty)* | Optional path to a directory of custom ServiceMonitor YAML files. |
| `MONITORING_LOKI_PORT` | `3100` | Loki HTTP port on the monitoring host. |
| `MONITORING_PROMETHEUS_PORT` | `9090` | Prometheus remote-write receiver port on the monitoring host. |
| `MONITOR_EXCLUDE_NS` | `kube-system kube-public kube-node-lease default monitoring` | Space-separated namespaces excluded from ServiceMonitor auto-discovery. |
| `MONITOR_PORT_NAMES` | `manager metrics http-metrics prometheus prom stat metrics-port` | Port names matched during ServiceMonitor auto-discovery. |

### Sub-tool releases

Each `ap-tools` release downloads the sub-tool releases it was tested with, never `main`, so a change in a sub-tool
reaches `ap-tools` users only with a new `ap-tools` release. `./ap-tools version` prints them.

| Variable | Default | Sub-tool |
|:---------|:--------|:---------|
| `RKE2_INSTALLER_REF` | `v2.1.0` | `rke2_installer.sh` |
| `HARBOR_INSTALLER_REF` | `v1.5.0` | `install_harbor.sh` |
| `SWFS_INSTALLER_REF` | `v1.5.0` | `install-seaweedfs` |
| `DNS_INSTALLER_REF` | `v1.3.0` | `technitium_dns_installer.sh` |
| `IMAGE_PULL_PUSH_REF` | `v1.2.2` | `image_pull_push.sh` |
| `INSTALL_PACKAGES_REF` | `v1.1.3` | `install_packages.sh` |

- **Each takes a tag, a branch or a commit.** `rke2_feature_branch`, `harbor_feature_branch`, `swfs_feature_branch`
  and `dns_feature_branch` still work, for testing pre-merge changes, and win over the pin. A `*_REF` wins over both.
  An `inputs.env` from before 1.1.0 that sets a `*_feature_branch` to `main` keeps that sub-tool on `main`: remove the
  line.
- **The cache:** a copy from the same tag or commit is reused. A branch can move, so it's downloaded again on every
  online run. A copy from another ref is replaced.
- **One set of pins covers the chain.** `ap-tools` passes `IMAGE_PULL_PUSH_REF` and `INSTALL_PACKAGES_REF` to every
  installer it runs, which fetch their own helpers by them.
- **Air-gapped:** `offline-prep` records the releases in `ap-install/subtool-pins.txt`. An air-gapped run uses the
  copies in the bundle, prints the recorded releases, and downloads nothing.

---

## Usage Examples

### RKE2 Kubernetes

```bash
# Default single-node install
sudo ./ap-tools install rke2

# With TLS-SAN for multi-node cluster
sudo ./ap-tools install rke2 -tls-san rke2-cluster.mydomain.lab

# With a private registry
sudo ./ap-tools install rke2 -registry myregistry.lab:443 admin 'password'

# Push images to registry, install RKE2, and add TLS-SAN
sudo ./ap-tools install rke2 push -registry myregistry.lab:443 admin 'password' -tls-san rke2-cluster.mydomain.lab
```

### RKE2 Upgrade

```bash
# One minor version at a time: a cluster on v1.34.5 goes to v1.35.10 first, then v1.36.6
sudo ./ap-tools upgrade rke2 both v1.35.10+rke2r1
sudo ./ap-tools upgrade rke2 both v1.36.6+rke2r1

# Upgrade only server (control-plane) nodes to a specific version
sudo ./ap-tools upgrade rke2 server v1.35.10+rke2r1

# Upgrade agent (worker) nodes using a private registry
sudo ./ap-tools upgrade rke2 agent v1.35.10+rke2r1 -registry myregistry.lab:443 admin 'password'

# 'stable' works when the cluster is one minor version behind it (multi-server 1.36 moves: see 'upgrade' above)
sudo ./ap-tools upgrade rke2 both stable
```

### Cluster Join

```bash
# Join as a server node
sudo ./ap-tools join server myk8snode.mydomain.lab <token_string>

# Join as a server with registry and TLS-SAN
sudo ./ap-tools join server rke2-cluster.mydomain.lab <token_string> \
  -registry registry.mydomain.lab:443 admin 'password' \
  -tls-san rke2-cluster.mydomain.lab

# Join as an agent node
sudo ./ap-tools join agent myk8snode.mydomain.lab <token_string>
```

### Push Images

```bash
# Push RKE2 and service images to a registry (no install)
sudo ./ap-tools push -registry myregistry.lab:8443 admin 'password'
```

### Harbor Registry

```bash
sudo ./ap-tools install harbor
```

### SeaweedFS

```bash
sudo ./ap-tools install swfs
```

### DNS Server (Technitium)

Run this on a **dedicated** small host (not on an RKE2 node), before `install rke2` on the DAP host(s).

```bash
# Single-node DAP host myhost.mydomain.lab at 10.0.0.50, Harbor on the same host, upstream resolvers 1.1.1.1/8.8.8.8:
sudo BASE_DOMAIN=mydomain.lab HOST_FQDN=myhost.mydomain.lab DNS_DAP_IP=10.0.0.50 DNS_REGISTRY_IP=10.0.0.50 \
     DNS_FORWARDERS="1.1.1.1, 8.8.8.8" DNS_ADMIN_PASSWORD='S3cret!' ./ap-tools install dns-server
# -> zone mydomain.lab with portal/orchestrator/mtls-orchestrator/mtls-recovery-orchestrator.myhost -> 10.0.0.50,
#    myhost -> 10.0.0.50, registry.myhost -> 10.0.0.50

# Multi-node: cluster name cl.mydomain.lab, nodes .11/.12/.13, ingress VIP .20 (LB_IP):
sudo BASE_DOMAIN=mydomain.lab DNS_DAP_FQDN=cl.mydomain.lab DNS_DAP_IP=10.0.0.20 \
     DNS_DAP_NODE_IPS="10.0.0.11 10.0.0.12 10.0.0.13" ./ap-tools install dns-server
# -> portal/orchestrator/mtls-* .cl -> .20 (the VIP); bare cl -> .11 .12 .13 (round-robin, the -tls-san/API name)

# Point the DAP host(s) at it, then verify before 'install ap-bundle':
sudo ./ap-tools config static-ip -ip 10.0.0.50/24 -gw 10.0.0.1 -dns <dns-host-ip> -domain mydomain.lab --apply
getent hosts portal.myhost.mydomain.lab

# Changed an IP? Re-run with the new value - the records converge to the regenerated template:
sudo BASE_DOMAIN=mydomain.lab HOST_FQDN=myhost.mydomain.lab DNS_DAP_IP=10.0.0.51 ./ap-tools install dns-server

# Remove it (keeps /etc/dns unless PURGE_DATA=true):
sudo ./ap-tools uninstall dns-server
```

The console is at `http://<dns-host>:5380/` (user `admin`). Bring your own zone file instead with
`DNS_ZONES_TEMPLATE=<path>`; forward other zones with `DNS_FORWARDERS`. Air-gapped hosts install from the
same `ap-offline.tar.gz` (the Technitium bundle is always included by `offline-prep`).

### Velero Backup

Before running, set `VELERO_S3_URL`, `VELERO_S3_ACCESS_KEY`, and `VELERO_S3_SECRET_KEY` in the script.

```bash
sudo ./ap-tools install velero
```

#### Restoring a DAP namespace

A plain `velero restore create --from-backup <backup> --include-namespaces dell-portal` after the namespace is gone
brings DAP back **without its data**. DAP installs a cluster-wide mutating webhook (`dell-portal-hzp-iam-sidecar-injector`,
`failurePolicy: Fail`) whose server runs inside `dell-portal`. It outlives the namespace, so it rejects every pod Velero
creates (`failed calling webhook "hzp-iam-webhook.injector.dell-portal"`). The Deployments and StatefulSets then make
their pods themselves, on new empty volumes, and PostgreSQL starts an empty database. `dell-orchestrator` has the same
webhook. Restore in three steps instead, webhook first:

```bash
V="velero --kubeconfig /etc/rancher/rke2/rke2.yaml"; B=<backup>; NS=dell-portal
$V restore create r1-$B --from-backup $B --include-namespaces $NS \
   --include-resources secrets,configmaps,serviceaccounts,roles.rbac.authorization.k8s.io,rolebindings.rbac.authorization.k8s.io --wait
$V restore create r2-$B --from-backup $B --include-namespaces $NS --selector hzp-app=hzp-iam-webhook --wait
kubectl -n $NS rollout status deploy/hzp-iam-webhook
$V restore create r3-$B --from-backup $B --include-namespaces $NS
```

Deleting `dell-portal` takes about 5 minutes: `dsp-secrets-service` has a 300-second grace period.

**On local-path (file-system backups)**, two `dsp-secrets-service` pods can stop in `Init:CreateContainerConfigError`:
Velero's `restore-wait` helper runs as a non-numeric user, and the pod requires `runAsNonRoot`. The volumes they wait
for are only their `logging` `emptyDir`, so delete those two pods and their ReplicaSet starts them normally. The
restore itself then stays `InProgress` until Velero's timeout. Spec 30's T1 restored `dell-portal` this way, with its
PostgreSQL, vault and OpenSearch data, and the administrator's post-install password still working.

### Monitoring Stack

Before running, set `MONITORING_HOST` in the script to the FQDN or IP of the external Prometheus/Loki host.

```bash
sudo ./ap-tools install monitoring
```

**Air-gapped, on a cluster built by an older ap-tools:** the monitoring chart's webhook image comes from `ghcr.io`, and
only a new node's `/etc/rancher/rke2/registries.yaml` mirrors `ghcr.io` to your registry. Before the first
`install monitoring`, re-run `install rke2` (or `join`) once on each node with the same registry and
`RKE2_RECONFIGURE=true`, which rewrites the file and restarts RKE2 on that node:

```bash
sudo RKE2_RECONFIGURE=true ./ap-tools install rke2 -registry <host:port> <username> <password>
```

Without it, kube-prometheus-stack's admission-webhook job stays in `ImagePullBackOff` and the install fails. The
registry needs the `jkroepke` project, which `install harbor` creates.

### Dell Automation Platform Bundle

```bash
sudo ./ap-tools install ap-bundle -registry myregistry.lab:443 admin 'password'
```

### Dell Distributed Private Cloud Add-on

DDPC is installed **into the running DAP orchestrator** — same cluster, same `ORCHESTRATOR_NAMESPACE` —
so it comes after a successful DAP install. `install ddpc-bundle` mirrors `install ap-bundle`: it stages
and pre-checks, then hands you the command; it does **not** run Dell's installer itself.

```bash
# Explicit registry (DDPC images are pushed there and pulled via DDPC's own pull secret):
sudo ./ap-tools install ddpc-bundle -registry myregistry.lab:443 admin 'password'

# No -registry: the registry and credentials recorded in the orchestrator's docker-secret are reused
# (Dell's installer reads them from the secret; nothing is passed on the command line):
sudo ./ap-tools install ddpc-bundle

# Then run the command block from ddpc-install-upgrade-cmd.txt (mode 0600).
```

Pre-flight checks (all before the ~6 GB download): the Kubernetes API answers and every node is `Ready`;
the `native-edge-orchestrator` and `dap-portal` helm releases are `deployed` and the orchestrator's app
version equals `DDPC_REQUIRED_DAP_VERSION`; no pod in `kube-system` / `dell-portal` / `dell-orchestrator`
is outside `Running`/`Completed` (a failed attempt of a Job that has since completed doesn't count); `ORCHESTRATOR_FQDN` is a host actually served by the orchestrator
ingress (this becomes DDPC's `DAPO_HOST`); the registry answers on `/v2/` (credentials verified when
`-registry` is given, CA trust verified when it is not); the cluster has `DDPC_REQUIRED_CPU_HEADROOM` /
`DDPC_REQUIRED_MEM_HEADROOM_GB` **unrequested** capacity and `DDPC_REQUIRED_DISK_GB` free under
`ap-install/`; NTP is synchronised. An already-deployed DDPC release is reported, not refused — the
generated command is a safe re-run (Dell's installer skips a same-version install and retries a failed one).
For a newer bundle, use [`upgrade ddpc`](#upgrading-dap-and-ddpc) instead. `install ddpc-bundle` itself re-runs without re-downloading,
re-extracting or restarting docker.

Everything DDPC deploys lands in the orchestrator namespace (10 single-replica services, no PVCs) and its
UI/API routes are added to DAP's existing gateway — no new DNS records or ingress are needed.

### Upgrading DAP and DDPC

Tested: **DAP 2.1.1.0 → 2.1.1.3**, then **DDPC 4.3.0.0 → 4.4.0.0**. Upgrade DAP first. Other versions need
`UPGRADE_UNTESTED_PATH=true`; check with Dell that the upgrade is supported. Run this on a server node of the cluster.
These commands were tested on a single online node. Multi-node, air-gapped and IP-address setups haven't been tested with them.

**1. Make an API client** for `upgrade dap`, in the DAP **portal**. Its role must be an **orchestrator** one:

| Role of the API client | Works for `upgrade dap` |
|:-----------------------|:------------------------|
| `Orchestrator Administrator`, `Orchestrator Operational Manager` | Yes |
| `Portal Administrator`, `Portal Operational Manager`, `Portal Viewer` on their own | No. The client can log in, but the orchestrator refuses it |
| `Orchestrator Application Admin`, `Orchestrator Viewer` on their own | No. The client can log in, but the orchestrator's upgrade API refuses it |

Dell's installer uploads the bundle to the orchestrator and starts the upgrade there, so the orchestrator decides.
ap-tools reads the role before anything is changed, and says which one is needed when it's wrong. `upgrade ddpc` needs no client.

**2. Make a backup.** See [Backups before an upgrade](#backups-before-an-upgrade).

**3. Upgrade DAP.**

```bash
# Checks the platform, then downloads and unpacks the bundle, and writes dap-upgrade-cmd.txt
sudo DAP_CLIENT_ID='<id>' DAP_CLIENT_SECRET='<secret>' ./ap-tools upgrade dap

# Run the command in dap-upgrade-cmd.txt, inside tmux or screen. Then:
sudo DAP_CLIENT_ID='<id>' DAP_CLIENT_SECRET='<secret>' ./ap-tools upgrade dap verify
```

**4. Upgrade DDPC,** if it's installed.

```bash
sudo ./ap-tools upgrade ddpc
# Run the command in ddpc-upgrade-cmd.txt. Then:
sudo ./ap-tools upgrade ddpc verify
```

With the API client set, `verify` also waits until the orchestrator offers the new endpoint OS, and lists endpoints still
on the old one. Upgrade those from the orchestrator's UI; ap-tools doesn't.

**What to know:**
- **The checks change nothing, and list every problem at once.** Nodes, pods, Helm releases, storage, the portal's
  database, the API client, the registry login, disk and the backup must all be right before a command is written. Only
  Dell's list of Kubernetes and Helm versions is checked after the download, because it's inside the bundle.
- **Host names, cookie domain and registry come from the running cluster,** not from your settings. When you set one that
  differs, the command stops and shows both.
- **Users can't use DAP for part of the upgrade.** VMs on DDPC endpoints keep running. On one cluster of three 24 GB
  nodes, DAP took 85 minutes: 57 for the upload and the images, then 27 with the portal, the orchestrator and the API
  down. On a single VM it took over two hours, because the images took longer, with about the same time down. DDPC took
  9 minutes, with DAP up.
- **If Dell's installer stops partway,** fix the cause and run the same command again. It continues after its last finished
  step. It can't undo one.
- **Pods are ready before DAP is.** After a restart it took 18 to 23 minutes until everyone could sign in. `verify` waits.
  After a reboot, give it 5 minutes first: until then, Kubernetes can still list pods as healthy from before the reboot.
- **The client's secret shows in the process list** while Dell's DAP installer runs. Use a host where nobody else logs in,
  or a client you delete afterwards.
- **Leave out `-registry` for `upgrade ddpc`.** The new pods then use the login DAP already has. With `-registry` they
  need the secret `distpvtcloud-docker-secret`, which Dell's upgrade doesn't create.

#### Backups before an upgrade

Dell's installer can't undo an upgrade, and a Helm rollback doesn't undo its database changes. `upgrade` looks for a
complete Velero backup of both DAP namespaces from the last 24 hours. Otherwise it asks whether you have another one.

- **Snapshots of the nodes** are the simplest way back. Shut all nodes down, snapshot them together, then start them.
  Snapshots of running nodes have broken etcd and Longhorn.
- **Wait until DAP works again** before you upgrade: `upgrade dap verify` tells you. It can take 20 to 30 minutes.
- **A plain Velero restore brings DAP back empty.** Follow [Restoring a DAP namespace](#restoring-a-dap-namespace). Only
  `dell-portal` has been restored in a test, not both namespaces together.

### Air-Gapped Workflow

```bash
# On a connected host: create the offline archive
sudo ./ap-tools offline-prep

# Copy ap-offline.tar.gz and ap-tools to the air-gapped host, then:
tar xzf ap-offline.tar.gz
sudo ./ap-tools install rke2
# The same archive serves every component on the air-gapped side, e.g. on the DNS host:
sudo DNS_DAP_IP=<dap-ip> ./ap-tools install dns-server
```

Keep `ap-offline.tar.gz` beside `ap-tools` after extracting it: the archive is what makes a run air-gapped. If
`ap-install/` holds an extracted bundle and the archive isn't there, `install`, `join`, `push` and `upgrade` stop and say
so. On an online host where `ap-install/` is left over from an `offline-prep` there, set `AP_FORCE_ONLINE=true`.

On SLES or openSUSE with SELinux enforcing (Leap 16's default), there's no `rke2-selinux` policy for SUSE, so RKE2 refuses
to start unless told to fall back. Set `RKE2_SELINUX_FALLBACK=permissive` in the environment, for example
`sudo RKE2_SELINUX_FALLBACK=permissive ./ap-tools install rke2` (in `inputs.env` it doesn't reach `rke2_installer.sh`).
`rke2_installer.sh` records it and reverts it on uninstall. This applies online and air-gapped.

### Multi-Homed Hosts

Override the default management IP via environment variable:

```bash
sudo MGMT_IP=192.168.1.100 ./ap-tools install rke2
```

---

## Host Prerequisites

### Supported Operating Systems

x86_64 Linux only. The script validates `/etc/os-release` against: `ubuntu`, `debian`, `rhel`, `centos`, `rocky`, `almalinux`, `fedora`, `sles`, `opensuse-leap`.

Primary test matrix:

- Ubuntu Server 22.04 LTS or later
- Red Hat Enterprise Linux (RHEL) 9.2 or later
- SUSE Linux Enterprise Server (SLES) 15 SP7

### Minimum Resources

#### Automation Platform (RKE2 host)

Sizing depends on the deployment model — per host (validated guidance):

| Deployment model | Per host | Notes |
|:-----------------|:---------|:------|
| **Single-node** | **18 vCPU / 36 GB / 1 TB SSD** | All platform services on one node. Pre-flight enforces 18 CPU / 34 GB / 850 GB *allocatable* — provision 36 GB so 34 GB remain allocatable, and 1 TB so 850 GB of ephemeral-storage remains allocatable. |
| **Multi-node (3-node)** | 16 vCPU / **20 GB** / **850 GB+** SSD per node | Each node holds a replica of the HA services, so per-node RAM stays high even though the load is spread. Below ~20 GB/node the Orchestrator install wedges. |
| **All-in-one single-node** (local Harbor + SeaweedFS + RKE2/DAP co-located) | 20 vCPU / **40 GB** / 1 TB SSD | The extra CPU/RAM covers Harbor + SeaweedFS alongside DAP; the larger disk holds the locally-pushed image set when installing with `SKIP_IMAGES_LOADER=false`. |

Resource checks are performed against Kubernetes allocatable capacity (`kubectl get nodes`) during `install ap-bundle`.

> **Storage caution for multi-node.** `ap-tools` sums allocatable capacity across the cluster, but DAP's own
> `pre_install_check` applies its **850 GB ephemeral-storage requirement to every node individually**. A 3-node
> cluster of 500 GB nodes therefore passes the `ap-tools` gate and still fails Dell's. The per-node figures above
> predate DAP 2.1.1.x and have not been re-validated against it — size multi-node nodes for 850 GB allocatable
> ephemeral-storage each until they are.

> **DAP version note.** These figures target **DAP 2.1.1.3**, the version pinned in `AP_BUNDLE_URL`. Requirements
> move between releases — 2.1.1.3's own floor (unchanged from 2.1.1.0) is `12000m` CPU / `24Gi` memory / `850Gi` ephemeral-storage, i.e.
> *less* RAM but far more storage than 2.0.0.0. The values above stay above Dell's floor as the supported spec.

#### SeaweedFS host

| Resource | Recommendation |
|:---------|:---------------|
| CPU | 2-4 vCPU |
| Memory | 4-8 GB |
| Storage | Sized to artifact requirements (blueprints, VM images, etc.) |

#### Harbor host

| Resource | Recommendation |
|:---------|:---------------|
| CPU | 4 vCPU |
| Memory | 8 GB |
| Storage | 500 GB SSD or larger |

#### DNS server host (`install dns-server`)

| Resource | Recommendation |
|:---------|:---------------|
| CPU | 2 vCPU |
| Memory | 2–4 GB |
| Storage | 20 GB |
| Network | Static IP; TCP/UDP 53 and the console port reachable from the DAP, registry and SWFS hosts. Must **not** be an RKE2 node (see [Co-location Constraints](#co-location-constraints)). |

---

## Registry CA Certificate guidance

On some linux hosts, like **RHEL**, you may also need to trust the CA certificate in the system's certificate store. 
If leveraging the Harbor registry for your environment, the CA certificate can be downloaded using the following methods:

- On the registry host, download the certificate from `/data/ca_download/ca.crt`.  
- Download from the Harbor UI: Projects > **your project** > `REGISTRY CERTIFICATE` link.  
- Download using curl:
```
curl -k https://<REGISTRY_COMMON_NAME>:<PORT>/api/v2.0/systeminfo/getcert -o ca.crt
```

On your OS client, trust the CA certificate manually:  

**Ubuntu**
```bash
# Trust the CA in the system store
sudo cp ca.crt /usr/local/share/ca-certificates/
sudo update-ca-certificates
```

**RHEL**
```bash
# Trust the CA in the system store
sudo cp ca.crt /etc/pki/ca-trust/source/anchors/
sudo update-ca-trust extract
```

**SLES**
```bash
# Trust the CA in the system store
sudo cp ca.crt /etc/pki/trust/anchors/
sudo update-ca-certificates
```

**Docker engine (optional)**
```bash
# Copy the CA to the client
sudo mkdir -p /etc/docker/certs.d/<REGISTRY_COMMON_NAME>:<PORT>
sudo cp ca.crt /etc/docker/certs.d/<REGISTRY_COMMON_NAME>:<PORT>/
```

Docker needs no restart: it reads `/etc/docker/certs.d` at each connection. Restart RKE2 if it uses the registry:
```bash
# RKE2 Server
sudo systemctl restart rke2-server.service
# RKE2 Agent
sudo systemctl restart rke2-agent.service
```

## Single Sign-On (OIDC)

DAP can hand user sign-in to an external OpenID Connect (OIDC) identity provider (IdP). The examples
below use [Authentik](https://goauthentik.io/), but any standards-compliant OIDC IdP works the same
way: Keycloak, Entra ID, Okta, and others. Dell officially names only Entra ID and Keycloak. This is
DAP configuration, not an `ap-tools` step: do it in the portal after the install is verified.

### How it fits together

- **DAP is the OIDC client and your IdP is the provider.** The portal's identity service is Keycloak
  underneath. It *brokers* the login to your IdP, then creates a matching federated DAP user on first
  sign-in.
- **One configuration covers both UIs.** The orchestrator UI signs in through the portal's realm, so
  you configure OIDC once, in the portal.
- **Roles come from claims.** A *mapper* turns "claim X contains value Y" into a DAP role. Users with no
  matching mapper can sign in but get no role.
- **Local accounts keep working.** The sign-in page gains an SSO option next to the username/password
  form. Keep the local administrator account as a break-glass fallback; Dell documents an explicit
  fallback only for LDAP, so do not disable it.

### 1. Create the client in your IdP

Create an OIDC application/provider in the IdP with these settings:

| Setting | Value |
|---|---|
| Client type | **Confidential** (DAP sends a client secret) |
| Client ID | **A UUID.** DAP's API schema types the client ID as `uuid`. Many IdPs generate random non-UUID IDs by default, so set one explicitly (e.g. from `uuidgen`). |
| Redirect URI | `https://portal.myhost.mydomain.lab/auth/realms/<tenant-id>/broker/oidc/endpoint` (strict match). DAP shows the exact value, with a copy button, in its OIDC dialog. On a default install `<tenant-id>` is `f47ac10b-58cc-4372-a567-0e02b2c3d479`. |
| Grant types | `authorization_code` (and `refresh_token`) |
| Scopes | `openid`, `email`, `profile`, plus a scope that emits **group membership** (commonly `groups`) |
| Signing | Asymmetric (RS256 or similar) with a published JWKS, so DAP can validate signatures |

Also create the groups you want to map to DAP roles, for example `dap-access` (allowed to sign in) and
`dap-admins` (full admin). Restrict the application to `dap-access` in the IdP if you want an explicit
login gate.

**For example, Authentik (2026.x):**
- Create an *OAuth2/OpenID Provider* plus an *Application* bound to it.
- Set the Client ID field to your UUID and keep the client type *Confidential*.
- Add the redirect URI with *Strict* matching.
- Add the `openid`, `email`, `profile` and a `groups` scope mapping. A typical mapping expression is
  `return {"groups": [g.name for g in request.user.groups.all()]}`. It emits **direct** group
  memberships only, so put admins directly in the admin group.
- Bind the Application to the `dap-access` group, which makes it the login gate.
- Make sure the provider's allowed grant types include `authorization_code`. In Authentik 2026.8 a
  provider created through the API or `ak shell` can end up with an empty grant-type list, which rejects
  every login (see Troubleshooting).
- The discovery URL is `https://auth.mydomain.lab/application/o/<app-slug>/.well-known/openid-configuration`.

### 2. Configure the connector in DAP

In the portal: **Home → Identity Management tile → Go to Settings → OIDC Connect → Configure**.

| Field | Value |
|---|---|
| Redirect URI | Read-only. It must match what you registered in the IdP. |
| Use Discovery Endpoint | ✅ Your IdP's `/.well-known/openid-configuration` URL. This auto-fills the issuer, authorization, token, userinfo, JWKS and logout URLs. |
| Authentication Method | *Use Client Secret with POST Method* (or Basic, if your IdP prefers it) |
| ID / Secret | The UUID client ID and the secret from the IdP |
| Scopes | Comma-separated, e.g. `openid,email,profile,groups`. Without this the scope is only `openid`, and no groups arrive. |
| Validate Signatures | ✅ |
| Use PKCE | ✅ if the IdP supports S256 (most do) |

Then open the **Mapper** tab and add one mapper per role:

| Claim Name | Claim Value | Role |
|---|---|---|
| `groups` | `dap-admins` | `SuperAdmin` |
| `groups` | `dap-viewers` (example) | `Portal Viewer` / `Orchestrator Viewer` |

The predefined roles are `SuperAdmin`, `Portal Administrator`, `Portal Operational Manager`,
`Portal Viewer`, `Orchestrator Administrator`, `Orchestrator Application Admin`,
`Orchestrator Operational Manager` and `Orchestrator Viewer`.
- Dell's docs say the claim is read from the **access token**. Make sure your IdP puts the groups claim
  there; Authentik's access-token JWT carries the same claims as the ID token.
- Changing a mapper logs out signed-in OIDC users who are affected by the change.

### 3. Test

1. In a private browser window, open `https://portal.myhost.mydomain.lab`, choose the SSO option and sign
   in at the IdP. You land back in the portal with the mapped role.
2. Open `https://orchestrator.myhost.mydomain.lab`; it signs in through the same session.
3. Confirm the federated user and its role. Check *Identity Management → Users* in the portal, or use
   the REST API with a portal API client (client ID/secret with an admin role):
   ```bash
   PORTAL=https://portal.myhost.mydomain.lab
   TENANT=f47ac10b-58cc-4372-a567-0e02b2c3d479   # your tenant/org ID
   TOKEN=$(curl -s "$PORTAL/rest/v1/oidc/token" \
     -d grant_type=client_credentials -d scope=portal -d org_id="$TENANT" \
     -d client_id="$CLIENT_ID" --data-urlencode client_secret="$CLIENT_SECRET" | jq -r .access_token)
   # Note: the Authorization header is the raw token, with no "Bearer " prefix.
   curl -s -H "Authorization: $TOKEN" "$PORTAL/rest/v1/iam/users" \
     | jq '.results[] | {username, email, roles: [.roles[].name]}'
   ```
   The new user appears with the role(s) from your mapper. Add `-k` to both `curl` calls only if the
   portal still uses DAP's self-signed certificate.

### Requirements and gotchas

- **Network:** DAP's Keycloak pod must reach the IdP's discovery, token and JWKS URLs over HTTPS. That
  means cluster DNS must resolve the IdP and egress must allow it. On air-gapped sites, run the IdP inside
  the air-gap.
- **Private IdP certificate:** if the IdP's TLS certificate comes from a private CA, upload that CA in the
  portal (**Settings → Entitlement → Certificates → Upload**, *Used for* = **OIDC**). A publicly trusted
  IdP certificate needs no upload.
- **Reverse proxies in front of DAP:** if a proxy terminates TLS for the portal, it must pass the
  original `Host` header to DAP. DAP builds its OIDC `redirect_uri` from `Host`, so a proxy that rewrites
  it to the upstream address breaks the login. For example, Caddy needs `header_up Host {host}` when the
  upstream is HTTPS.
- **Users managed by OIDC** can't be edited for the fields the IdP owns; manage them in the IdP.
- **API clients are separate.** Service accounts and API clients (client-credentials tokens from
  `/rest/v1/oidc/token`) are DAP's own token issuer and are not affected by the external IdP.

### Troubleshooting

When SSO fails, first work out which side refused the login.

1. Read DAP's Keycloak broker log:
   ```bash
   kubectl -n dell-portal logs dsp-iam-login-svc-0 -c keycloak --since=30m \
     | grep -E 'IDENTITY_PROVIDER|LOGIN_ERROR|Redirection URL contains an error|broker'
   ```
2. A line `Redirection URL contains an error ... error=...&error_description=...` means **the IdP**
   rejected the authorize request, and the description says why. Check the IdP's own log for the same
   timestamp.

| Symptom | Likely cause |
|---|---|
| `error=invalid_request`, "The request is otherwise malformed"; Authentik logs "Invalid grant_type for provider" | The provider's allowed grant types are empty or lack `authorization_code` |
| IdP shows "Redirect URI Error" | The redirect URI registered in the IdP doesn't exactly match DAP's (host, tenant ID, trailing path) |
| Login succeeds but the user has no role | No mapper matches: the scope list lacks `groups`, the claim isn't in the access token, the value is misspelled, or the user is only an *indirect* (nested) group member |
| Redirect goes to an IP or internal host name | A reverse proxy isn't passing the original `Host` header |
| Timeouts or TLS errors fetching discovery/JWKS | Keycloak can't reach the IdP, or the IdP's certificate is untrusted (upload its CA as an **OIDC** certificate) |
| Local admin login also fails | Unrelated to OIDC. On DAP 2.1.1.0, check that `postgresql-postgresql-0` is the Postgres primary (see [Node hard-down](#node-hard-down-stuck-pods-and-portal-login-dap-2110)). |

Dell references:
- [Configure OpenID Connect in Dell Automation Platform](https://www.dell.com/support/manuals/en-us/dell-automation-platform-components/dap_p_security_cg/configure-openid-connect-in-dell-automation-platform?guid=guid-a963db96-271d-47c4-8a58-1e17dd2126ae&lang=en-us)
- [Add an OIDC Connect mapper](https://www.dell.com/support/manuals/en-us/dell-automation-platform-components/dap_p_security_cg/add-an-oidc-connect-mapper?guid=guid-3fc99dcf-29b1-48bb-891e-ed693378277f&lang=en-us)

## Network Requirements

### IP Assignment

- **RKE2 / Automation Platform**: Static IP or DHCP reservation is **required**. MetalLB binds the host's primary management IP at install time.
- **SeaweedFS / Harbor**: Static IP or DHCP reservation is strongly recommended.

### Hostname Considerations

RKE2 uses the system hostname as the Kubernetes node name. Node names must conform to DNS-1123 subdomain format (RFC 1123): lowercase alphanumeric with hyphens, matching `[a-z0-9]([-a-z0-9]*[a-z0-9])?`. Verify your hostname before installation.

### DNS Records

DNS A records are required for Automation Platform and strongly recommended for all other services. Example schema:

| Service | FQDN | IP Address |
|:--------|:------|:-----------|
| Harbor | `registry.harborhost.mydomain.lab` | 192.168.50.20 |
| SeaweedFS | `artifacts.swfshost.mydomain.lab` | 192.168.50.25 |
| RKE2 Node | `myk8snode.mydomain.lab` | 192.168.50.30 |
| RKE2 TLS-SAN (multi-node) | `myk8scluster.mydomain.lab` | 192.168.50.30, .31, .32 |
| AP Portal | `portal.myhost.mydomain.lab` | 192.168.50.30 |
| AP Orchestrator | `orchestrator.myhost.mydomain.lab` | 192.168.50.30 |
| AP mTLS | `mtls-orchestrator.myhost.mydomain.lab` | 192.168.50.30 |
| AP mTLS Recovery | `mtls-recovery-orchestrator.myhost.mydomain.lab` | 192.168.50.30 |
| Local Rendezvous (FDO) | `rv.dell.fdo` | 192.168.50.30 |

**Important DNS notes:**

- The TLS-SAN cluster entry is only needed for multi-node clusters; each server node should resolve to the shared FQDN.
- The `mtls-` and `mtls-recovery-` prefixes are hard requirements for Orchestrator device mTLS authentication.
- The `rv.dell.fdo` record is only required when Global Rendezvous (`rv.dell.com`) is unavailable (e.g., air-gapped FDO onboarding).
- Avoid DNS zones named `.local` (conflicts with RFC 6762 mDNS) or `local.edge` (per Dell guidance).
- Wildcard DNS is supported. For example, `*.myhost.mydomain.lab` resolving to the AP host IP covers all four AP records with a single entry.
- **Not sure which names ap-tools will use?** `install rke2` (single-node), `install harbor` and `install swfs` print them at the start and warn about any that don't resolve yet. See [Naming Conventions](#naming-conventions).
- **No DNS server?** `install dns-server` on a separate host creates exactly this schema from `DNS_DAP_IP` (+ `DNS_DAP_NODE_IPS` for the multi-node cluster name), `DNS_REGISTRY_IP`, `DNS_SWFS_IP`, `DNS_FDO_RV_IP` and `DNS_EXTRA_RECORDS` — see [DNS Server (Technitium)](#dns-server-technitium).

### Naming Conventions

Every service name is a prefix in front of `HOST_FQDN`, which defaults to this host's name
(`<hostname>.$BASE_DOMAIN`). Pick one of these layouts:

| Layout | Set | Portal / Orchestrator | Registry | SeaweedFS |
|:--|:--|:--|:--|:--|
| Per host (default) | nothing (host `dap1`, `BASE_DOMAIN=mydomain.lab`) | `portal.dap1.mydomain.lab`, `orchestrator.dap1.mydomain.lab` | `registry.dap1.mydomain.lab` | `admin.dap1.mydomain.lab`, … |
| Flat (one DAP per domain) | `HOST_FQDN=mydomain.lab` | `portal.mydomain.lab`, `orchestrator.mydomain.lab` | `registry.mydomain.lab` | `admin.mydomain.lab`, … |
| Multi-node | `HOST_FQDN=<cluster name>` on `install ap-bundle` | `portal.<cluster>`, `orchestrator.<cluster>` | — | — |
| Your own names | `PORTAL_FQDN`, `ORCHESTRATOR_FQDN`, `HARBOR_COMMON_NAME`, `SWFS_*_FQDN` | as set | as set | as set |

The `mtls-` / `mtls-recovery-` names always derive from `ORCHESTRATOR_FQDN`.

**Hosts named after a service.** A dedicated registry host is often named `registry`. Its registry name defaults to
`HOST_FQDN` itself (`registry.mydomain.lab`, not `registry.registry.mydomain.lab`). The same applies to a SeaweedFS
host named `admin`, `master`, `filer` or `s3`, for that one name. A host named `portal` or `orchestrator` is
not changed (the other DAP name would still hang off it); ap-tools warns instead and suggests the flat layout.
An existing install keeps the name it was built with; set the variable to rename it.

**Checked early.** `install rke2` (single-node), `install harbor` and `install swfs` print the names they will use,
warn when a name repeats its first label (`orchestrator.orchestrator.…`), and warn about names that don't
resolve yet. These checks never stop the run. `install ap-bundle` still stops when a DAP name does not resolve.

### Local Registry

When using a private registry, all required container images must exist on the registry or it must act as a pull-through mirror. The `push` command uses Docker Engine to pull and push images; Docker is installed automatically if not present.

`install harbor` automatically creates all required projects. When using a different registry, pre-create the following projects:

| Project | Source | Used By |
|:--------|:-------|:--------|
| `rancher` | docker.io | RKE2 core |
| `haproxytech` | docker.io | HAProxy ingress |
| `longhornio` | docker.io | Longhorn storage |
| `metallb` | quay.io | MetalLB load balancer |
| `frrouting` | quay.io | MetalLB (FRR backend) |
| `chrislusf` | docker.io | SeaweedFS |
| `e2e-test-images` | registry.k8s.io | DNS utility (when `INSTALL_DNS_UTILITY=true`) |
| `library` | docker.io | Local Path Provisioner (when `INSTALL_LOCAL_PATH_PROVISIONER=true`) |
| `velero` | docker.io | Velero backup |
| `grafana` | docker.io | Grafana and Loki (SeaweedFS monitoring) |
| `prom` | docker.io | Prometheus (SeaweedFS monitoring) |
| `prometheus` | quay.io | Prometheus, node-exporter, Alertmanager (RKE2 monitoring) |
| `prometheus-operator` | quay.io | Prometheus Operator and its config reloader |
| `kube-state-metrics` | registry.k8s.io | kube-state-metrics |
| `jkroepke` | ghcr.io | The monitoring chart's webhook certgen (kube-prometheus-stack 84 and later) |
| `fluent` | cr.fluentbit.io | Fluent Bit |
| `$REGISTRY_PROJECT_NAME` | AP bundle | Dell Automation Platform images |

---

## Operational Notes

### Multi-Node Clusters

- Set `CLUSTER_TYPE=multi-node` before the initial `install rke2` to configure Longhorn with appropriate replica counts.
- Use `join` only against RKE2 clusters of the same version. Joining a cluster not created by this script may cause configuration conflicts.
- If the initial install used `-registry`, all joined nodes must also specify `-registry`.
- If the initial install used `-tls-san`, all joined server nodes must also specify `-tls-san`.
- **Join address rule:** **join via the first server's node IP** — e.g. `join server 10.0.0.11 <token> -tls-san <cluster>`. Do **not** join via the cluster/`-tls-san` name: that name should resolve to the **ingress VIP** (which does not serve the RKE2 API/supervisor port 9345 → `rke2-server` fails to start) or round-robin across nodes — both make it an unreliable join target. Also never join via a node's own FQDN (RKE2 adds only the short hostname and `-tls-san` entries to the API cert, so `<node>.<domain>` fails an x509 SAN check). A node IP always works.
- **Set `HOST_FQDN=<cluster-name>` on `install ap-bundle`** so the portal/orchestrator/`mtls-*` FQDNs match the DNS that points at the ingress VIP. Without it, the bundle pre-flight checks `portal.<hostname>` and aborts.

### Multi-Node DNS (the VIP vs. API split)

Multi-node has **two distinct addresses** that must be different records — conflating them is the most common multi-node failure:

| Name | Resolves to | Used by |
|:-----|:------------|:--------|
| `portal.<cluster>`, `orchestrator.<cluster>`, `mtls-orchestrator.<cluster>`, `mtls-recovery-orchestrator.<cluster>` | **ingress VIP** (`LB_IP`) | DAP Portal / Orchestrator / device mTLS |
| `<cluster>` (the bare `-tls-san` name) | **the node IPs** (one A record each, round-robin) | Kubernetes API |

- The ingress VIP (`LB_IP`) is the **only** VIP this tool manages; it fronts HTTPS ingress, **not** the Kubernetes API server.
- The cluster/`-tls-san` name must point at the **node IPs** (or your own external API load balancer) — never the ingress VIP, or node joins fail. DNS round-robin is adequate API "HA" for labs (no health-checking); for production API HA, front the API with a real load balancer and use its VIP as `-tls-san`.
- A `*.<cluster>` wildcard → the VIP cleanly covers the four service records, while the bare `<cluster>` name stays a separate record set → the node IPs (a wildcard does not match the bare name). Example — cluster `cl.example.lab`, nodes `.11/.12/.13`, VIP `.20`: `cl.example.lab` → A `.11`,`.12`,`.13`; `*.cl.example.lab` → A `.20`. Then install with `-tls-san cl.example.lab`, `LB_IP=.20`, and `HOST_FQDN=cl.example.lab` on `install ap-bundle`.

### Multi-Node Resilience

For a cluster that tolerates a single node failure without manual recovery:

- **Floating ingress VIP** — set `LB_IP` to a dedicated free IP in the nodes' L2 subnet (not a node IP) and point `portal.*`/`orchestrator.*`/`mtls-*` DNS at it. MetalLB announces the VIP from one node and re-elects a new speaker within seconds if that node fails, so the portal stays reachable. Left at its default (`LB_IP` = a single node's IP) the VIP would be lost while that node is down. This VIP fronts **ingress only** — the Kubernetes API is not load-balanced by this tool, so the `-tls-san` cluster name must resolve to the node IPs (see "Multi-node DNS" below), not this VIP.
- **Automatic pod recovery** — on multi-node installs Longhorn is configured with `nodeDownPodDeletionPolicy: delete-statefulset-pod`. When a node fails ungracefully, StatefulSet pods **that use Longhorn volumes** on the dead node are deleted automatically so replacements can start on healthy nodes without manual force-deletion (which otherwise blocks on `Multi-Attach` errors). StatefulSet pods **without** volumes are not covered; see "Node hard-down: stuck pods and portal login (DAP 2.1.1.0)" below.
- **CSI registration check** — after Longhorn installs, `install rke2` verifies the `driver.longhorn.io` CSI driver registered on every node and bounces `longhorn-csi-plugin` if a node's `CSINode` is empty (a known post-rejoin condition that otherwise fails all volume attaches).

### Node hard-down: stuck pods and portal login (DAP 2.1.1.0)

Observed on DAP **2.1.1.0** (3-node cluster, Longhorn 1.11) when a node was powered off:

- **StatefulSet pods without volumes stay `Terminating` on the dead node until it returns.** These are `dell-portal/dsp-iam-login-svc-*` (Keycloak) and `dell-orchestrator/hzp-eoproxy-svc-*`. Kubernetes never force-deletes them, and Longhorn's policy only covers pods with Longhorn volumes. Both run several replicas, so service continues. To clear them while the node stays down, **first confirm the node is actually powered off**, then:
  ```bash
  kubectl taint node <dead-node> node.kubernetes.io/out-of-service=nodeshutdown:NoExecute
  # after the node is back and Ready:
  kubectl taint node <dead-node> node.kubernetes.io/out-of-service=nodeshutdown:NoExecute-
  ```
  This is Kubernetes' non-graceful node shutdown: it force-deletes the node's pods and detaches its volumes. Never apply it to a node that might still be running, such as one that only lost its network: the old and new pods would run side by side.
- **Portal login can stay down after a Postgres failover, even once all nodes are healthy (DAP 2.1.1.0 defect).** Keycloak logs `Could not find a server with specified targetServerType: primary` whenever `postgresql-postgresql-0` is not the portal Postgres primary. pgpool relays the `in_hot_standby` flag from node 0, and Keycloak refuses a standby. The taint does not fix this. Recovery: make `postgresql-postgresql-0` the primary again. The steps are in the bundled skill's [troubleshooting #20](skills/deploy-dell-ap/reference/troubleshooting.md).

### Time Synchronization (NTP)

Clock skew across nodes breaks etcd quorum, TLS validation, and DAP tokens. Set `NTP_SERVERS` (e.g. `NTP_SERVERS="time.example.com 10.0.0.1"`) so a known time source is configured on **every** node during `install rke2` and `join` and re-verified during `install ap-bundle`. ap-tools forwards the variable to `rke2_installer.sh`, which performs the configuration (chrony if present, otherwise systemd-timesyncd) using the same `# ap-tools NTP` marker as earlier ap-tools versions, so previously-configured hosts reconcile instead of accumulating entries. Leave empty to keep the OS default. The `install ap-bundle` pre-flight always reports the current sync state regardless.

### Storage — multipathd

`multipathd` claims Longhorn's iSCSI `sd*` block devices via device-mapper and breaks every CSI mount (`exit status 32` / `Can't open blockdev`, pods stuck in `Init:`). The node preparation step disables and masks `multipathd` and writes an `sd*` blacklist drop-in at `/etc/multipath/conf.d/99-ap-tools.conf` on every node (a pre-existing site `/etc/multipath.conf` is preserved untouched) so the protection persists even if a package update re-enables it. Prior enablement is recorded in `/var/lib/ap-tools/state.env` and restored by `uninstall rke2`. On these nodes the OS root disk is NVMe, so excluding all `sd*` devices is safe. No manual action is required for new deployments.

### Local-path storage (single node only)

With `INSTALL_LOCAL_PATH_PROVISIONER=true`, `install rke2` installs Rancher's Local Path Provisioner as the default
StorageClass instead of Longhorn, and skips Longhorn's packages and `iscsid`. DAP needs only a default StorageClass,
and all of its volumes are `ReadWriteOnce`, which local-path serves. Each volume is a folder (`local` volume) on the
node's disk. Before you choose it:

- **Single node only.** A local-path volume stays on the node that made it. If that node is lost, its pods can't
  start anywhere else, and their data is gone with it. ap-tools refuses `join` and `install rke2` with
  `CLUSTER_TYPE=multi-node` when `INSTALL_LOCAL_PATH_PROVISIONER=true`, and `install ap-bundle` refuses a cluster of
  more than one node whose default class is local-path. For more than one node, use Longhorn.
- **Put `PVC_DATA` on its own disk.** Local-path doesn't enforce PVC sizes, and nothing stops a volume filling the
  disk (Longhorn keeps 5 to 10 % free). By default the volumes sit in `/opt/local-path-provisioner`, on the same disk
  whose 850 GB DAP counts as ephemeral storage. When that disk fills, the node goes into `DiskPressure`, evicts pods,
  and DAP goes down. A separate disk mounted at, say, `/data` with `PVC_DATA=/data` keeps DAP's data apart.
- **`uninstall rke2` deletes the volumes.** With a custom `PVC_DATA`, rke2-installer removes that folder, and DAP's
  data with it. Back up first.
- **Velero copies files, not snapshots.** Without Longhorn's CSI driver, `install velero` backs volumes up with
  Velero's node-agent (file-system backup), file by file while the pods keep running. Spec 30's T1 restored
  `dell-portal` from such a backup with its databases working; restore it as
  [Restoring a DAP namespace](#restoring-a-dap-namespace) says.
- **`install monitoring`** puts Prometheus on the cluster's default class when you leave `PROMETHEUS_STORAGE_CLASS`
  unset.
- **With SELinux enforcing (Rocky, RHEL), a rolling update locks the old pod out of its volume.** Each pod that
  mounts a local-path volume relabels its folder with that pod's own SELinux categories. During a rolling update the new
  pod starts beside the old one on the same volume, and from then on the old pod gets `Permission denied` on its data
  until it stops. SELinux logs no denial for it. The new pod works. In DAP, `hzp-product-svc` (which holds
  `hzp-shared-pvc` and `hzp-ese-pvc`) rolls one pod at a time, but its new pod still starts while the old one is shutting
  down (about 30 seconds in spec 30's run), so on these hosts the old pod's last writes as it stops can fail. A workload
  that surges keeps the old pod locked out until the new one is ready. Ubuntu (AppArmor) is not affected. Leap 16
  also enforces SELinux by default and is likely affected, but wasn't tested. Checked on Rocky 10.3 (spec 30, T2).

### Co-location Constraints

- Harbor and SeaweedFS may coexist on the same host provided they use different TCP ports.
- Running `install rke2` on the same host as Harbor or SeaweedFS should be used **with caution** due to potential port and resource conflicts with Automation Platform services. Tested combination (2026-10-23): `install harbor` **before** `install rke2` on one host, with Harbor on its default **8443** (never 443, which the DAP ingress uses). Harbor's `:80` does not collide either: the ingress receives 80/443 through the MetalLB `LoadBalancer` (Kubernetes' NAT rules run before Docker's, also after a reboot), and the HAProxy pods run on the pod network. Size an all-in-one host per [Minimum Resources](#minimum-resources). The manual guide's [Step 1A](docs/dap-install/ubuntu-dap-ddpc-manual-install.md#step-1a--optional-run-harbor-on-this-host) covers the same layout by hand.
- **Never co-locate `install dns-server` with RKE2.** Technitium binds `:53` and rewrites the host's `/etc/resolv.conf` to `127.0.0.1`; RKE2 then hands CoreDNS a loopback-free fallback (`8.8.8.8`), so pods stop resolving the DAP/registry names, and `systemd-resolved`'s stub listener collides on `:53`. `install dns-server` refuses a host with an active `rke2-server`/`rke2-agent` unless `DNS_ALLOW_COLOCATION=true`. A Harbor or SeaweedFS host is fine (different ports) — their names are simply seeded via `DNS_REGISTRY_IP` / `DNS_SWFS_IP`.

### Debug Mode

Set `DEBUG=1` (default) for verbose output from all helper scripts. Set `DEBUG=0` to suppress helper output and show only top-level progress messages.

### Additional Tools

| Tool | Description |
|:-----|:------------|
| **k9s** | Terminal UI for Kubernetes cluster management. Installed automatically during `install rke2`. Run with `k9s`. |
| **dnsutils** | Kubernetes DNS debugging pod (deployed to the `default` namespace). Disable with `INSTALL_DNS_UTILITY=false`. Usage: `kubectl exec -it dnsutils -- nslookup kubernetes.default` |
| **longhornctl** | Longhorn CLI for storage operations. Installed alongside Longhorn. |
| **logs.sh** | Dell support log collector (KB 000216838). Downloaded during `install ap-bundle` into `ap-install/ap-utilities/`. |

---

## Open-Source References

- [Rancher RKE2](https://docs.rke2.io/)
- [Kubernetes DNS Utility](https://kubernetes.io/docs/tasks/administer-cluster/dns-debugging-resolution/)
- [MetalLB](https://metallb.io/)
- [Longhorn](https://longhorn.io/)
- [HAProxy Tech Kubernetes Ingress](https://www.haproxy.com/documentation/kubernetes-ingress/)
- [Harbor](https://goharbor.io/)
- [SeaweedFS](https://github.com/seaweedfs/seaweedfs)
- [Technitium DNS Server](https://technitium.com/dns/)
- [Velero](https://velero.io/)
- [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack)
- [Fluent Bit](https://fluentbit.io/)
- [Caddy](https://caddyserver.com/)
- [K9s](https://k9scli.io/)

## Dell Technologies References

- [Dell Automation Platform](https://www.dell.com/en-us/lp/dt/automation-platform)
- [KB 000216838 - Log Collection](https://www.dell.com/support/kbdoc/en-us/000216838/how-to-retrieve-logs-bundle-for-troubleshooting-nativeedge-solution)

## Author Notes

Thanks to all the nerds out there who think infrastructure automation is fun and motivated me to make this tool!

---

## Upstream / Credits

This is an original orchestration helper and is **not affiliated with, endorsed by, or supported by Dell
Technologies**. It installs the proprietary Dell Automation Platform bundle (which you must be entitled to and
download yourself — it is not redistributed here) by orchestrating these open-source tools; all credit to their
authors. See [NOTICE](NOTICE) for the full list + licenses.

- Rancher RKE2 (Apache-2.0), Longhorn (Apache-2.0), Helm (Apache-2.0), Velero (Apache-2.0), Fluent Bit (Apache-2.0), Docker (Apache-2.0)
- HAProxy ingress — **GPL-2.0-or-later** (provide source/offer if its binary is bundled)
- Technitium DNS Server — **GPL-3.0** (bundled in binary form by `offline-prep` for `install dns-server`; the archive's
  `LICENSES/` carries the written source offer), via the sibling
  [technitium-dns-installer](https://github.com/Chubtoad5/technitium-dns-installer) (Apache-2.0)

## License

Licensed under the **Apache License 2.0** — see [LICENSE](LICENSE) and [NOTICE](NOTICE).
