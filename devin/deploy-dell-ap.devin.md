# Playbook: Deploy Dell Automation Platform (ap-tools)

## Overview
Install Dell Automation Platform (DAP) on-premise using the `ap-tools` script in this repository: an
RKE2 Kubernetes cluster, an optional Harbor registry, and the DAP bundle — single- or multi-node,
online or air-gapped. `ap-tools` runs as root on the target host; SSH in if you are working remotely.
This playbook mirrors `skills/deploy-dell-ap/SKILL.md`; see that skill's `reference/` files for detail.

## What's Needed From User
Collect ALL of the following before doing anything. Do not assume defaults for hosts, DNS, or credentials.
A fill-in worksheet lives at `skills/deploy-dell-ap/dap-deploy-template.env`. Up front, also show the user
the phase list and sizing in `skills/deploy-dell-ap/SKILL.md` ("Lead with this") so they know the shape of
the job.
- Topology: single-node or multi-node (and how many control-plane vs worker nodes).
- Each target host: IP/FQDN, SSH user, and SSH auth (private-key path or password). Root/sudo required.
  **If password auth:** confirm `sshpass` is installed on your (controller) machine; offer to install it.
- Base domain, and confirmation these A records resolve: `portal.`, `orchestrator.`, `mtls-orchestrator.`,
  `mtls-recovery-orchestrator.`. Single-node → host IP. **Multi-node → the ingress VIP**, plus a cluster/API
  name for `-tls-san` that resolves to the **node IPs** (not the VIP).
- **No DNS server?** Offer `ap-tools install dns-server` (Technitium) on a **separate** small host — never an
  RKE2 node. Then collect: that host's IP/SSH; `DNS_DAP_FQDN` (DAP host or cluster FQDN) + `DNS_DAP_IP` (host IP
  single-node, the VIP multi-node) + `DNS_DAP_NODE_IPS` (multi-node node IPs); `DNS_REGISTRY_IP`/`DNS_SWFS_IP`
  if those names are wanted; `DNS_FORWARDERS` for everything else; the console password by reference.
- Multi-node only: whether to use a dedicated floating ingress VIP (`LB_IP`) — a free L2 IP, not a node IP —
  for HA. If used, `portal.`/`orchestrator.`/`mtls-*` DNS point at the VIP. The VIP is **ingress-only**;
  `ap-tools` does not load-balance the Kubernetes API server.
- Registry: install Harbor via ap-tools, or an external OCI registry (host:port + credentials, supplied
  at run time — never committed). Ask whether it **already holds** the RKE2 images (→ `-registry` on
  `install rke2`) and the DAP images (→ `SKIP_IMAGES_LOADER=true`).
- DAP version + bundle: default is the pinned version; for a different one, get the bundle URL
  (`AP_BUNDLE_URL`). Ask if the bundle is pre-staged on the host or should be downloaded.
- NTP: ask which NTP server(s) the nodes should use (`NTP_SERVERS`). Required for consistent time across
  nodes (etcd/TLS/tokens). If none supplied, confirm the hosts are already time-synced.
- Identity: organization name and description; admin first name, last name, username, email.
- Mode: online or air-gapped.
- Optional Dell Distributed Private Cloud (DDPC) add-on: whether the user wants it; bundle source (pinned
  4.4.0.0 / URL / pre-staged zip); registry for its images (`-registry …` or reuse the orchestrator's
  `docker-secret`); whether its images are already in the registry (`DDPC_SKIP_IMAGES_LOADER=true`).
- Confirmation of sizing + supported OS: single-node 18 vCPU / 36 GB RAM / 850 GB+ disk (1 TB preferred);
  multi-node 16 vCPU / **≥ 20 GB RAM per node (3-node)** / 850 GB+ disk per node (16 GB/node wedges the
  Orchestrator install). A node at exactly the floor reports ~1 GB less than allocated — expected; the
  preflight tolerates it.

