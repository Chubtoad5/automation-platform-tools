# ap-tools CLI contract

> A snapshot of the `ap-tools` interface for agent use. The live `ap-tools -h` output and the
> repository `README.md` are the source of truth — if they disagree with this file, trust them.

Run as **root** on the target host. Air-gapped mode is auto-detected when `ap-offline.tar.gz` is present
in the working directory.

## Synopsis
```
ap-tools [COMMAND] [OPTIONS]
```

## Commands
| Command | Purpose | Required |
|:--|:--|:--|
| `install rke2` | RKE2 cluster + MetalLB + HAProxy ingress + Longhorn + k9s | none (optional `-tls-san`, `-registry`, `push`) |
| `install harbor` | Harbor registry with self-signed certs + projects | none |
| `install swfs` | Single-node SeaweedFS (S3 / Filer, optional SMB/NFS) | none (optional `-registry`, `push`) |
| `install dns-server` | Bare-metal Technitium DNS Server on **this** host + seeded DAP/registry/SWFS A records | `DNS_DAP_IP` (+ `DNS_DAP_FQDN` on a dedicated host) to seed the DAP records; **no** `-registry`/`push`/`-tls-san`; refuses an active RKE2 node unless `DNS_ALLOW_COLOCATION=true` |
| `uninstall dns-server` | Remove the DNS server and restore the host resolver (`/etc/dns` kept unless `PURGE_DATA=true`) | none (`AP_ASSUME_YES=true` skips the prompt) |
| `install velero` | Velero backups to a SeaweedFS S3 bucket | `VELERO_S3_URL`, `VELERO_S3_ACCESS_KEY`, `VELERO_S3_SECRET_KEY` (multi-cluster: also `VELERO_BUCKET=<cluster-id>`) |
| `install monitoring` | kube-prometheus-stack + Fluent Bit | `MONITORING_HOST` |
| `install ap-bundle` | Stage the DAP bundle; emit `ap-install-upgrade-cmd.txt` | `-registry <host:port> <user> <pass>` |
| `install ddpc-bundle` | Stage the Dell Distributed Private Cloud add-on on a running DAP; pre-checks cluster/DAP version/registry/headroom; emit `ddpc-install-upgrade-cmd.txt` | none (optional `-registry …`; omitted = reuse the orchestrator `docker-secret` registry). DAP must already be deployed and healthy. |
| `uninstall ddpc-bundle` | Remove the DDPC staging (bundle tree + cmd file) and print Dell's in-cluster uninstall commands | none |
| `offline-prep` | Build `ap-offline.tar.gz` for air-gapped install | none (needs internet) |
| `push` | Pull required images and push them to a registry | `-registry …` |
| `join server <fqdn> <token>` | Join a control-plane node | (optional `-tls-san`, `-registry`) |
| `join agent <fqdn> <token>` | Join a worker node | (optional `-registry`) |
| `upgrade dap` | Check a running DAP, stage the new bundle; emit `dap-upgrade-cmd.txt` | `DAP_CLIENT_ID`, `DAP_CLIENT_SECRET` (a client with an **orchestrator** admin role), a backup |
| `upgrade ddpc` | The same for the DDPC add-on; emit `ddpc-upgrade-cmd.txt` | DAP upgraded first, a backup |
| `upgrade dap verify`, `upgrade ddpc verify` | After the command has finished: wait until DAP has settled, then check it | none (the API client adds checks) |
| `upgrade rke2 <server\|agent\|both> <stable\|version>` | Upgrade cluster nodes | (optional `-registry`) |

## Options
- `-tls-san <fqdn-or-ip>` — extra Subject Alternative Name on the API-server cert. Required for
  multi-node. Valid with `install rke2`, `join server`.
- `-registry <host:port> <user> <pass>` — private registry (FQDN/IP + port, **no** `https://`). Valid
  with `install rke2`, `install ap-bundle`, `install ddpc-bundle`, `install swfs`, `push`, `join`, `upgrade rke2`, `upgrade ddpc`.

## Install order
(`dns-server` on a separate host, only when the user has no DNS) → `rke2` → (`harbor` and/or `swfs`) → join nodes
(multi-node) → `ap-bundle` → run `install-upgrade.sh` → optionally `ddpc-bundle` → run its `install-upgrade.sh`
→ optionally `velero`, `monitoring`.

## Key environment variables
Set inline, e.g. `sudo BASE_DOMAIN=mydomain.lab ./ap-tools install rke2`.

