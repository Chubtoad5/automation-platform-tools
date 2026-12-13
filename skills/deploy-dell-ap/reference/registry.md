# Container registry

DAP pulls its container images from an OCI registry. Two supported patterns:

## Option A — let ap-tools install Harbor
`sudo ./ap-tools install harbor` stands up Harbor on the host with a self-signed certificate and
pre-creates every project DAP needs. Defaults:
- Admin: `admin` / the `SWFS_HARBOR_PASS` given to `install harbor` (default `changeme`) — **set your own**, and use the same one in `-registry`.
- Hostname: `registry.<hostname>.<base-domain>` on port `8443`.

## Option B — use an existing external registry
Point ap-tools at any OCI registry with `-registry <host:port> <user> <pass>` (FQDN or IP + port, no
`https://`). You can pre-stage images with `ap-tools push -registry …`. An external registry must have
these project paths pre-created:

```
rancher  haproxytech  longhornio  metallb  frrouting  chrislusf
e2e-test-images  library  velero  grafana  prom  prometheus
prometheus-operator  kube-state-metrics  jkroepke  fluent
```

This is ap-tools' `PROJECTS` default. `jkroepke` holds the monitoring chart's webhook image (from `ghcr.io`);
without it, air-gapped `install monitoring` fails.

…plus a project for the DAP images themselves — the value of `REGISTRY_PROJECT_NAME` (default
`dell-automation`).

If the DAP images are already present in your registry and you don't want ap-tools to re-load them
during the bundle step, set `SKIP_IMAGES_LOADER=true`.

> **Checking a Harbor registry:** an *unauthenticated* project listing hides private projects. Always
> authenticate (`curl -u <user>:<pass> https://<host>/api/v2.0/projects`) before concluding a project is
> missing — otherwise an existing private project gets needlessly recreated.

## DDPC add-on images
The Dell Distributed Private Cloud bundle carries 19 more images. `install ddpc-bundle` pushes them into the
**same** `REGISTRY_PROJECT_NAME` project (under `hzp/`, `ne/`, `bitnami/` and `busybox`) — either with the
`-registry` credentials you pass, or with the ones recorded in the orchestrator's `docker-secret` when you
omit `-registry`. If they are already there, set `DDPC_SKIP_IMAGES_LOADER=true`.