## Procedure
- Collect every item in "What's Needed From User" and echo it back to the user as a plan.
- Wait for explicit user confirmation ("proceed") before changing anything.
- Run `bash skills/deploy-dell-ap/scripts/preflight.sh --dns <portal,orchestrator,mtls,mtls-recovery> [--multi-node]` on each host and resolve every failure.
- Clone or checkout this repository on the target host and run `chmod +x ap-tools`.
- *(only if the user has no DNS)* On the **separate** DNS host: `sudo BASE_DOMAIN=<domain> DNS_DAP_FQDN=<host-or-cluster-fqdn> DNS_DAP_IP=<host-ip|vip> [DNS_DAP_NODE_IPS="<node ips>"] [DNS_REGISTRY_IP=<ip>] [DNS_FORWARDERS="<upstreams>"] DNS_ADMIN_PASSWORD=<pw> ./ap-tools install dns-server`, then point every DAP/registry host at it (`sudo ./ap-tools config static-ip … -dns <dns-host-ip> -domain <domain> --apply`) and confirm `getent hosts portal.<fqdn>` resolves before continuing.
- Install the cluster: `sudo BASE_DOMAIN=<domain> [NTP_SERVERS=<servers>] ./ap-tools install rke2` (add `-tls-san <cluster-name>`, `CLUSTER_TYPE=multi-node`, and `LB_IP=<free-ingress-vip>` for multi-node HA). Pass the same `NTP_SERVERS` on every node.
- If no external registry exists, run `sudo BASE_DOMAIN=<domain> ./ap-tools install harbor`.
- For multi-node, join each additional node with `sudo [NTP_SERVERS=<servers>] ./ap-tools join server|agent <FIRST-NODE-IP> <token> [-tls-san <cluster-name>]` (token at `/var/lib/rancher/rke2/server/node-token`). **Join via the first server's node IP**, not the cluster/VIP name (the cluster name resolves to the ingress VIP or round-robins → the join fails).
- Stage the bundle: `sudo BASE_DOMAIN=<domain> [HOST_FQDN=<cluster-name>] [SKIP_IMAGES_LOADER=true] ORG_NAME=<org> EMAIL=<email> ./ap-tools install ap-bundle -registry <host:port> <user> <pass>`. **Multi-node: set `HOST_FQDN=<cluster-name>`** so the portal/orchestrator/`mtls-*` FQDNs match your DNS (else the pre-flight checks `portal.<hostname>` and aborts).
- Open `ap-install-upgrade-cmd.txt` and run the `install-upgrade.sh` command it contains; wait for `Installation has completed successfully` (20–40 minutes).
- Verify the install before reporting success (see Specifications).
- *(only if DDPC was requested, and only after DAP is verified up)* `sudo BASE_DOMAIN=<domain> [HOST_FQDN=<cluster-name>] ./ap-tools install ddpc-bundle [-registry <host:port> <user> <pass>]`, then run the command in `ddpc-install-upgrade-cmd.txt` (10–25 min) and confirm `helm ls -n dell-orchestrator` shows `dell-distributed-private-cloud` as `deployed`.

## Specifications
- DAP Portal is reachable over HTTPS at `https://<portal-fqdn>` and serves a login page.
- All cluster nodes report `Ready` (`kubectl get nodes`); DAP pods are `Running`/`Completed` with no `CrashLoopBackOff` (`kubectl get pods -A`).
- The initial admin login `administrator` / `Temporary@123` works and forces a password change.
- No secret values were written to files in the repository.

## Forbidden Actions
- Do NOT skip the intake or assume host addresses, DNS names, or credentials.
- Do NOT run installs out of order — RKE2 must come first. ap-tools installs its own HAProxy ingress; do
  not point it at a pre-existing cluster that has a different ingress controller.
- Do NOT treat exit code 0 as success — verify the platform is actually up.
- Do NOT commit or hardcode secrets.
- Do NOT modify the `ap-tools` script.

## Advice and Pointers
- To upgrade a running DAP: `upgrade dap`, run `dap-upgrade-cmd.txt`, `upgrade dap verify`; then the same with `ddpc`. It
  needs a backup and an API client with an **orchestrator** admin role, not only a portal one (README, "Upgrading DAP and DDPC").
- `install ap-bundle` stages the bundle and writes `ap-install-upgrade-cmd.txt`; it does not deploy DAP
  on its own — you must run the `install-upgrade.sh` command from that file.
- Single-node 36 GB (not 34), multi-node 20 GB/node (not 16) — RKE2 reserves ~2 GB and the bundle
  pre-check measures Kubernetes allocatable capacity. DAP 2.1.1.3 additionally requires **850 GB of
  allocatable ephemeral-storage per node**; provision 1 TB.
- **Multi-node DNS split:** `portal.`/`orchestrator.`/`mtls-*` → the ingress VIP (`LB_IP`); the bare
  cluster/`-tls-san` name → the node IPs. A `*.<cluster>` wildcard → VIP covers the four service records and
  leaves the bare `<cluster>` name free for the node IPs. The VIP is ingress-only, not the API server.
- DNS must resolve before `install ap-bundle`; multi-node derives the names from `HOST_FQDN`, so set
  `HOST_FQDN=<cluster-name>`. With no DNS at all, `install dns-server` on a separate host seeds exactly the
  required records (it refuses to run on an RKE2 node — Technitium takes over port 53 and the host resolver).
- The full CLI contract, DNS examples, and a troubleshooting tree live in `skills/deploy-dell-ap/reference/`.