| Variable | Default | Notes |
|:--|:--|:--|
| `BASE_DOMAIN` | `edge.lab` | Base DNS domain for all service FQDNs. |
| `CLUSTER_TYPE` | `single-node` | Set `multi-node` before the first `install rke2`. |
| `HOST_FQDN` | `<hostname>.<BASE_DOMAIN>` (an FQDN hostname is used as-is) | Base FQDN the portal/orchestrator/`mtls-*` names derive from. For `portal.<domain>` / `orchestrator.<domain>` set `HOST_FQDN=<domain>`. **Multi-node: set this to the cluster name on `install ap-bundle`** so those FQDNs match the DNS pointing at the ingress VIP (else the pre-flight checks `portal.<hostname>` and aborts). |
| `LB_IP` | host `MGMT_IP` | The MetalLB **ingress** VIP (portal/orchestrator HTTPS). Single-node: leave default (= host IP). Multi-node: set to a dedicated free L2 IP (not a node IP). **Not** an API-server LB. |
| `LB_VIP` | _(empty)_ | **Deprecated alias for `LB_IP`** — still honored if set, but prefer `LB_IP`. |
| `NTP_SERVERS` | _(empty)_ | NTP server(s) to configure on every node (`install rke2`/`join`) and verify at `install ap-bundle`. Empty = OS default. |
| `RKE2_VERSION` | `v1.36.6+rke2r1` | RKE2 release to install. Unset: re-runs keep the running version, joins take the cluster's. |
| `AP_BUNDLE_URL` | pinned (v2.1.1.3) | DAP bundle URL. Override to deploy a different version, or point at a pre-staged `.zip` filename in the working dir to skip the download. |
| `DDPC_BUNDLE_URL` | pinned (v4.4.0.0) | DDPC add-on bundle URL (~6 GB), or a pre-staged `.zip` filename in the working dir. |
| `DDPC_REQUIRED_DAP_VERSION` | `2.1.1.3` | Exact DAP orchestrator version the DDPC pre-flight requires (`any` disables the gate). |
| `DDPC_SKIP_IMAGES_LOADER` | `$SKIP_IMAGES_LOADER` | `true` if the DDPC images are already in the registry. |
| `DDPC_IMAGE_LOADER_PARALLEL_JOBS` / `DDPC_IMAGE_LOADER_MAX_RETRIES` | `5` / `3` | DDPC image-push parallelism and per-image retries. |
| `DDPC_INSTALL_TYPE` / `DDPC_INSTALL_TIMEOUT` / `DDPC_LOG_LEVEL` | `KUBERNETES` / `600` / _(empty)_ | Pass-throughs to DDPC's installer (`INSTALL_TYPE`, `INSTALL_TIMEOUT`, env-only `LOG_LEVEL`). Unset, `upgrade ddpc` uses a timeout of `1800`. |
| `DDPC_REQUIRED_CPU_HEADROOM` / `DDPC_REQUIRED_MEM_HEADROOM_GB` / `DDPC_REQUIRED_DISK_GB` | `2` / `4` / `30` | DDPC pre-flight gates: **unrequested** cores/GB the cluster must have free, and free disk under `ap-install/`. |
| `DOWNLOAD_DDPC_BUNDLE` | `false` | `true` to include the DDPC bundle in `offline-prep`. |
| `ORG_NAME` / `ORG_DESC` | `changeme` | DAP organization identity. |
| `FIRST_NAME` / `LAST_NAME` / `USERNAME` / `EMAIL` | see README | DAP admin identity. |
| `SKIP_IMAGES_LOADER` | `false` | `true` if the DAP images are already in your registry (skips re-pushing ~126 images at `install ap-bundle`). |
| `DOWNLOAD_AP_BUNDLE` | `false` | `true` to download the (~16 GB) bundle during offline-prep/install. |
| `MGMT_IP` | auto-detected | Override on multi-homed hosts. |
| `DNS_ZONE` | `$BASE_DOMAIN` | `install dns-server`: the primary zone to create. |
| `DNS_DAP_FQDN` / `DNS_DAP_IP` | `$HOST_FQDN` / _(empty)_ | `install dns-server`: the DAP host or cluster FQDN and its **ingress** IP (host IP single-node, `LB_IP` multi-node). Empty `DNS_DAP_IP` = DAP records not seeded. On a dedicated DNS host **set `DNS_DAP_FQDN`** (the default is the DNS host's own name). |
| `DNS_DAP_NODE_IPS` | `$DNS_DAP_IP` | `install dns-server`, multi-node: node IPs for the bare cluster/`-tls-san` name (round-robin). |
| `DNS_REGISTRY_IP` / `DNS_SWFS_IP` / `DNS_FDO_RV_IP` | _(empty)_ | `install dns-server`: also seed `HARBOR_COMMON_NAME`, the four `SWFS_*_FQDN` names, `rv.dell.fdo`. |
| `DNS_EXTRA_RECORDS` | _(empty)_ | `install dns-server`: `name=ip,name=ip` extras (FQDN under the zone or bare label). |
| `DNS_FORWARDERS` | _(empty)_ | `install dns-server`: upstream resolvers for everything outside the zone (`"1.1.1.1, 8.8.8.8"`); empty = root hints. |
| `DNS_ADMIN_PASSWORD` | `$SWFS_HARBOR_PASS` | `install dns-server`: Technitium `admin` console password (pass by reference / at run time). |
| `DNS_ALLOW_COLOCATION` | `false` | `install dns-server`: override the refuse-on-RKE2-node gate. Leave `false`. |

> Env-var overrides for the above are honored on the current `main`. (Older revisions hardcoded some of
> them — if you are on an old checkout and an override is silently ignored, update the repo.)

## After install
- `install ap-bundle` writes `ap-install-upgrade-cmd.txt`. Read it, then run the `install-upgrade.sh`
  command it contains to actually deploy DAP (20–40 min). Watch for `Installation has completed
  successfully` in the output.
- Initial DAP login: `administrator` / `Temporary@123` (forces a password change on first login).
- `install ddpc-bundle` writes `ddpc-install-upgrade-cmd.txt`. Run the command it contains to deploy DDPC into
  the orchestrator (10–25 min: image push + helm). Watch for `Installation has completed successfully`; then
  `helm ls -n dell-orchestrator` must show `dell-distributed-private-cloud` as `deployed`. Re-running the
  same command is safe (same version → skipped; failed → retried).

## Air-gapped
1. On a connected host of the **same OS family and version** as the target: `./ap-tools offline-prep`
   (optionally `DOWNLOAD_AP_BUNDLE=true`, and `DOWNLOAD_DDPC_BUNDLE=true` for the DDPC add-on). Produces
   `ap-offline.tar.gz`.
2. Transfer `ap-offline.tar.gz` + `ap-tools` to the target.
3. On the target: `tar xzf ap-offline.tar.gz` then run `install …` as usual — offline mode is
   auto-detected by the presence of the archive. The Technitium DNS bundle is always inside, so
   `install dns-server` works from the same archive on the (separate) DNS host.
