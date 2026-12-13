# Changelog — automation-platform-tools

## v2.2.0 — 2026-12-13 — SeaweedFS 4.54, and no Docker restart

Spec 34 (chubtoad-automation).

### Changed
- **SeaweedFS installer v1.5.0 and images-pull-push v1.2.2.** SeaweedFS's shared folder no longer goes down when a
  registry's certificate changes. An existing SeaweedFS host moves from 4.30 to 4.54 the next time you run `install swfs`
  on it: its containers are recreated, so S3, SMB and NFS are down for a short time, and the data stays.
  `SWFS_IMAGE=chrislusf/seaweedfs:4.30` goes back.
- **`uninstall rke2` now deletes Longhorn's data on the host,** as its warning always said. It used to stay in
  `/var/lib/longhorn`. The warning names the folder and its size. In a custom `PVC_DATA` only Longhorn's own entries go.
  `KEEP_LONGHORN_DATA=true` keeps the data. **Scripts that set `AP_ASSUME_YES=true` delete it too.**
- **No sample file by default.** `install swfs` and `offline-prep` downloaded a 685 MB Ubuntu image for the share, and
  both failed when that site was down. The offline bundle is about 1 GB smaller. Files you list in `ARTIFACTS_TO_DOWNLOAD` are still downloaded.

### Fixed
- **`install ap-bundle` and `install ddpc-bundle -registry` restarted Docker** when the registry's certificate was new or
  had changed, which stopped every container on the host, Harbor and SeaweedFS included. They no longer do.
- **The README's quick start gave a Harbor password that doesn't work** (`Harbor12345`; ap-tools sets `changeme` or your
  `SWFS_HARBOR_PASS`). Its commands now set one. `install ap-bundle` also tries the registry login before the 16 GB
  download, and stops if it's refused.
- **`ap-offline.tar.gz` could hold SeaweedFS's admin password and S3 keys,** in the log of an `install swfs` run from the
  same folder before `offline-prep`. The logs are left out now. Check a bundle you already have with
  `tar xzOf ap-offline.tar.gz ap-install/ap-utilities/swfs/seaweedfs-install.log | grep -c 'API Secret'`. If that prints
  1 or more, change that SeaweedFS's password and keys. A host that only ever built bundles has a harmless log.
- **Air-gapped, `install velero`, `install monitoring` and `upgrade rke2` didn't unpack the bundle's RKE2 files.** In a new
  folder they tried to go online; in an old one they used the previous bundle's files. `install ap-bundle` and
  `install ddpc-bundle -registry` failed in a new folder too.
- **Settings in `inputs.env` that did nothing:** `ROTATE_CA`, `HARBOR_ALLOW_DOWNGRADE`, `HARBOR_DB_PASSWORD`,
  `HARBOR_FORCE_ONLINE` and `HARBOR_FORCE_REDEPLOY` for `install harbor`, and `HARBOR_VERSION`, `SWFS_IMAGE` and
  `CADDY_IMAGE` for `offline-prep`, which bundled the default versions.
- **One failed download ended `install rke2` or `offline-prep`.** Charts and tools are now tried three times. Pods that
  become ready in the last seconds of the five-minute check count as ready.

### Known problem
- **Air-gapped, `push` and `install rke2 push` fail on a host without Docker** ("install_packages.sh: No such file or
  directory"), since v2.0.0. Install Docker from the bundle first, in `ap-install/ap-utilities/images`:
  `sudo ./image_pull_push.sh docker -f "$(ls -t container_images_*.tar.gz | head -n 1)"`. The fix belongs in rke2-installer, and comes with its
  next release.

## v2.1.0 — 2026-12-13 — `upgrade dap` and `upgrade ddpc`

Spec 33 (chubtoad-automation).

### Added
- **`upgrade dap` and `upgrade ddpc`** upgrade a running DAP and its DDPC add-on. Like the two install commands they
  check, stage the bundle and write the command, and you run it. `upgrade dap verify` and `upgrade ddpc verify` then wait
  until DAP has settled and check it. Tested: DAP 2.1.1.0 → 2.1.1.3 and DDPC 4.3.0.0 → 4.4.0.0; other versions need
  `UPGRADE_UNTESTED_PATH=true`, and a downgrade is always refused. They don't upgrade DDPC endpoint clusters.
- **`upgrade dap` needs an API client with an orchestrator admin role.** The role is read before anything is changed. A
  client that only has a portal role is refused, with the role it needs.
- Settings: `DAP_CLIENT_ID`, `DAP_CLIENT_SECRET`, `UPGRADE_BACKUP_CONFIRMED`, `UPGRADE_BACKUP_MAX_AGE_HOURS`,
  `UPGRADE_UNTESTED_PATH`, `UPGRADE_VERIFY_TIMEOUT`, `DAP_UPGRADE_REQUIRED_DISK_GB`.

### Fixed
- **`install ap-bundle` and `install ddpc-bundle` could give you the old version's command.** With another version's
  bundle still unpacked in `ap-install/`, they said "already extracted" and kept it. Now they replace it.
- **`install ddpc-bundle` refused a healthy DAP** when a Job had failed once and then succeeded, because Kubernetes keeps
  the failed pod listed. Such a pod no longer counts.

- **A bundle that didn't unpack completely was used anyway,** because `unzip`'s error was ignored. Now the run stops.

### Changed
- `uninstall ap-bundle` and `uninstall ddpc-bundle` also remove what `upgrade` staged.
- `install ap-bundle` and `install ddpc-bundle` point to `upgrade dap` and `upgrade ddpc` when another version is installed.

## v2.0.0 — 2026-11-28 — DAP 2.1.1.3 and DDPC 4.4.0.0 on RKE2 1.36

Spec 30 (chubtoad-automation). **Major:** a plain install now builds Kubernetes 1.36 and DAP 2.1.1.3, the DDPC default
refuses a DAP 2.1.1.0 cluster, and re-runs and joins on clusters built by v1.3.0 or earlier take the version they run.

### Changed
- **RKE2 v1.36.6+rke2r1 by default, through rke2-installer v2.0.0** (D1). v1.34.5 left upstream support on 2026-10-27.
  ap-tools still passes `INSTALL_INGRESS=false`, and rke2-installer v2.0.0 then disables Traefik as well as
  ingress-nginx, so HAProxy stays DAP's only ingress. DAP 2.1.1.3 accepts Kubernetes 1.33 to 1.36.
- **DAP 2.1.1.3 and DDPC 4.4.0.0** (D2). `DDPC_REQUIRED_DAP_VERSION` is `2.1.1.3`, the DAP release DDPC 4.4.0.0
  ships with; set it to `any`, or another version, for a pairing Dell supports. Neither bundle adds a parameter or
  changes a resource gate, so the generated command blocks and ap-tools' 18 CPU / 34 GB / 850 GB gates are unchanged.
  The default `AP_BUNDLE_URL` and `DDPC_BUNDLE_URL` are Dell's published downloads (`FOLDER15269935M` and
  `FOLDER15248433M`); Dell's checksums for both match the copies every DAP run in spec 30 used. `dl.dell.com` refuses
  some user agents on the DAP path, and ap-tools already sends a browser one.
- **An unset `RKE2_VERSION` no longer breaks re-runs and joins on older clusters** (D3). ap-tools used to pass its own
  default every time, so after the default moved a re-run of `install rke2` on a 1.34.5 node stopped at "already
  running", and a join to a 1.34.5 cluster was refused. Now a version you set is always used; unset, a re-run passes
  the version running on the node, and `join` and air-gapped installs pass none, so rke2-installer takes the cluster's
  version or the bundle's. A fresh online install gets the new default.
- **The upgrade docs go one minor version at a time** (D4): v1.34.5 → v1.35.10 → v1.36.6. rke2-installer v2.0.0
  refuses `stable` when it's two minor versions ahead, and a multi-server move to 1.36 asks for a `rke2-traefik`
  line on each server first.
- **The manual install guide** moves to RKE2 1.36.6, DAP 2.1.1.3 and DDPC 4.4.0.0, and disables `rke2-traefik` (D5).
- **rke2-installer v2.1.0 and harbor-registry-installer v1.5.0** (Amendment A, Q19). v2.1.0 brings spec 31's add-on
  fixes: air-gapped `install monitoring` can pull its webhook image from `ghcr.io` (new nodes' `registries.yaml` mirror
  it) and its bundle holds the config-reloader and the Fluent Bit tag that runs; `install velero` with a custom
  `KUBELET_DATA`, Velero and monitoring upgrades on re-run, Fluent Bit under SELinux, single-node Cilium, and an
  air-gapped `upgrade rke2` that checks for `rke2-runtime` first. On a cluster without Longhorn
  (`INSTALL_LOCAL_PATH_PROVISIONER=true`), local-path makes `local` volumes and Velero backs their data up with its
  node-agent; before, a restore brought those PVCs back empty.
- **Add-on versions move to rke2-installer v2.1.0's** (D10, Q15): Velero v1.18.4 with velero-plugin-for-aws v1.14.4
  (were v1.18.0 and v1.14.0), kube-prometheus-stack 92.22.0 (was 84.5.0), fluent-bit chart 0.58.3 with Fluent Bit
  5.1.5 (were 0.57.3 and 5.0.4). A re-run of `install monitoring` or `install velero` upgrades an existing cluster.
- **`PROJECTS` drops `kiwigrid` and `bats`** (D11, Q16), which v2.1.0's monitoring list no longer has (Grafana is off
  in the cluster). The deploy-dell-ap skill's project list now matches `PROJECTS` (D12): it gains `jkroepke` and
  drops `ingress-nginx`.
- **README: air-gapped `install monitoring` on a cluster built by an older ap-tools** needs one re-run of
  `install rke2 -registry …` with `RKE2_RECONFIGURE=true` on each node first, for the `ghcr.io` mirror (D13, Q17).
- **DAP on local-path storage, single node only** (Amendment B, Q21, Q22). With `INSTALL_LOCAL_PATH_PROVISIONER=true`,
  `join` and `install rke2` with `CLUSTER_TYPE=multi-node` are refused before anything changes, and `install ap-bundle`
  refuses a cluster of more than one node whose default class is local-path (R4): a local-path volume stays on the
  node that made it, so a lost node took its pods' data with it, with no warning. The README's new "Local-path
  storage" section covers `PVC_DATA` on its own disk (local-path has no disk guard, R5), `uninstall rke2` removing a
  custom `PVC_DATA`, and Velero's file-system backup (D15).
- **README: restoring a DAP namespace with Velero.** A plain namespace restore of `dell-portal` came back without its
  data: DAP's cluster-wide sidecar webhook (`failurePolicy: Fail`) outlives the namespace and refuses the pods Velero
  creates. The new section gives a three-step restore, webhook first, which spec 30's DAP runs passed on local-path and
  on Longhorn (data back, the administrator's post-install password working). It also says how to free the two
  `dsp-secrets-service` pods a local-path restore can leave in `Init` (Velero's helper and `runAsNonRoot`).
- **README: on SELinux hosts, a local-path volume locks the old pod out during a rolling update** (spec 30, T2 on
  Rocky 10.3): the new pod relabels the folder, and the old one gets `Permission denied` until it stops.
- **`install monitoring` on a cluster without a `longhorn` class** puts Prometheus on the cluster's default class when
  `PROMETHEUS_STORAGE_CLASS` is unset (D14). It used to pass `longhorn` and get rke2-installer's "StorageClass
  'longhorn' not found" warning before the same fallback. A class you set is still passed as it is.
- **The README's sub-tool pin table and `inputs.env.example`** list the real pins (D8); they still named v1.3.x.
- **The air-gap bundle's notices** name Traefik (MIT), which RKE2 1.36's images carry (D7).

### Tests
- `tests/unit/rke2-version.bats`: what install and join pass for `RKE2_VERSION`, set or unset (D3).
- A2 checks there's no Traefik on 1.36 and nothing but HAProxy on host ports 80 and 443; A5's re-run over the last
  release keeps the running Kubernetes version (D6).

### Fixed
- **`install harbor` creates the `jkroepke` project, and no longer `ingress-nginx`** (spec 31). kube-prometheus-stack 84.5.0, ap-tools' pin, takes its webhook certgen from `ghcr.io/jkroepke`, so an air-gapped monitoring push into ap-tools' own Harbor failed on that image (`Failed to push image … Skipping`); the chart's pre-84 image lived in `ingress-nginx`, which nothing ap-tools pushes uses now. `PROJECTS` lists only the projects ap-tools pushes to. The README's project table is corrected to match.

## v1.3.0 — 2026-11-12 — Any complex password works everywhere

Spec 21 (chubtoad-automation). The DAP run uses a registry password with every symbol (spec 21, Q12).

### Fixed
- **The registry password reaches every sub-tool whole** (AP4). Each command was built as one string and run unquoted,
  so a space stopped `install rke2 … -registry`, `push`, `join`, `upgrade`, `install swfs -registry` and
  `install velero push`, and the sub-tool's error printed the rest of the password; spaces at either end were dropped;
  and a `*`, `?` or `[` that matched a file name became those names. The commands are arrays now, printed through
  `mask_secret`, and the two add-on pushes quote theirs. Every password that worked before sends the same arguments.
- **The command block for Dell's installer survives being pasted** (AP5). Its values were in double quotes, where an
  interactive bash still expands `!`: a registry password with `!` and a letter dropped that line with `event not
  found`, so Dell's `install-upgrade.sh` ran without `IMAGE_REG_PASSWORD`, and `!!` swapped in the previous command.
  The user wasn't escaped at all, so a Harbor robot account (`robot$ci`) lost its `$ci`. Every value of the DAP and
  DDPC blocks is now in single quotes, with `'` written `'\''`, and the printed copy masks that form too.
- **`inputs.env` takes any password, and a broken one stops the run** (AP6). Its documented `VAR="${VAR:-value}"` form
  let bash expand `$` and `` ` `` and change `"`, `\` and `}`, and an unmatched quote made bash stop reading the file
  with only a syntax message, so Harbor, SeaweedFS and the DNS console got `changeme` and every later setting its
  default. The example now writes secrets as `VAR=${VAR:-'value'}`, and ap-tools checks the file with `bash -n` first.
- **rke2's `bin` directory and join token follow `RKE2_DATA`** (AP9). With a custom data path, a re-run of
  `install rke2` warned "rke2-server is active but 'kubectl get nodes' is not responding yet" on a healthy cluster,
  and the closing outputs read the join token from rke2's default path. One helper gives the path now, and `upgrade`
  forwards `RKE2_DATA`, as `install` and `uninstall` already did.

### Changed
- **The pins move** (AP7): rke2-installer v1.4.0, seaweedfs-installer v1.4.0, harbor-registry-installer v1.4.0 and
  images-pull-push v1.2.0; technitium and install-packages stay. They bring:
  - any SeaweedFS and Harbor password, set exactly (a Harbor password its setup files can't carry goes through its API,
    which needs a lowercase letter, an uppercase letter and a digit), a changed one reaching Grafana, and a generated
    Harbor database password on a first install;
  - Velero's S3 keys stored exactly, or refused if Velero's credentials file can't carry them;
  - from spec 20: `uninstall rke2` with a custom `RKE2_DATA` stops the cluster, a SeaweedFS password with a space works
    whole, and `mini.options` is no longer readable by every local account.
- **Once, on the first run after the upgrade:** SeaweedFS recreates `seaweed-mini` if it's still on v1.3.0 or earlier
  (spec 20), so the Admin UI, Filer and S3 pause briefly; with monitoring on, Grafana's admin password is set to
  `SWFS_HARBOR_PASS` once; and a node whose stored registry password holds a `\` escape stops its next `-registry`
  re-run until `RKE2_RECONFIGURE=true` (spec 20).
- **A broken `inputs.env` that was silently half-read now stops the run,** with a message naming the file.
- **Air-gapped hosts** get all of this only from a bundle built by v1.3.0's `offline-prep`.

### Tests
- `tests/unit/passwords.bats`: every spec 21 test password through every registry mode's arguments, each sub-tool's
  arguments, the DAP command block pasted into an interactive bash (with `!` and `!!` shapes), `inputs.env`'s form
  and its `bash -n` check, and `RKE2_DATA`'s bin directory.
- `tests/unit/pins.bats`, `tests/contract/forwarding.bats`: the new pins and version.
- `tests/password-vectors.txt`, `tests/vectors.bash`, `tests/secret-lint.py`, `tests/unit/secret-lint.bats`: spec 21's
  shared test passwords and static check.

## v1.2.0 — 2026-11-11 — Harbor and SeaweedFS pins, a 730-day certificate, MetalLB's config retried

Spec 19 (chubtoad-automation). The DAP run was waived for this release by the owner (spec 19, Q7).

### Changed
- **Harbor's pin moves to v1.3.0 and SeaweedFS's to v1.3.0** (AP1). From Harbor: the server certificate is capped at
  730 days and its CA keeps ten years; a version change dumps the database first and then removes the old images; an
  admin password docker compose would change is refused. From SeaweedFS: a re-run no longer restarts Samba or NFS.
- **`DURATION_DAYS` defaults to 730** (AP1), not 3650. Apple devices reject a server certificate valid for more than
  825 days, which broke Harbor's web UI in Safari. An existing certificate is kept until it is renewed.
- **The README states Harbor's password rule for `SWFS_HARBOR_PASS`, and `uninstall harbor`'s confirmation says the
  database dumps go too** (AP3).

### Fixed
- **`install rke2` retries MetalLB's config** (AP2). Its validating webhook can still refuse for a moment after its pods
  are Ready, which stopped `install rke2` before Longhorn (seen once in CI). The apply is now retried up to 12 times,
  10 s apart (`METALLB_APPLY_TRIES`, `METALLB_APPLY_WAIT`), and then stops with the last error.
- **Holding Harbor below v1.2.0** (`HARBOR_INSTALLER_REF`) with the new default would make a 2-year CA, because those
  releases make the CA for `DURATION_DAYS` too. Set `DURATION_DAYS=3650` there. The default pin isn't affected.
- `inputs.env.example`'s sub-tool block lists the current pins, and the manual install guide fetches Harbor v1.3.0.

### Tests
- `tests/unit/pins.bats`: the new pins and the 730 default. `tests/unit/metallb.bats`: the retry.

## v1.1.1 — 2026-11-09 — Air-gapped runs say when the archive is missing

### Fixed
- **An extracted bundle with no `ap-offline.tar.gz` beside `ap-tools` stops with a clear error** (spec 15, F5). The
  archive is what makes a run air-gapped. Without it, `install` went online without a word and failed on its first
  download (`apt-get update`: "no longer has a Release file"). Now `install`, `join`, `push` and `upgrade` stop when
  `ap-install/` holds an extracted bundle (`subtool-pins.txt`, which only `offline-prep` writes) and the archive isn't
  there, and say to put it back.

- **A plain-HTTP app behind ap-tools' HAProxy got no reply** (spec 16, F4). ap-tools sets `ssl-passthrough: "true"` for every
  Ingress, which Dell Automation Platform needs, and which stays. The controller then gives every Ingress a TCP backend, so
  plain HTTP can't be served. The README now shows the opt-out for such an app: `haproxy.org/ssl-passthrough: "false"` on
  its own Ingress, which leaves DAP's alone.
- **Every written offer in the bundle names the same contact.** `offline-prep` passes `LICENSE_OFFER_CONTACT` to rke2's,
  SeaweedFS's, Harbor's and its own images-pull-push `save`, as it already did for Technitium's. The bundle's notice points at their
  own `LICENSES/`, which list the OS packages they carry.

### Changed
- **Sub-tool pins move to spec 15's releases**, which carry air-gapped Docker on Rocky 10 and Leap 16 (F1, F7):
  rke2 `v1.3.1` (`iptables` and `br_netfilter` in its bundle), Harbor `v1.1.2`, SeaweedFS `v1.2.1`, images-pull-push `v1.1.2` and
  install-packages `v1.1.3`. ap-tools exports the last
  two to every sub-tool, so they reach rke2's and SeaweedFS's bundles too.

### Added
- `AP_FORCE_ONLINE` (default `false`): `true` runs online anyway, for an online host where `ap-install/` is left over
  from an `offline-prep` there.

### Docs
- The README's air-gapped workflow says to keep the archive beside `ap-tools`, and names `RKE2_SELINUX_FALLBACK=permissive`
  for SLES and openSUSE with SELinux enforcing.

### Tests
- `tests/unit/bundle-without-archive.bats`: which commands stop, and what goes on.
- A2: plain HTTP reaches the app through an Ingress with the opt-out, and an Ingress without it gets a TCP backend, as
  DAP's do.
- `tests/contract/forwarding.bats`: the three saves get the offer contact.

## v1.1.0 — 2026-11-08 — Every sub-tool comes from a release

The first release with `SCRIPT_VERSION`. `v1.0.0` was a baseline release.

### Changed
- **`ap-tools` downloads each sub-tool from the release it pins, instead of `main`** (spec 13). So a merge in a
  sub-tool reaches `ap-tools` users only with a new `ap-tools` release. This release pins:

  | Sub-tool | Release |
  |---|---|
  | `rke2-installer` | `v1.3.0` |
  | `harbor-registry-installer` | `v1.1.1` |
  | `seaweedfs-installer` | `v1.2.0` |
  | `technitium-dns-installer` | `v1.3.0` |
  | `images-pull-push` | `v1.1.1` |
  | `install-packages` | `v1.1.2` |

- **The cache:** a copy from the same tag or commit is reused. A branch is downloaded again on every online run, so a
  fix on a branch now reaches a host that already holds a copy. A copy from `main`, from before this release, is
  replaced once by its pinned release.
- **`IMAGE_PULL_PUSH_REF` and `INSTALL_PACKAGES_REF` reach every installer `ap-tools` runs,** so one set of pins covers
  the whole chain. Harbor run through `ap-tools`, and `image_pull_push.sh` run by `ap-tools` or rke2, move to
  `install-packages` `v1.1.2`, which only adds apt's reason when an install fails.
- **An `inputs.env` from before this release** that sets a `*_feature_branch` to `main` keeps that sub-tool on `main`,
  unpinned. Remove the line. The log says "follows branch 'main'", and `version` shows it.
- **Air-gapped, the copies in `ap-offline.tar.gz` are used, and nothing is downloaded,** even when a pin differs from
  the bundle's.
- `install ap-bundle` copies its `image_pull_push.sh` into rke2's folder with rke2's ref record, so rke2 keeps that
  copy instead of fetching its own.
- The manual install guide downloads Harbor's installer from its `v1.1.1` release, as `ap-tools` does, not `main`.

### Added
- **`RKE2_INSTALLER_REF`, `HARBOR_INSTALLER_REF`, `SWFS_INSTALLER_REF`, `DNS_INSTALLER_REF`, `IMAGE_PULL_PUSH_REF`,
  `INSTALL_PACKAGES_REF`:** a tag, branch or commit for each sub-tool. The `*_feature_branch` settings still work and win
  over the pin. A `*_REF` wins over both.
- **`./ap-tools version`** prints this version, the six pins, and the releases an extracted bundle holds. It changes
  nothing and needs no root.
- **`offline-prep` records the pins** in `ap-install/subtool-pins.txt`, and an air-gapped run prints them.

### Tests
- `tests/unit/pins.bats`: the pins, the override order, the export, the URL form, the cache rules, both air-gapped cases,
  a failed download, the pins file, `version`, and rke2's ref record.
- `tests/contract/forwarding.bats`: the helper pins reach Harbor's environment, every pin is a release tag, and the
  `*_feature_branch` check now tests that each one still chooses what's fetched.

## 2026-10-23 — Service names no longer double up on hosts named after a service (GitHub #8)

### Fixed
- On a host already named after a service, the default name repeated it: `HOST_FQDN=registry.lab.edge` gave
  `HARBOR_COMMON_NAME=registry.registry.lab.edge`. The registry and SeaweedFS (`admin`/`master`/`filer`/`s3`)
  defaults now use `HOST_FQDN` itself in that case. Names you set are unchanged, and an existing Harbor or
  SeaweedFS install keeps the name it was built with (a re-run prints a note instead of renaming it).

### Added
- `install rke2` (single-node), `install harbor` and `install swfs` print the service names they will use and warn,
  without stopping, about names that repeat their first label, a host named `portal`/`orchestrator` (suggesting
  `HOST_FQDN=<domain>`), and names that don't resolve yet. Before, a wrong DAP name surfaced only at
  `install ap-bundle`, after RKE2 was installed.
- README "Naming Conventions" (per-host, flat, multi-node and custom layouts); corrected the `HOST_FQDN` default
  description.

## 2026-10-23 — SeaweedFS images follow the installer's pins; Harbor on the DAP host documented

### Fixed
- `SWFS_IMAGE` / `CADDY_IMAGE` defaulted to `:latest` and were forwarded to `install-seaweedfs`, overriding its
  pinned images (`chrislusf/seaweedfs:4.30`, `caddy:2.11.3`). `offline-prep` does not forward them, so the air-gap
  bundle held the pinned images while the air-gapped `install swfs` asked for `:latest`. Both now default to empty,
  so every path uses the installer's pins. Setting either still overrides; set it identically for `offline-prep`
  and the air-gapped install.

### Added
- Manual install guide: **Step 1A — (Optional) Run Harbor on this host** (install it after Step 1 and before
  RKE2, on port 8443), with what changes later. Step 4.1 is still needed (Harbor's CA plus an RKE2 restart, or
  pulls fail with `ImagePullBackOff`), 4.2 is skipped (the Harbor installer already set up Docker), and the
  Appendix A clean-up keeps Docker. Sizing note: 20 vCPU / 44 GB.
- README "Co-location Constraints": the tested Harbor-before-RKE2 layout and why it is safe.

### Removed
- `controller.hostNetwork: true` from the HAProxy values (ap-tools and manual guide Step 3.3). Chart 1.49.0 never
  read it (its key is `controller.daemonset.useHostNetwork`, default false), so the rendered manifests are
  identical and HAProxy keeps running on the pod network behind the MetalLB `LoadBalancer`. Applied to a live
  3-node cluster with `helm upgrade`: same manifest, no pod restarts. Do not turn real host networking on while
  Harbor shares the host: HAProxy would then bind 8443.

## 2026-10-23 — CoreDNS: correct the guide, add optional `COREDNS_HOSTS` (split-horizon)

### Fixed
- Manual install guide, step 2.2: the CoreDNS override was described as making CoreDNS "forward cluster-external names
  to the host's DNS servers" (RKE2 already does that). Its real purpose is renaming the Service to `kube-dns`, which
  DAP's nginx gateways hard-code as their resolver. The guide now writes only that override. The previous copy of the
  full `servers:` list replaced RKE2's defaults wholesale and dropped DNS over TCP.

### Added
- `COREDNS_HOSTS="<fqdn>=<ip>[,...]"`, forwarded to `rke2_installer.sh` on `install rke2` (requires the matching
  rke2-installer change). It pins names in-cluster for split-horizon DNS: LAN DNS can send browsers to a
  TLS-terminating reverse proxy for `portal.`/`orchestrator.` while DAP's services keep reaching the ingress VIP. They
  must, because `fusion-mgmtworker` fetches its service token from the portal FQDN and trusts only DAP's CA; through
  the proxy every plugin call fails with `403` (`auth context is nil`). Documented in the README, `inputs.env.example`,
  the guide's optional block and a new troubleshooting row.
- Validated on a live 3-node DAP 2.1.1.0 cluster: pods resolve both names to the VIP while LAN clients get the proxy,
  the service-token TLS call verifies, and a real `check_drift` execution (edge plugin → compute API) succeeds.

## 2026-10-21 — Docs: manual install guide for DAP + DDPC on Ubuntu 24.04 (docs/dap-manual-install)

Documentation only; no script change.

Tested end to end by hand on a fresh Ubuntu 24.04 VM (DAP 2.1.1.0 + DDPC 4.3.0.0 deployed). Fixes from that run:
an explicit test push into the registry project before the DAP install, a "clean up before re-running" note
(the installer resumes from its `checkpoint-data` ConfigMap), a troubleshooting row for the image loader's
`exit status 125`, `longhornctl --kubeconfig` with its expected output, and `screen` clean-up.

### Added
- New top-level `docs/` folder for human step-by-step guides, with an index (`docs/README.md`) listing the
  planned guides (Harbor, air-gapped, RHEL/SLES, multi-node).
- `docs/dap-install/ubuntu-dap-ddpc-manual-install.md`: installing RKE2 `v1.34.5+rke2r1`, MetalLB 0.15.3,
  HAProxy ingress 1.49.0/3.2.6, Longhorn 1.11.1, DAP 2.1.1.0 and DDPC 4.3.0.0 by hand on one connected
  Ubuntu 24.04 host. It mirrors `install rke2` + `install ap-bundle` + `install ddpc-bundle` (single-node):
  requirements checklist, host preparation, RKE2 config, the three charts, registry trust + Docker, both Dell
  installers (with SHA-384 signature verification of the bundles), verification, troubleshooting, uninstall,
  and a map from each step to the ap-tools function it replaces.
- README: a "Manual Installation Guides" section and a pointer from the Quick Start; AGENTS.md notes that
  `docs/` is for humans.

## 2026-10-10 — Docs: Single Sign-On (OIDC) guidelines (docs/oidc-sso)

Documentation only; no script change. Written from wiring a DAP 2.1.1.0 portal to an external Authentik IdP.

### Added
- README "Single Sign-On (OIDC)". The setup is generic, with Authentik as the worked example:
  - IdP client settings: a confidential client, a **UUID client ID** (DAP's schema expects one), the strict
    redirect URI `…/auth/realms/<tenant-id>/broker/oidc/endpoint`, and a groups scope.
  - The portal OIDC Connect dialog and claim-to-role mappers.
  - Network and CA requirements, plus the reverse-proxy `Host`-header requirement.
  - A troubleshooting table keyed on the Keycloak broker log. It includes the Authentik 2026.8 empty
    grant-type list, which fails every login with "The request is otherwise malformed".
- The OIDC test step verifies the federated user with plain REST calls (`/rest/v1/oidc/token` +
  `/rest/v1/iam/users`) instead of an internal CLI.

## 2026-10-10 — Docs: node hard-down troubleshooting for DAP 2.1.1.0 (docs/node-down-dap-2110)

Documentation only; no script change. From the first 3-node DAP 2.1.1.0 + DDPC node-failure test.

### Added
- README "Node hard-down: stuck pods and portal login (DAP 2.1.1.0)" and skill troubleshooting #20. When a
  node is confirmed powered off, `kubectl taint node <n> node.kubernetes.io/out-of-service=nodeshutdown:NoExecute`
  clears the volume-less StatefulSet pods (`dsp-iam-login-svc`, `hzp-eoproxy-svc`) stuck `Terminating`.
  Remove the taint once the node is back.
- The DAP 2.1.1.0 defect where portal login fails whenever `postgresql-postgresql-0` is not the Postgres
  primary (pgpool relays `in_hot_standby` from node 0; Keycloak needs a primary), with the manual
  re-promotion procedure.

### Changed
- The README and `topology.md` now say that Longhorn `nodeDownPodDeletionPolicy: delete-statefulset-pod` only
  covers pods with Longhorn volumes. `topology.md` no longer promises "no manual steps after a node fails".

## 2026-09-11 — `install dns-server`: Technitium DNS Server as an ap-tools component (feature/dns-server)

Adds the sibling [technitium-dns-installer](https://github.com/Chubtoad5/technitium-dns-installer) as a
first-class component, so a site with no DNS can get the records DAP requires from ap-tools itself, online
or air-gapped. The installer is consumed through its documented contract (`install` / `save` / `uninstall`,
env-driven, sentinel-detected offline mode); nothing in it changed.

### Added
- **`install dns-server`.** Installs a bare-metal Technitium DNS Server on the current host via
  `technitium_dns_installer.sh` (fetched from `dns_feature_branch`, default `main`; in air-gapped mode
  extracted from the bundled `technitium-save.tar.gz`, whose top-level sentinel makes the installer pick its
  offline path by itself). Pre-flight: refuses a host where `rke2-server`/`rke2-agent` is active unless
  `DNS_ALLOW_COLOCATION=true` (Technitium takes over `:53` and the host resolver, which breaks in-cluster DNS
  for the lab names and collides with systemd-resolved's stub); fails when anything other than
  systemd-resolved/Technitium already holds port 53; warns on the default `changeme` password; validates
  `DNS_ZONE` and a user-supplied `DNS_ZONES_TEMPLATE`. `-registry`, `push` and `-tls-san` are rejected (no
  images, no cluster role). Records `DNS_SERVER_INSTALLED` / `DNS_WEB_PORT` / `DNS_ZONES_FILE` in
  `/var/lib/ap-tools/state.env` and prints the console URL, the seeded records and the
  `config static-ip … -dns <ip>` next step.
- **Record seeding.** ap-tools writes the installer's zone template (`ap-install/ap-utilities/dns/zones.txt`)
  from `DNS_ZONE` (default `BASE_DOMAIN`), `DNS_DAP_FQDN` (default `HOST_FQDN`) + `DNS_DAP_IP` (the four
  `portal.` / `orchestrator.` / `mtls-orchestrator.` / `mtls-recovery-orchestrator.` names and the bare host
  name), `DNS_DAP_NODE_IPS` (multi-node: the bare cluster/`-tls-san` name round-robins over the node IPs),
  `DNS_REGISTRY_IP` (`HARBOR_COMMON_NAME`), `DNS_SWFS_IP` (the four `SWFS_*_FQDN` names), `DNS_FDO_RV_IP`
  (`rv.dell.fdo`) and `DNS_EXTRA_RECORDS` (`name=ip,…`). Every seeded name must sit under `DNS_ZONE` (clear
  error otherwise); IPs are validated; duplicates are collapsed. The template is regenerated on every run and
  the installer converges each name's A-record set to it, so a changed IP replaces the stale record.
  `DNS_ZONES_TEMPLATE=<file>` replaces the generated template with your own.
- **Pass-through configuration** (`DNS_`-prefixed where the installer's name is generic): `DNS_ADMIN_PASSWORD`
  (defaults to `SWFS_HARBOR_PASS`), `DNS_ADMIN_CURRENT_PASSWORD`, `DNS_WEB_PORT`, `DNS_ENABLE_HTTPS` /
  `DNS_HTTPS_PORT`, `DNS_FORWARDERS` / `DNS_FORWARDER_PROTOCOL`, `DNS_ENABLE_DNSSEC` / `DNSSEC_ALGORITHM` /
  `DNSSEC_CURVE`, `DNS_RECORD_TTL`, `DNS_DISABLE_SYSTEMD_RESOLVED`, `DNS_ENABLE_DHCP` + the `DHCP_*` set
  (forwarded as-is, not exercised by ap-tools' own tests), `DNS_REMOVE_DOTNET`. The password is passed as a
  quoted prefix assignment and never printed.
- **`uninstall dns-server [--purge-cache]`.** Destructive (`yes-destroy` / `AP_ASSUME_YES=true`); delegates to
  `technitium_dns_installer.sh uninstall`, forwarding only user-set `PURGE_DATA` (shared with Harbor) and
  `DNS_REMOVE_DOTNET` so the installer's own recorded state governs the resolver/firewall restore. A no-op on
  a never-installed host. Clears the `DNS_*` state keys.
- **`offline-prep` bundles Technitium.** New `download_dns_server` runs `technitium_dns_installer.sh save`
  (DNS package + ASP.NET Core runtime + `libicu` via install-packages + the installer, ~66 MB) into
  `ap-utilities/dns/`, unconditionally like Harbor/SeaweedFS. The bundle is OS-family/arch specific like the
  rest of the archive.
- **Licensing.** The archive's `LICENSES/THIRD_PARTY_NOTICES.txt` and `WRITTEN_OFFER.txt` now cover Technitium
  DNS Server (**GPL-3.0**, redistributed in binary form), plus the .NET runtime (MIT) and libicu; `NOTICE` and
  the README credits list them.
- **Docs / agents.** README (Quick Start "No DNS server?" pointer, CLI tables, valid combinations, a
  `DNS Server (Technitium)` variable section, usage examples for single- and multi-node, a DNS host sizing
  table, DNS Records + Co-location notes, references/credits), `inputs.env.example`, `AGENTS.md`, the bundled
  `deploy-dell-ap` skill (phase table, hard prerequisites, Phase C step 0, intake §3, `reference/commands.md`,
  `reference/dns-and-certs.md` "Option B", `reference/prerequisites.md`, `dap-deploy-template.env`) and the
  Devin playbook.

### Changed
- `create_working_dir` adds `ap-utilities/dns`; `usage` / `display` text, the install/uninstall type
  validators and the main-flow component switch list `dns-server`; `firewalld_selinux_preflight` has a
  `dns-server` case; `dns_feature_branch` joins the sub-installer branch overrides.

### Validation (2026-09-11, fresh Ubuntu 24.04 clones of template 119: `dns-smk1` .214 online, `dns-smk2` .215 air-gap;
runbook `chubtoad-automation/runbook/2026-09-11-dns-server-component.md`)
- Generator unit test (6 cases incl. dedupe, apex + round-robin, the three error paths); `bash -n` + shellcheck clean.
- Negatives on .214: `push`/`-registry`/`-tls-san` combos → exit 1; uninstall on a clean host → exit 0 no-op; a
  dummy active `rke2-server.service` → exit 1 with the co-location message and nothing installed; a python
  process bound to `:53` → exit 1 naming it.
- Seeded online install (`DNS_DAP_IP`, `DNS_REGISTRY_IP`, `DNS_SWFS_IP`, `DNS_FDO_RV_IP`, forwarders, extras incl.
  a wildcard): exit 0 in ~1.5 min; zones `dev.test` + `dell.fdo`, 13 A records; every name answered from the new
  server with the exact input IP (`dig`), public names forwarded; resolver commandeered; console login only with the
  new password; state keys recorded; 0 password occurrences in any log/template/state file.
- Re-run with identical inputs → exit 0, all records `(exists)`; `DNS_DAP_IP` changed + `DNS_DAP_NODE_IPS` of two IPs →
  the four DAP names replaced (stale A removed), bare name round-robins over both; password rotation via
  `DNS_ADMIN_CURRENT_PASSWORD` works (old password rejected afterwards).
- `uninstall dns-server`: exit 0, server/unit/user gone, `/etc/dns` + `/opt/dotnet` kept, `DNS_*` state keys cleared,
  second run a no-op; `PURGE_DATA=true DNS_REMOVE_DOTNET=true` removes `/etc/dns`, `/opt/dotnet`, `/usr/bin/dotnet`.
  A reinstall after a keep-data uninstall must reuse the stored password (documented).
- Pass-throughs: `DNS_ZONES_TEMPLATE` (user file wins, seeding inputs ignored with a NOTE), `DNS_WEB_PORT=8053`,
  `DNS_ENABLE_HTTPS=true` + `DNS_HTTPS_PORT` — see the runbook.
- Found + fixed in the sibling repo (technitium-dns-installer v1.2.1, branch `fix/uninstall-resolved-stub-restore`,
  owner review): after online re-runs upstream `install.sh` overwrites its resolv.conf backup, so `uninstall`
  pinned public nameservers on a systemd-resolved host; it now re-links the resolved stub. Air-gap installs are
  unaffected. Merge that fix before this feature (ap-tools fetches technitium from `main`).
- Air-gap (.215): `offline-prep` (8.5 GB archive incl. the 68 MB Technitium bundle; `LICENSES/` names Technitium), then
  with the default route removed and the tree re-extracted from the archive alone: `install dns-server` took the
  installer's offline path (`Air-gap bundle detected`, libicu from the offline package set, no downloads), all seeded
  names answered from the host, login ok; purge uninstall restored the stub resolver and cleared the state keys.
- dep-validator: SAFE TO MERGE, no blockers; its four non-blocking points were fixed before this entry (bare `*.label`
  extras accepted and documented correctly, relative `DNS_ZONES_TEMPLATE` made absolute in the preflight, glob-safe
  list splitting, `pipefail`-safe outputs). Note: `offline-prep` now also needs `download.technitium.com` and `dot.net`
  reachable, since the DNS bundle is always included.

## 2026-09-10 — `install ddpc-bundle`: Dell Distributed Private Cloud add-on staging (feature/ddpc-bundle)

Adds a stage-then-run flow for Dell's **Distributed Private Cloud (DDPC) 4.3.0.0** add-on, which installs
*into* a running DAP 2.1.1.0 orchestrator (same cluster, same namespace). It mirrors `install ap-bundle`:
ap-tools pre-checks, downloads and extracts, then hands the operator a ready-to-run
`ddpc-install-upgrade-cmd.txt`; it never runs Dell's installer itself.

### Added
- **`install ddpc-bundle [-registry <host:port> <user> <pass>]`.** Pre-flight, all before the ~6 GB
  download: Kubernetes API answers and every node is `Ready`; the `native-edge-orchestrator` and
  `dap-portal` helm releases are `deployed`; the orchestrator app version equals
  `DDPC_REQUIRED_DAP_VERSION` (default `2.1.1.0`, exact match, `any` disables); no pod in
  `kube-system` / portal / orchestrator namespaces is outside `Running`/`Completed`; `ORCHESTRATOR_FQDN`
  is a host the orchestrator ingress actually serves (it becomes DDPC's `DAPO_HOST`); an existing DDPC
  release is reported (re-runs are safe), leftover eo-chart NE-service pods are refused; the registry
  answers on `/v2/` (credentials verified with `-registry`, CA trust verified without); the cluster has
  `DDPC_REQUIRED_CPU_HEADROOM` / `DDPC_REQUIRED_MEM_HEADROOM_GB` of **unrequested** capacity and
  `DDPC_REQUIRED_DISK_GB` free under `ap-install/`; NTP state is reported. Dell's own DDPC installer has
  no resource gate, and a node that passed the DAP gate can still be fully committed by DAP, hence the
  headroom model.
- **`-registry` is optional for DDPC.** Given, ap-tools reuses the ap-bundle CA-trust/docker path and
  emits explicit credentials (DDPC creates its own `distpvtcloud-docker-secret`). Omitted, ap-tools
  decodes the orchestrator's `docker-secret` for the registry URL and emits a credential-free command so
  Dell's installer reuses that secret. A mismatch between the two registries is warned about.
- **Every parameter of DDPC's `install-upgrade.sh` is exposed:** `DDPC_BUNDLE_URL`,
  `DDPC_SKIP_IMAGES_LOADER` (defaults to `SKIP_IMAGES_LOADER`), `DDPC_IMAGE_LOADER_PARALLEL_JOBS`,
  `DDPC_IMAGE_LOADER_MAX_RETRIES` and `DDPC_LOG_LEVEL` (env-only in Dell's script, emitted as an `env`
  prefix), `DDPC_INSTALL_TYPE`, `DDPC_INSTALL_TIMEOUT`; `DAPO_HOST`/`NAMESPACE` come from
  `ORCHESTRATOR_FQDN`/`ORCHESTRATOR_NAMESPACE`. Plus `DOWNLOAD_DDPC_BUNDLE` for `offline-prep` and the
  three pre-flight gates above. All `${VAR:-default}` and in `inputs.env.example`.
- **`uninstall ddpc-bundle [--purge-cache]`** — staging only (the `ddpc-bundle/` tree, the cmd file and
  the `DDPC_*` state keys; the zip is kept), plus the registry CA / `certs.d` entry **only when**
  `install ddpc-bundle -registry` targeted a registry other than DAP's own (recorded under
  `DDPC_REG_*` state keys; the ap-bundle `AP_REG_*` keys stay authoritative for DAP's registry). It
  prints Dell's in-cluster removal (`helm uninstall dell-distributed-private-cloud` + configmap/secret
  cleanup) and deliberately does not run it.
- **Idempotent re-runs:** an already-downloaded zip, an already-extracted tree, an unchanged registry
  CA and a running docker are all skipped; only the command file is regenerated. Running the generated
  command twice is safe too — Dell's installer skips a same-version install, retries a failed one and
  records a `distpvtcloud-image-push-status` configmap so the image push is not repeated.
- Skill package: SKILL.md phase 7 + add-on section, intake 4c, `reference/commands.md`,
  `prerequisites.md`, `troubleshooting.md` #18/#19, `registry.md` (DDPC images + authenticate before
  judging a Harbor project missing), `dap-deploy-template.env`, and a read-only **`preflight.sh --ddpc`**
  mode that runs the same in-cluster readiness checks. `AGENTS.md` and the Devin playbook mirror it.

### Changed
- The DAP and DDPC bundle fetch/extract now share `download_dell_bundle` (browser UA on `dl.dell.com`,
  `.partial` + resume, explicit air-gap error when the zip is absent) and `extract_dell_bundle` (signed
  outer zip → inner bundle zip). `install ap-bundle` behaviour is unchanged apart from generalised
  wording. The NTP check moved to a shared `ntp_preflight_check`.
- The generated command blocks (ap-bundle **and** ddpc-bundle) now escape `"`, `$`, `\` and backtick in
  the emitted registry password; such a password previously produced an unparsable block. `mask_secret`
  matches the password literally (quoted pattern) in both its raw and escaped form, so passwords with
  shell or glob characters are masked on stdout too.
- `inputs.env.example` had a stale 2.0.0.0 `AP_BUNDLE_URL` example; it now shows the 2.1.1.0 default.

### Validation (2026-09-10, single-node test host, Ubuntu 24.04, DAP 2.1.1.0, Harbor registry)
- **Manual DDPC install** with the exact parameters the tool generates: exit 0 in **9m00s** (checksum ~50 s,
  docker load ~2.5 min, 19 pushes ~50 s, helm ~4.5 min). 10 deployments `1/1`, all jobs complete, 0 PVCs,
  DAP untouched; node disk +23 GB; a same-version re-run exits 0 in 0.3 s.
- **Tool on the live host:** `install ddpc-bundle -registry …` (existing release noted, no restarts,
  no re-extraction), the generated block (skip), reuse mode without `-registry` (credential-free block,
  skip), `uninstall ddpc-bundle` (staging only, release untouched, second run a no-op), re-stage, and four
  negative pre-checks (wrong DAP version, unresolvable registry, bad password, orchestrator FQDN not served)
  — all as designed.
- **Fresh end-to-end** on a re-cloned VM: `install rke2` → `install ap-bundle` → DAP install →
  `install ddpc-bundle -registry …` (2.5 min) → generated DDPC install (**6m49s**, loader on) → verify →
  idempotent re-run → reuse mode → negatives → uninstall/re-stage; 0 unhealthy pods at the end.
- dep-validator: **SAFE TO MERGE** (no sub-installer contract drift; `install ap-bundle` behaviour-preserving).
  It caught the masking regression fixed above.

## 2026-09-09 — Static-analysis pass: shellcheck clean, plus one latent uninstall bug

`ap-tools` is now clean under `shellcheck -S warning` (was 10 findings). Mostly hygiene, but one
finding turned out to be a real defect.

### Fixed
- **`uninstall ap-bundle` could leave the registry CA in the system trust store.** `AP_REG_FQDN` is
  recorded early (during registry/docker setup) while `AP_REG_CA_PATH` is only recorded after the
  bundle download — so an `install ap-bundle` that failed during that download left state holding the
  FQDN but no CA path. `uninstall ap-bundle` read the recorded FQDN into a variable, **never used it**,
  and instead required the operator to re-pass `-registry` before it would look for the CA. It now
  prefers the recorded FQDN and falls back to the `-registry` argument. Same class of bug the
  `/opt/harbor/.install-env` work fixed in `install_harbor.sh`; this instance was missed.
  The `certs.d` derivation is now guarded so it can only be built from a non-empty `REGISTRY_INFO` —
  an empty value would have produced the bare `/etc/docker/certs.d/` directory, which the existing
  `-d` test would have accepted and removed wholesale.
- **`runtime_outputs` no longer prints an empty join token.** `local join_token=$(cat …)` masked the
  read's exit status behind `local`'s own; declaring and assigning separately restores `errexit`, so an
  unreadable `node-token` fails the run instead of silently emitting a blank token.
- Two single-iteration `for` loops over a quoted path (the air-gap SeaweedFS and Harbor archive
  extractions) replaced with direct `tar` calls — the same shape as the quoted-glob air-gap bug fixed
  in `seaweedfs-installer`, though here the paths are literal so behaviour is unchanged.
- Quoting fixes with no behavioural change: `$(basename …)` in the support-log-collector download, and
  the right-hand side of `[[ $ORCHESTRATOR_FQDN == "$MGMT_IP" ]]` (unquoted, it was glob-matched).

## 2026-09-09 — DAP 2.1.1.0 support: resource requirements, bundle default, image-loader threads

Validated end-to-end against a live DAP **2.1.1.0** single-node install. No change was needed to make
2.1.1.0 work — all parameters `ap-tools` emits are still valid — but its resource requirements and one
new tunable are now reflected here.

### Changed
- **`AP_BUNDLE_URL` now defaults to DAP 2.1.1.0** (was 2.0.0.0). The `dl.dell.com` `FOLDER…` path
  changes with every release, so overriding this means replacing the whole URL, not just the version.
- **Resource requirements raised for DAP 2.1.1.0** — single-node is now **18 vCPU / 36 GB / 1 TB**:
  - `ap-tools` cluster gate (measured against **allocatable** capacity during `install ap-bundle`):
    `REQUIRED_CPU` 16 → **18**, `REQUIRED_MEM_GB` 32 → **34**, `REQUIRED_STORAGE_GB` 500 → **850**.
  - `skills/deploy-dell-ap/scripts/preflight.sh` (measured on the bare host): `MIN_CPU` 16 → **18**,
    `MIN_RAM_GB` 34 → **36**, `MIN_DISK_GB` 500 → **850**.
  - The memory pair stays 2 GB apart on purpose: RKE2 and the OS reserve ~2 GB, so a host
    **provisioned** with 36 GB reports ~34 GB **allocatable**. Provision 36, the gate checks 34.
  - **The storage change is the important one.** DAP 2.1.1.0's own `pre_install_check` enforces
    `REQUIRED_DISK_SPACE=850Gi` against each node's allocatable *ephemeral-storage*. At the old 500 GB
    floor a host passed both of our checks and then failed Dell's partway through the install.
    Allocatable sits below the raw filesystem size, so **1 TB is the safe provisioning target** —
    exactly 850 GB will not reliably pass.

### Added
- **`IMAGE_LOADER_THREAD_COUNT`** (default `5`, Dell's own default; maximum 20) — parallel image-push
  threads, now passed through to `install-upgrade.sh`. The image push dominates install time
  (~35 of 56 minutes in the validated run), so this is the most direct lever on total duration. Values
  outside 1–20 are rejected by Dell's installer, which already validates the range.
  **Not new in 2.1.1.0** — DAP 2.0.0.0 accepts it too; `ap-tools` simply never passed it. Pinning
  `AP_BUNDLE_URL` back to 2.0.0.0 therefore stays safe.

### Documentation
- The bundled `skills/deploy-dell-ap/` package and the `devin/` playbook were swept to the same figures,
  so the skill no longer tells an operator to size a host that its own `preflight.sh` rejects:
  `reference/prerequisites.md`, `SKILL.md`, `intake.md`, `reference/troubleshooting.md`,
  `dap-deploy-template.env` and `devin/deploy-dell-ap.devin.md`.
- **Multi-node storage:** `ap-tools` sums allocatable capacity across the cluster, but Dell applies the
  850 GB ephemeral-storage requirement **per node** — so the per-node disk figure is now 850 GB+
  everywhere. A 3-node cluster of 500 GB nodes passes our gate and fails Dell's. Multi-node CPU/RAM
  figures are unchanged: they predate 2.1.1.0 and have not been re-validated against it.

## 2026-09-09 — Idempotence release (feature/idempotence-phase2)

`ap-tools` gains the three capabilities it was missing — **uninstall**, **host-config
helpers**, and an **inputs file** — on top of a suite-wide idempotence pass. Installs are now
re-runnable, every user-facing variable is overridable at runtime, and `ap-tools` owns its
add-on container images end-to-end for air-gap.

### Added
- **`uninstall <component> [--purge-cache]`** — mirrors `install` for `rke2`, `harbor`,
  `swfs`, `velero`, `monitoring` and `ap-bundle`. Each flow reverts **only** what ap-tools and
  its sub-installers changed, driven by recorded state in `/var/lib/ap-tools/state.env`
  (mode 0600: prior multipathd/iscsid enablement, whether docker and `/etc/multipath.conf`
  pre-existed, and what ap-tools itself installed — helm, k9s, longhornctl, the registry CA,
  the sysctl file, NTP config). Sub-installers keep their own state files for the same
  purpose; only explicitly-set environment values are forwarded, so each tool's recorded state
  stays authoritative.
  Destructive targets (`rke2`, `harbor`, `swfs`) require typing `yes-destroy`; set
  `AP_ASSUME_YES=true` for automation. `--purge-cache` additionally deletes the ~20 GB
  `$PWD/ap-install` working cache.
  Note: `uninstall ap-bundle` removes the DAP **staging** (registry CA, `certs.d` entry,
  extracted `bundle/` tree, `ap-install-upgrade-cmd.txt`) — DAP itself runs in the cluster and
  goes away with `uninstall rke2` or Dell's own procedure.
- **`config hostname <fqdn>`** — sets the hostname via `hostnamectl` and reconciles a
  marker-tagged `/etc/hosts` entry (the `127.0.1.1` line on Debian-family;
  `<MGMT_IP> <fqdn> <short>` on Rocky/RHEL/Leap). Validates the FQDN and **refuses to run
  while an RKE2 service is active**.
- **`config static-ip …`** — **generate-and-validate by default**: it prints exactly what
  would be applied (netplan YAML on Ubuntu/Debian, `nmcli` commands on Rocky/RHEL/Leap 16) and
  changes nothing. `--apply` activates it behind an auto-revert: `netplan try --timeout 120`
  on Debian-family, or a 120 s NetworkManager auto-revert confirmed with
  `config static-ip commit`. It refuses to modify the interface carrying your SSH session
  unless `--force-ssh-interface` is given.
- **`inputs.env` support** — an optional sourced inputs file with
  `CLI env > inputs.env > defaults` precedence, plus an `inputs.env.example` template. Every
  hardcoded user-facing variable was converted to `${VAR:-default}`, so runtime overrides work
  across the board.
- **`NTP_SERVERS` and `RKE2_RECONFIGURE`** forwarded to `rke2_installer.sh`; NTP configuration
  itself now lives in the RKE2 installer.

### Fixed
- **Re-run / reconcile.** `install rke2` on an already-running node reconciles instead of
  hard-failing: unchanged config no-ops, changed config applies with `RKE2_RECONFIGURE=true`,
  and add-ons re-apply via `helm upgrade --install`. This closes the "interrupted install can
  only be recovered from a clean host" gap.
- **Truthful exit codes** — `run_debug` corrected under `errexit`, `on_exit` failure
  reporting added, the dead `cleanup()` removed.
- **Preflight math fixed.** `ap_preflight_checks` printed meaningless CPU/memory values
  (e.g. `Memory: 1.5e17 GB`); the allocatable-resource conversion now prints real numbers.
  DNS checks use `getent`, the management-interface match is exact, the `HOST_FQDN` default is
  FQDN-safe, and an `OS_ID` guard was added.
- **`REG_PASS` masked** in all stdout (runtime-argument display, parsed args, command-file
  echo), and `ap-install-upgrade-cmd.txt` is written mode 0600.
- **iscsid is enabled at boot**, the air-gap docker-load glob works, ap-bundle restarts are
  conditional, a multipath drop-in is written, ap-bundle prerequisites are checked, and there
  is a firewalld/SELinux preflight.
- **ap-tools owns its add-on images end-to-end** — regenerated image list, its own save
  archive, its own push, and its own air-gap staging.
- **Bundle download hardened** — `curl` with resume, an atomic sentinel-safe offline archive,
  absolute-path-safe offline-prep, and a guarded `LICENSES` removal. The install-time
  `bundle/` extraction is excluded from the offline archive.
- **One `fetch_subtool`** for every sub-installer (`curl -f`, atomic, branch-aware cache),
  consolidating the duplicated k9s / support-tool / longhorn-map fetch code.
- **`HELM_VERSION` default 4.0.1** (matching `rke2-installer`), still overridable, and helm,
  k9s and longhornctl now install to `/usr/local/bin` as documented.
- README corrections: the RAM requirement is **34 GB** (the `install ap-bundle` preflight
  needs 32 GB *allocatable*, and RKE2 + the OS reserve ~2 GB, so a host provisioned with
  exactly 32 GB fails), plus version-table drift and `regsitry` example typos.

### Unchanged
- Existing CLI surface (`install <component>`, `upgrade rke2`, `join server|agent`,
  `offline-prep`, `push`, and the `-tls-san` / `-registry` flags) and every existing
  variable name are unchanged — `inputs.env` is additive and current
  environment-variable workflows keep working unmodified.
- `ap-tools` is now tracked executable (mode 755).
