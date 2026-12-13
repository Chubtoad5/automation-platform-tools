#!/usr/bin/env bats
# 'upgrade dap' and 'upgrade ddpc' (spec 33), and the two fixes that came with them in 'install ap-bundle|ddpc-bundle':
# F1 (an unpacked bundle of another version was kept) and F3 (a failed attempt of a completed Job counted as unhealthy).
load ../helpers
setup() {
  setup_stubs
  load_script ap-tools
  FX=$(mktemp -d); export FX
  base_dir="$FX/run"; WORKING_DIR="$base_dir/ap-install"; UPGRADE_DIR="$WORKING_DIR/upgrade"
  DDPC_BUNDLE_DIR="$WORKING_DIR/ddpc-bundle"; STATE_DIR="$FX/state"; STATE_FILE="$STATE_DIR/state.env"
  mkdir -p "$WORKING_DIR"
  SCRIPT_NAME=ap-tools; DEBUG=1; REGISTRY_MODE=0; AIR_GAPPED_MODE=0
  UPGRADE_HELM="$STUB_DIR/helm"; UPGRADE_STOPS=0; UPGRADE_WARNINGS=0; VERIFY_INTERVAL=0
  VERIFY_DEADLINE=$(( $(date +%s) + 2 ))
  ddpc_helm_bin() { echo "$STUB_DIR/helm"; }
  healthy_cluster
}
teardown() { rm -rf "$FX" "$STUB_DIR"; }

pod() { # pod <ns> <name> <phase> [owner job] [waiting reason] [ready]
  jq -nc --arg ns "$1" --arg n "$2" --arg ph "$3" --arg j "${4:-}" --arg w "${5:-}" --argjson r "${6:-true}" '
    {metadata: ({namespace: $ns, name: $n} + (if $j == "" then {} else {ownerReferences: [{kind: "Job", name: $j}]} end)),
     spec: {containers: [{name: "main"}]},
     status: {phase: $ph, containerStatuses: [{ready: $r, state: (if $w == "" then {running: {}} else {waiting: {reason: $w}} end)}]}}'
}
pods() { jq -s '{items: .}' > "$FX/pods-$1.json"; }
jobs_done() { local ns=$1; shift; printf '%s\n' "$@" | jq -R '{metadata: {name: .}, status: {conditions: [{type: "Complete", status: "True"}]}}' | jq -s '{items: .}' > "$FX/jobs-$ns.json"; }
release() { jq -nc --arg s "$2" --arg v "$3" '[{status: $s, app_version: $v}]' > "$FX/history-$1.json"; }

healthy_cluster() {
  local ns
  for ns in kube-system dell-portal dell-orchestrator; do
    pod "$ns" "$ns-ok" Running | pods "$ns"
    echo '{"items": []}' > "$FX/jobs-$ns.json"
  done
  release native-edge-orchestrator deployed 2.1.1.0
  release dap-portal deployed 2.1.1-0-abc1234
  release dell-distributed-private-cloud deployed 4.3.0-88df217
  echo '{"global": {"ingress": {"fqdn": "orchestrator.dap.example.com"}}}' > "$FX/values-native-edge-orchestrator.json"
  echo '{"global": {"ingress": {"fqdn": "portal.dap.example.com"}, "cookie_domain": "example.com"}, "dsp-portal-nginx-chart": {"ingress": {"ingressClassName": "haproxy"}}}' > "$FX/values-dap-portal.json"
  echo '{"global": {"repository": "registry.example.com:443/dell-automation"}}' > "$FX/values-dell-distributed-private-cloud.json"
  secret_json docker-secret "$(jq -nc '{auths: {"registry.example.com:443/dell-automation/": {username: "puller", password: "p\\w'"'"'d"}}}')"
  jq -nc '{data: {"repo.url": ("https://registry.example.com:443/dell-automation" | @base64), username: ("puller" | @base64), password: ("p\\w'"'"'d" | @base64)}}' > "$FX/secret-eo-registry-secret.json"
  echo 'node1 Ready control-plane 1d v1.34.5' > "$FX/nodes"
  echo '{"items": []}' > "$FX/volumes.json"
  stub helm '
case "$1" in
  history) cat "$FX/history-$2.json" ;;
  get) cat "$FX/values-$3.json" ;;
  version) printf "%s" "${HELM_V:-v4.2.0}" ;;
esac'
  stub kubectl '
a=" $* "; ns=""
while [ $# -gt 0 ]; do [ "$1" = -n ] && ns=$2; shift; done
case "$a" in
  *" get pods "*) [ ! -e "$FX/api-down" ] || exit 1; cat "$FX/pods-$ns.json" ;;
  *" get jobs "*) cat "$FX/jobs-$ns.json" ;;
  *" get nodes --no-headers "*) cat "$FX/nodes" ;;
  *" get nodes "*) exit 0 ;;
  *" get crd volumes.longhorn.io "*) exit 0 ;;
  *" get crd backups.velero.io "*) [ -e "$FX/backups.json" ] ;;
  *" get backups.velero.io "*) cat "$FX/backups.json" ;;
  *" get volumes.longhorn.io "*) cat "$FX/volumes.json" ;;
  *" get statefulset "*) cat "$FX/replicas" 2>/dev/null ;;
  *" exec postgresql-postgresql-0 "*) [ -e "$FX/standby" ] ;;
  *" get configmap distpvtcloud-checkpoint-data "*) cat "$FX/ddpc-checkpoint" 2>/dev/null ;;
  *" get configmap checkpoint-data "*) cat "$FX/checkpoint" 2>/dev/null ;;
  *" get configmap nginx-gw-maintenance-config "*) cat "$FX/maintenance" 2>/dev/null || echo false ;;
  *" get secret bootstrap-client-secret "*) printf org-1 | base64 ;;
  *" get secret "*) f=${a#* get secret }; cat "$FX/secret-${f%% *}.json" 2>/dev/null ;;
  *" version "*) echo "{\"serverVersion\": {\"gitVersion\": \"${K8S_V:-v1.34.5+rke2r1}\"}}" ;;
  *" logs "*) cat "$FX/proxy-log" 2>/dev/null ;;
esac'
}
secret_json() { jq -nc --arg v "$2" '{data: {".dockerconfigjson": ($v | @base64)}}' > "$FX/secret-$1.json"; }

token_for() { # token_for <roles as json array>
  local body
  body=$(jq -nc --argjson r "$1" '{roles: $r, scope: "portal"}' | base64 -w0 | tr '/+' '_-' | tr -d '=')
  printf 'h.%s.s' "$body"
}
api() { # api <roles json> [endpoints status]: a curl that answers as the portal, the orchestrator and the registry do
  token_for "$1" > "$FX/token"; echo "${2:-200}" > "$FX/ep"; echo 200 > "$FX/reg"
  stub curl '
case "$*" in *"-K -"*) in=$(cat); printf "%s\n" "$in" >> "$FX/curl-stdin" ;; esac
case "$*" in *"-K -"*|*--cacert*) ;; */v2/*) [ ! -e "$FX/host-no-ca" ] || exit 60 ;; esac
[ ! -e "$FX/bad-cert" ] || exit 60
case "$*" in
  */api/v1/oidc/token*) if [ -s "$FX/token" ]; then printf "{\"access_token\": \"%s\"}" "$(cat "$FX/token")"; else echo "{\"http_status_code\": 401, \"messages\": [{\"severity\": \"ERROR\", \"message\": \"failed to validate client credentials\"}]}"; fi ;;
  */api/v2/upgrade/bundles*) printf "{\"items\": []}\n%s\n" "$(cat "$FX/ep")" ;;
  */api/v2/endpoints*) printf "%s\n%s\n" "$(cat "$FX/endpoints" 2>/dev/null || echo "{}")" 200 ;;
  */update-bundles*) printf "%s\n200\n" "$(cat "$FX/offered" 2>/dev/null || echo "{\"data\": []}")" ;;
  */executions*) printf "%s\n200\n" "$(cat "$FX/executions" 2>/dev/null || echo "{\"items\": []}")" ;;
  */jobs*) printf "{\"paging\": {\"total\": 0}}\n200\n" ;;
  */v2/*) cat "$FX/reg" ;;
esac'
}
bundle() { # bundle <dir> <dap|ddpc> <appVersion>: an unpacked Dell bundle
  local dir=$1 name sub=neo t
  [[ $2 == dap ]] && name=native-edge-orchestrator || { name=dell-distributed-private-cloud; sub=.; }
  t=$(mktemp -d); mkdir -p "$t/$name" "$dir/.resources/$sub"
  printf 'apiVersion: v2\nname: %s\nappVersion: "%s"\n' "$name" "$3" > "$t/$name/Chart.yaml"
  tar -czf "$dir/.resources/$sub/$name-x.tgz" -C "$t" "$name"
  printf 'kube_server_compatible_versions="1.33.x,1.34.x"\nhelm_compatible_versions="4.1.x,4.2.x"\n' > "$dir/.resources/compatibility.matrix"
  echo "$3" > "$dir/install-upgrade.sh"; rm -rf "$t"
}

# --- versions ---
@test "Dell's ways of writing a version come out as four numbers" {
  [ "$(norm_version 2.1.1.3)" = 2.1.1.3 ]
  [ "$(norm_version 2.1.1-3-4b304aef)" = 2.1.1.3 ]
  [ "$(norm_version 4.4.0-0a1075ff2843)" = 4.4.0.0 ]
  [ "$(norm_version Dell_Automation_Platform_Linux_2.1.1.3.zip)" = 2.1.1.3 ]
  [ "$(norm_version dell-distributed-private-cloud_4.4.0.0.zip)" = 4.4.0.0 ]
  [ -z "$(norm_version custom.zip)" ]
}
@test "version_lt compares numbers, not text" {
  version_lt 2.1.1.3 2.1.1.10
  run version_lt 2.1.1.3 2.1.1.3; [ "$status" -ne 0 ]
  run version_lt 2.1.2.0 2.1.1.3; [ "$status" -ne 0 ]
}
@test "the same version: nothing to do, exit 0" {
  run upgrade_check_version DAP 2.1.1.3 2.1.1.3 "$DAP_TESTED_UPGRADE" AP_BUNDLE_URL
  [ "$status" -eq 0 ]; [[ "$output" == *"Nothing to do"* ]]
}
@test "an older bundle is refused, UPGRADE_UNTESTED_PATH or not" {
  UPGRADE_UNTESTED_PATH=true
  upgrade_check_version DAP 2.1.1.3 2.1.1.0 "$DAP_TESTED_UPGRADE" AP_BUNDLE_URL > "$FX/out"
  [ "$UPGRADE_STOPS" -eq 1 ]; grep -q downgrade "$FX/out"
}
@test "the tested upgrade passes, an untested one needs UPGRADE_UNTESTED_PATH" {
  upgrade_check_version DAP 2.1.1.0 2.1.1.3 "$DAP_TESTED_UPGRADE" AP_BUNDLE_URL; [ "$UPGRADE_STOPS" -eq 0 ]
  upgrade_check_version DAP 2.0.0.2 2.1.1.3 "$DAP_TESTED_UPGRADE" AP_BUNDLE_URL; [ "$UPGRADE_STOPS" -eq 1 ]
  UPGRADE_UNTESTED_PATH=true
  upgrade_check_version DAP 2.0.0.2 2.1.1.3 "$DAP_TESTED_UPGRADE" AP_BUNDLE_URL; [ "$UPGRADE_STOPS" -eq 1 ]; [ "$UPGRADE_WARNINGS" -eq 1 ]
}

# --- F3: pod health ---
@test "F3: a failed attempt of a completed Job isn't unhealthy; of one that never completed, it is" {
  { pod dell-portal boot-1 Failed boot; pod dell-portal boot-2 Succeeded boot; } | pods dell-portal
  jobs_done dell-portal boot
  [ -z "$(unhealthy_pods dell-portal)" ]
  echo '{"items": []}' > "$FX/jobs-dell-portal.json"
  [ "$(unhealthy_pods dell-portal)" = "dell-portal/boot-1 (Error)" ]
}
@test "crash loops, image pull errors and pending pods are unhealthy" {
  { pod dell-portal a Running "" CrashLoopBackOff false; pod dell-portal b Pending "" ImagePullBackOff false; pod dell-portal c Pending; pod dell-portal d Running; } | pods dell-portal
  run unhealthy_pods dell-portal
  [ "${#lines[@]}" -eq 3 ]
  [[ "$output" == *"a (CrashLoopBackOff)"* && "$output" == *"b (ImagePullBackOff)"* && "$output" == *"c (Pending)"* ]]
}
@test "a running pod that isn't ready counts only with --ready" {
  pod dell-portal a Running "" "" false | pods dell-portal
  [ -z "$(unhealthy_pods dell-portal)" ]
  [ "$(unhealthy_pods --ready dell-portal)" = "dell-portal/a (not ready)" ]
}
@test "a Kubernetes API that doesn't answer is never 'healthy'" {
  touch "$FX/api-down"
  run unhealthy_pods dell-portal; [ "$status" -ne 0 ]
  upgrade_check_health > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
  [ -n "$(vw_pods)" ]
}

# --- F1: an unpacked bundle ---
@test "F1: a tree from another version isn't current, with or without a marker" {
  bundle "$WORKING_DIR/bundle" dap 2.1.1.0
  dell_bundle_current "$WORKING_DIR/bundle" Dell_Automation_Platform_Linux_2.1.1.0.zip
  run dell_bundle_current "$WORKING_DIR/bundle" Dell_Automation_Platform_Linux_2.1.1.3.zip; [ "$status" -ne 0 ]
  echo Dell_Automation_Platform_Linux_2.1.1.0.zip > "$WORKING_DIR/bundle/$BUNDLE_MARKER"
  run dell_bundle_current "$WORKING_DIR/bundle" Dell_Automation_Platform_Linux_2.1.1.3.zip; [ "$status" -ne 0 ]
  bundle "$DDPC_BUNDLE_DIR" ddpc 4.3.0-88df217
  dell_bundle_current "$DDPC_BUNDLE_DIR" dell-distributed-private-cloud_4.3.0.0.zip
  run dell_bundle_current "$DDPC_BUNDLE_DIR" dell-distributed-private-cloud_4.4.0.0.zip; [ "$status" -ne 0 ]
}
@test "F1: a tree whose version can't be told is kept, as before" {
  mkdir -p "$WORKING_DIR/bundle"; echo x > "$WORKING_DIR/bundle/install-upgrade.sh"
  dell_bundle_current "$WORKING_DIR/bundle" any_9.9.9.9.zip
}
@test "F1: extract_dell_bundle replaces the old version's tree and leaves the right one alone" {
  bundle "$WORKING_DIR/bundle" dap 2.1.1.0
  touch "$WORKING_DIR/DAP_2.1.1.3.zip"
  stub unzip 'while [ "$1" != -d ]; do shift; done; echo 2.1.1.3 > "$2/install-upgrade.sh"'
  extract_dell_bundle "$WORKING_DIR/DAP_2.1.1.3.zip" "$WORKING_DIR/bundle" DAP > "$FX/out"
  grep -q 'holds another bundle (2.1.1.0)' "$FX/out"
  [ "$(cat "$WORKING_DIR/bundle/install-upgrade.sh")" = 2.1.1.3 ]
  [ ! -e "$WORKING_DIR/bundle/.resources" ]
  [ "$(cat "$WORKING_DIR/bundle/$BUNDLE_MARKER")" = DAP_2.1.1.3.zip ]
  : > "$STUB_LOG"; extract_dell_bundle "$WORKING_DIR/DAP_2.1.1.3.zip" "$WORKING_DIR/bundle" DAP > "$FX/out"
  grep -q 'already extracted' "$FX/out"; run called unzip; [ "$status" -ne 0 ]
}
@test "F1: without the new zip, the old tree isn't touched" {
  bundle "$WORKING_DIR/bundle" dap 2.1.1.0
  run extract_dell_bundle "$WORKING_DIR/DAP_2.1.1.3.zip" "$WORKING_DIR/bundle" DAP
  [ "$status" -eq 1 ]; [ -f "$WORKING_DIR/bundle/install-upgrade.sh" ]
}

# --- what the running DAP was set up with ---
@test "host names, cookie domain and ingress class come from the cluster" {
  upgrade_read_cluster > "$FX/out"
  [ "$UPGRADE_STOPS" -eq 0 ]
  [ "$UP_PORTAL_HOST $UP_ORCH_HOST $UP_COOKIE_DOMAIN $UP_INGRESS_CLASS" = "portal.dap.example.com orchestrator.dap.example.com example.com haproxy" ]
}
@test "a setting of yours that differs stops it and shows both; ap-tools' own default doesn't" {
  PORTAL_FQDN=portal.other.example.com; user_set_portal_fqdn=""
  upgrade_read_cluster > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]
  user_set_portal_fqdn=x
  upgrade_read_cluster > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
  grep -q 'PORTAL_FQDN=portal.other.example.com' "$FX/out"; grep -q 'uses portal.dap.example.com' "$FX/out"
}
@test "a value that can't be read stops it" {
  echo '{}' > "$FX/values-dap-portal.json"
  upgrade_read_cluster > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
}

# --- the API client (the owner's note on Q3) ---
client() { DAP_CLIENT_ID=client-1; DAP_CLIENT_SECRET='s3"cr\et'\''x'; UP_PORTAL_HOST=portal.dap.example.com; UP_ORCH_HOST=orchestrator.dap.example.com; }
@test "an orchestrator administrator or operational manager passes" {
  client; api '["Orchestrator Administrator"]'
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS$UPGRADE_WARNINGS" = 00 ]
  api '["Portal Viewer", "Orchestrator Operational Manager"]'
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS$UPGRADE_WARNINGS" = 00 ]
}
@test "a portal administrator is refused, and the message says it must be an orchestrator role" {
  client; api '["Portal Administrator"]'
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
  grep -q 'Its role: Portal Administrator' "$FX/out"
  grep -q 'ORCHESTRATOR admin role, not a portal one' "$FX/out"
  grep -q 'Orchestrator Operational Manager' "$FX/out"
}
@test "a failed login says the same, with the portal's own reason" {
  client; api '[]'; : > "$FX/token"
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
  grep -q 'failed to validate client credentials' "$FX/out"; grep -q 'ORCHESTRATOR admin role' "$FX/out"
  grep -q 'disabled or has expired' "$FX/out"; grep -q 'ORCHESTRATOR admin role' "$FX/out"
}
@test "a client the orchestrator refuses is stopped, whatever its role is called" {
  client; api '["Our own role"]' 403
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]; grep -q 'HTTP 403' "$FX/out"
}
@test "a custom role the orchestrator accepts passes with a warning" {
  client; api '["Our own role"]'
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]; [ "$UPGRADE_WARNINGS" -eq 1 ]
}
@test "a token that names no role isn't refused for it: the orchestrator decides" {
  client; api '[]'
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]; [ "$UPGRADE_WARNINGS" -eq 1 ]
  api '[]' 403
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
}
@test "no client set: stops and explains which one to make" {
  DAP_CLIENT_ID=""; DAP_CLIENT_SECRET=""
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]; grep -q 'ORCHESTRATOR admin role' "$FX/out"
}
@test "the client's secret reaches curl on stdin, quoted, and never as an argument" {
  client; api '["Orchestrator Administrator"]'
  upgrade_check_dap_client > "$FX/out"
  grep -qF 'client_secret=s3\"cr\\et'\''x"' "$FX/curl-stdin"
  run grep -F 's3' "$STUB_LOG"; [ "$status" -ne 0 ]
  run grep -F 's3"cr' "$FX/out"; [ "$status" -ne 0 ]
}
@test "certificates are checked on every call; a wrong one stops it and says nothing was sent" {
  client; api '["Orchestrator Administrator"]'
  upgrade_check_dap_client > "$FX/out"; upgrade_check_dap_registry > "$FX/out"
  run grep -E '^curl .*( -k|--insecure| -sk)' "$STUB_LOG"; [ "$status" -ne 0 ]
  run grep '^curl ' "$STUB_LOG"; [[ "$output" == *--cacert* ]]
  touch "$FX/bad-cert"
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]; grep -q 'nothing was sent' "$FX/out"
  upgrade_check_dap_registry > "$FX/out"; [ "$UPGRADE_STOPS" -eq 2 ]; grep -q 'certificate of the registry' "$FX/out"
}
@test "running workflows are a warning" {
  client; api '["Orchestrator Administrator"]'
  echo '{"items": [{"workflow_id": "install", "deployment_id": "vm-1"}]}' > "$FX/executions"
  upgrade_check_dap_client > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]; grep -q 'install on vm-1' "$FX/out"
}

# --- registry ---
@test "DAP's stored registry login is tried, special characters and all" {
  api '[]'
  upgrade_check_dap_registry > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]
  grep -qF 'user = "puller:p\\w'\''d"' "$FX/curl-stdin"
  echo 401 > "$FX/reg"; upgrade_check_dap_registry > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
  rm "$FX/secret-eo-registry-secret.json"; upgrade_check_dap_registry > "$FX/out"; [ "$UPGRADE_STOPS" -eq 2 ]
}
@test "DDPC without -registry uses DAP's docker-secret, for the repository DDPC is in" {
  api '[]'
  upgrade_check_ddpc_registry registry.example.com:443/dell-automation > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]
  upgrade_check_ddpc_registry other.example.com:443/ddpc > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]; grep -q 'Pass -registry' "$FX/out"
}
@test "F8: DDPC with -registry is refused when distpvtcloud-docker-secret is missing" {
  api '[]'; REGISTRY_MODE=1; REGISTRY_INFO=registry.example.com:443; REGISTRY_PROJECT_NAME=dell-automation; REG_FQDN=registry.example.com; REG_USER=u; REG_PASS=p
  resolve_reg_cert_path() { echo /ca.crt; }
  upgrade_check_ddpc_registry registry.example.com:443/dell-automation > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
  grep -q 'distpvtcloud-docker-secret' "$FX/out"
  cp "$FX/secret-docker-secret.json" "$FX/secret-distpvtcloud-docker-secret.json"; UPGRADE_STOPS=0
  upgrade_check_ddpc_registry registry.example.com:443/dell-automation > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]
}

# --- health ---
@test "a degraded volume stops it; a detached one doesn't" {
  echo '{"items": [{"metadata": {"name": "v1"}, "status": {"robustness": "unknown"}}]}' > "$FX/volumes.json"
  upgrade_check_health > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]
  echo '{"items": [{"metadata": {"name": "v1"}, "status": {"robustness": "degraded"}}]}' > "$FX/volumes.json"
  upgrade_check_health > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]; grep -q 'v1 (degraded)' "$FX/out"
}
@test "F5: postgresql-0 as a standby stops it on a multi-node DAP only" {
  touch "$FX/standby"; echo 1 > "$FX/replicas"; portal_db_primary_ok
  echo 3 > "$FX/replicas"; run portal_db_primary_ok; [ "$status" -ne 0 ]
  rm "$FX/standby"; portal_db_primary_ok
}
@test "a release that isn't 'deployed' stops it" {
  upgrade_check_release x "deployed 2.1.1.0"; [ "$UPGRADE_STOPS" -eq 0 ]
  upgrade_check_release x "pending-upgrade 2.1.1.0"; [ "$UPGRADE_STOPS" -eq 1 ]
}
@test "Dell's compatibility list decides about Kubernetes and Helm" {
  bundle "$FX/b" dap 2.1.1.3
  upgrade_check_platform_versions "$FX/b"; [ "$UPGRADE_STOPS" -eq 0 ]
  export K8S_V=v1.31.2+rke2r1 HELM_V=v3.19.0
  upgrade_check_platform_versions "$FX/b" > "$FX/out"; [ "$UPGRADE_STOPS" -eq 2 ]
}

# --- backups ---
backup() { # backup <phase> <hours ago> [spec json]
  jq -nc --arg p "$1" --argjson h "$2" --argjson s "${3:-{\}}" '{items: [{metadata: {name: "b1"}, spec: $s, status: {phase: $p, completionTimestamp: (now - $h * 3600 | todate)}}]}' > "$FX/backups.json"
}
@test "a recent, complete Velero backup of both namespaces is enough" {
  backup Completed 2; run upgrade_check_backup < /dev/null; [ "$status" -eq 0 ]; [[ "$output" == *"b1"* ]]
  backup Completed 2 '{"includedNamespaces": ["dell-portal", "dell-orchestrator"]}'; run upgrade_check_backup < /dev/null; [ "$status" -eq 0 ]
}
@test "an old, partial or narrow backup isn't, unless you confirm another one" {
  local c
  for c in 'Completed 30' 'PartiallyFailed 2' 'Completed 2 {"includedNamespaces":["dell-portal"]}' 'Completed 2 {"excludedNamespaces":["dell-portal"]}' 'Completed 2 {"includedResources":["secrets"]}'; do
    read -r p h s <<< "$c"; backup "$p" "$h" "${s:-{\}}"
    run upgrade_check_backup < /dev/null; [ "$status" -eq 1 ]
  done
  UPGRADE_BACKUP_CONFIRMED=true; run upgrade_check_backup < /dev/null; [ "$status" -eq 0 ]
}

# --- whole runs ---
ready_dap() {
  client; api '["Orchestrator Administrator"]'
  stub docker; stub getent 'echo "10.0.0.5 STREAM x"'
  AP_BUNDLE_URL=https://example.com/Dell_2.1.1.3.zip; bundle_file=Dell_2.1.1.3.zip
  UPGRADE_BACKUP_CONFIRMED=true
  bundle "$UPGRADE_DIR/dap-2.1.1.3" dap 2.1.1.3
}
@test "upgrade dap: writes Dell's command with the cluster's names, root-only and masked on screen" {
  ready_dap
  run run_upgrade_dap < /dev/null
  [ "$status" -eq 0 ]
  local f="$base_dir/dap-upgrade-cmd.txt"
  [ "$(stat -c %a "$f")" = 600 ]
  grep -qF "$UPGRADE_DIR/dap-2.1.1.3/install-upgrade.sh" "$f"
  grep -qF "EO_HOST='orchestrator.dap.example.com'" "$f"; grep -qF "PORTAL_INGRESS_CLASS_NAME='haproxy'" "$f"
  [[ "$output" == *"CLIENT_SECRET='********'"* ]]; [[ "$output" != *'s3"cr'* ]]
  # the command itself, as a shell reads it, carries the secret whole and no registry login
  sed -n '/^----$/,/^----$/p' "$f" | grep -v '^----$' | sed 's/^sudo [^ ]*/printf "%s\\n"/' > "$FX/cmd.sh"
  run bash "$FX/cmd.sh"
  [[ "$output" == *'CLIENT_SECRET=s3"cr\et'\''x' ]]; [[ "$output" != *IMAGE_REG* ]]
  grep -q 'DAP_UPGRADE_TARGET="2.1.1.3"' "$STATE_FILE"
}
@test "upgrade dap: every failure is listed at once, and no command is written" {
  ready_dap; api '["Portal Administrator"]'; echo 401 > "$FX/reg"; echo true > "$FX/maintenance"
  pod dell-portal bad Running "" CrashLoopBackOff false | pods dell-portal
  run run_upgrade_dap < /dev/null
  [ "$status" -eq 1 ]
  [[ "$output" == *"Portal Administrator"* && "$output" == *"HTTP 401"* && "$output" == *"maintenance mode"* && "$output" == *"CrashLoopBackOff"* && "$output" == *"4 check(s)"* ]]
  [ ! -e "$base_dir/dap-upgrade-cmd.txt" ]
}
@test "upgrade dap: a checkpoint from somewhere else stops it (F4)" {
  ready_dap; echo PORTAL_UPGRADED > "$FX/checkpoint"
  run run_upgrade_dap < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"PORTAL_UPGRADED"* ]]
}
@test "upgrade dap: its own unfinished upgrade is resumed with the same command" {
  ready_dap; run run_upgrade_dap < /dev/null; [ "$status" -eq 0 ]
  echo PORTAL_UPGRADED > "$FX/checkpoint"; echo true > "$FX/maintenance"; DAP_CLIENT_SECRET=""
  run run_upgrade_dap < /dev/null; [ "$status" -eq 0 ]; [[ "$output" == *"dap-upgrade-cmd.txt again"* ]]
}
@test "upgrade dap: not installed here" {
  echo '[]' > "$FX/history-native-edge-orchestrator.json"
  run run_upgrade_dap < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"install ap-bundle"* ]]
}
ready_ddpc() {
  api '[]'; stub docker; UPGRADE_BACKUP_CONFIRMED=true
  release native-edge-orchestrator deployed 2.1.1.3; release dap-portal deployed 2.1.1-3-abc
  ddpc_bundle_file=dell-distributed-private-cloud_4.4.0.0.zip
  bundle "$UPGRADE_DIR/ddpc-4.4.0.0" ddpc 4.4.0-0a1075f
}
@test "upgrade ddpc: the command has no registry login and a 30-minute timeout" {
  ready_ddpc
  run run_upgrade_ddpc < /dev/null; [ "$status" -eq 0 ]
  [[ "$output" == *"It holds no secrets"* ]]
  local f="$base_dir/ddpc-upgrade-cmd.txt"
  grep -qF "IMAGE_REG_URL='registry.example.com:443/dell-automation'" "$f"; grep -qF "INSTALL_TIMEOUT='1800'" "$f"
  run grep -E 'IMAGE_REG_(USERNAME|PASSWORD)|CLIENT_' "$f"; [ "$status" -ne 0 ]
}
@test "upgrade ddpc: DAP comes first" {
  ready_ddpc; release native-edge-orchestrator deployed 2.1.1.0
  run run_upgrade_ddpc < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"Run 'upgrade dap' first"* ]]
}

@test "upgrade ddpc: its own failed upgrade gets the same command again, never 'already installed'" {
  ready_ddpc; run run_upgrade_ddpc < /dev/null; [ "$status" -eq 0 ]
  release dell-distributed-private-cloud failed 4.4.0-0a1075f
  run run_upgrade_ddpc < /dev/null; [ "$status" -eq 0 ]; [[ "$output" == *"hasn't finished"* ]]
  rm "$base_dir/ddpc-upgrade-cmd.txt"
  run run_upgrade_ddpc < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"is 'failed'"* ]]; [[ "$output" != *"already installed"* ]]
}
@test "upgrade ddpc: a checkpoint from another run stops it, DDPC's or DAP's (F4)" {
  ready_ddpc; echo INITIATE_IMAGE_LOADER > "$FX/ddpc-checkpoint"
  run run_upgrade_ddpc < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"INITIATE_IMAGE_LOADER"* ]]
  rm "$FX/ddpc-checkpoint"; echo PORTAL_UPGRADED > "$FX/checkpoint"
  run run_upgrade_ddpc < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"Finish that first"* ]]
}

# --- verify ---
@test "verify dap: passes on a settled DAP, and keeps the command file when nobody answers" {
  client; api '["Orchestrator Administrator"]'; UP_DDPC_INFO=""
  release native-edge-orchestrator deployed 2.1.1.3; release dap-portal deployed 2.1.1-3-abc
  state_set DAP_UPGRADE_TARGET 2.1.1.3; touch "$base_dir/dap-upgrade-cmd.txt"
  run run_verify_dap < /dev/null; [ "$status" -eq 0 ]
  [[ "$output" == *"DAP 2.1.1.3 is up"* ]]; [ -e "$base_dir/dap-upgrade-cmd.txt" ]
}
@test "verify dap: before the upgrade was run, it says so at once" {
  state_set DAP_UPGRADE_TARGET 2.1.1.3
  run run_verify_dap < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"is 2.1.1.0, not 2.1.1.3"* ]]
}
@test "verify: a service that can't sign people in yet fails it after the timeout" {
  jq '.items[0].spec.containers[0].name = "hzp-iam-proxy"' "$FX/pods-dell-orchestrator.json" > "$FX/x" && mv "$FX/x" "$FX/pods-dell-orchestrator.json"
  [ -z "$(vw_proxies)" ]
  echo 'authorization not ready' > "$FX/proxy-log"; VERIFY_DEADLINE=0
  verify_wait "every service can sign people in" vw_proxies > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
}
@test "verify ddpc: waits for the endpoint OS and names endpoints still on the old one" {
  client; api '["Orchestrator Administrator"]'
  release native-edge-orchestrator deployed 2.1.1.3; release dap-portal deployed 2.1.1-3-abc; release dell-distributed-private-cloud deployed 4.4.0-0a1075f
  echo '{"results": [{"name": "edge-1", "version": "4.3.0.5"}, {"name": "edge-2", "version": "4.4.0.0"}]}' > "$FX/endpoints"
  VERIFY_DEADLINE=0; run run_verify_ddpc < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"isn't offered to 4.3.0.5"* ]]
  echo '{"data": [{"version": "4.4.0.0"}]}' > "$FX/offered"
  run run_verify_ddpc < /dev/null; [ "$status" -eq 0 ]; [[ "$output" == *"edge-1: 4.3.0.5"* ]]; [[ "$output" != *"edge-2: "* ]]
}

# --- the command line ---
@test "each target and 'verify' reach their own function" {
  ddpc_kube_env() { :; }; ensure_bundle_prereqs() { :; }
  local f; for f in run_upgrade_dap run_upgrade_ddpc run_verify_dap run_verify_ddpc; do eval "$f() { echo called-$f; }"; done
  UPGRADE_TYPE=""
  for f in dap ddpc; do
    UPGRADE_TARGET=$f; UPGRADE_VERSION=""; [ "$(run_upgrade_platform)" = "called-run_upgrade_$f" ]
    UPGRADE_VERSION=verify; [ "$(run_upgrade_platform)" = "called-run_verify_$f" ]
  done
}
cli() { run env -u PORTAL_FQDN "$BATS_TEST_DIRNAME/../../ap-tools" "$@"; }
@test "the whole command line: upgrade dap gets as far as the cluster check" {
  [ "$(id -u)" -eq 0 ] || skip "ap-tools needs root"
  stub kubectl 'exit 1'; cd "$FX"; mkdir -p run2; cd run2
  stub jq; stub bc; stub unzip
  cli upgrade dap; [ "$status" -eq 1 ]; [[ "$output" == *"can't reach the Kubernetes API"* ]]; [[ "$output" == *"UPGRADE_TARGET: dap"* ]]
  cli upgrade ddpc verify; [ "$status" -eq 1 ]; [[ "$output" == *"can't reach the Kubernetes API"* ]]
}
@test "the command line refuses what doesn't fit" {
  [ "$(id -u)" -eq 0 ] || skip "ap-tools needs root"
  cd "$FX"
  cli upgrade; [ "$status" -eq 1 ]; [[ "$output" == *"dap, ddpc or rke2"* ]]
  cli upgrade dap -registry reg.example.com:443 u p; [ "$status" -eq 1 ]; [[ "$output" == *"doesn't take '-registry'"* ]]
  cli upgrade ddpc verify -registry reg.example.com:443 u p; [ "$status" -eq 1 ]; [[ "$output" == *"doesn't take '-registry'"* ]]
  cli upgrade dap install rke2; [ "$status" -eq 1 ]; [[ "$output" == *"cannot be used with 'install"* ]]
  cli upgrade rke2; [ "$status" -eq 1 ]; [[ "$output" == *"requires a node type"* ]]
}

# --- the two install commands and uninstall ---
@test "uninstall ap-bundle and ddpc-bundle remove the upgrade staging and command files" {
  mkdir -p "$UPGRADE_DIR/dap-2.1.1.3" "$UPGRADE_DIR/ddpc-4.4.0.0"; touch "$base_dir/dap-upgrade-cmd.txt" "$base_dir/ddpc-upgrade-cmd.txt"
  REGISTRY_INFO=""; REG_FQDN=""
  run_uninstall_ap_bundle > /dev/null
  [ ! -e "$UPGRADE_DIR/dap-2.1.1.3" ]; [ ! -e "$base_dir/dap-upgrade-cmd.txt" ]; [ -e "$UPGRADE_DIR/ddpc-4.4.0.0" ]
  run_uninstall_ddpc_bundle > /dev/null
  [ ! -e "$UPGRADE_DIR/ddpc-4.4.0.0" ]; [ ! -e "$base_dir/ddpc-upgrade-cmd.txt" ]
}

# --- found by the dependency check before v2.1.0 ---
@test "offline-prep leaves out every unpacked bundle, and with it Dell's logs" {
  run grep -E "tar -czf .*ap-offline.tar.gz.partial" "$BATS_TEST_DIRNAME/../../ap-tools"
  [[ "$output" == *"--exclude='ap-install/bundle'"* && "$output" == *"--exclude='ap-install/ddpc-bundle'"* && "$output" == *"--exclude='ap-install/upgrade'"* ]]
}
@test "a registry this host's Docker doesn't trust stops both upgrades, until its CA is in certs.d" {
  api '["Orchestrator Administrator"]'; DOCKER_CERTS_DIR="$FX/certs.d"; UP_CA_FILE="$FX/ca.pem"; : > "$UP_CA_FILE"; touch "$FX/host-no-ca"
  (SKIP_IMAGES_LOADER=true; upgrade_check_dap_registry > /dev/null; [ "$UPGRADE_STOPS" -eq 0 ])
  (DDPC_SKIP_IMAGES_LOADER=true; upgrade_check_ddpc_registry registry.example.com:443/dell-automation > /dev/null; [ "$UPGRADE_STOPS" -eq 0 ])
  upgrade_check_dap_registry > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]; grep -q "Docker doesn't trust" "$FX/out"; grep -q 'certs.d/registry.example.com:443/ca.crt' "$FX/out"
  UPGRADE_STOPS=0; upgrade_check_ddpc_registry registry.example.com:443/dell-automation > "$FX/out"; [ "$UPGRADE_STOPS" -eq 1 ]
  mkdir -p "$DOCKER_CERTS_DIR/registry.example.com:443"; echo ca > "$DOCKER_CERTS_DIR/registry.example.com:443/ca.crt"
  UPGRADE_STOPS=0; upgrade_check_dap_registry > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]
}
@test "a bundle that doesn't unpack completely isn't kept or marked" {
  echo zip > "$WORKING_DIR/DAP_2.1.1.3.zip"
  stub unzip 'while [ "$1" != -d ]; do shift; done; echo 2.1.1.3 > "$2/install-upgrade.sh"; exit 50'
  run extract_dell_bundle "$WORKING_DIR/DAP_2.1.1.3.zip" "$WORKING_DIR/bundle" DAP
  [ "$status" -eq 1 ]; [[ "$output" == *"didn't unpack completely"* ]]; [ ! -e "$WORKING_DIR/bundle" ]; [ -e "$WORKING_DIR/DAP_2.1.1.3.zip" ]
  stub unzip 'while [ "$1" != -d ]; do shift; done; echo 2.1.1.3 > "$2/install-upgrade.sh"; exit 1'
  run extract_dell_bundle "$WORKING_DIR/DAP_2.1.1.3.zip" "$WORKING_DIR/bundle" DAP
  [ "$status" -eq 0 ]; [ -f "$WORKING_DIR/bundle/$BUNDLE_MARKER" ]
}
@test "unzip's question on a full disk is answered, so the run doesn't wait for a key nobody knows to press" {
  echo zip > "$WORKING_DIR/DAP_2.1.1.3.zip"
  stub unzip 'if read -r x; then echo asked > "$FX/asked"; fi; exit 50'
  run extract_dell_bundle "$WORKING_DIR/DAP_2.1.1.3.zip" "$WORKING_DIR/bundle" DAP <<< y
  [ "$status" -eq 1 ]; [ ! -e "$FX/asked" ]
}
@test "a Velero backup without the volumes or with resources left out doesn't count" {
  local now extra; now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  backup() { jq -nc --arg t "$now" --argjson e "$1" '{items: [{metadata: {name: "nightly"}, status: {phase: "Completed", completionTimestamp: $t}, spec: ({includedNamespaces: ["*"]} + $e)}]}' > "$FX/backups.json"; }
  for extra in '{"snapshotVolumes": false}' '{"excludedResources": ["secrets"]}' '{"orLabelSelectors": [{"matchLabels": {"a": "b"}}]}' '{"includedNamespaceScopedResources": ["configmaps"]}'; do
    backup "$extra"; run upgrade_check_backup < /dev/null; [ "$status" -eq 1 ] || { echo "accepted: $extra"; return 1; }
  done
  for extra in '{}' '{"snapshotVolumes": false, "defaultVolumesToFsBackup": true}' '{"excludedResources": ["events"]}'; do
    backup "$extra"; run upgrade_check_backup < /dev/null; [ "$status" -eq 0 ] || { echo "refused: $extra"; return 1; }
  done
}
@test "upgrade dap: SKIP_IMAGES_LOADER=true reaches the command, and isn't there otherwise" {
  UP_DAP_VERSION=2.1.1.0 UP_ORCH_HOST=o.example.com UP_PORTAL_HOST=p.example.com UP_COOKIE_DOMAIN=example.com UP_INGRESS_CLASS=haproxy
  write_dap_upgrade_command /b "$FX/cmd" 2.1.1.3 > /dev/null; run grep SKIP_IMAGES "$FX/cmd"; [ "$status" -ne 0 ]
  SKIP_IMAGES_LOADER=true; write_dap_upgrade_command /b "$FX/cmd" 2.1.1.3 > /dev/null
  grep -qF "  SKIP_IMAGES_LOADER='true' \\" "$FX/cmd"; bash -n <(awk '/^----$/{n++; next} n==1' "$FX/cmd")
}
@test "upgrade dap: an out-of-band network stops it, because the command wouldn't carry it over" {
  api '["Orchestrator Administrator"]'; DAP_CLIENT_ID=id DAP_CLIENT_SECRET=s
  echo '{"global": {"ingress": {"fqdn": "orchestrator.dap.example.com"}, "oob": {"oobEnabled": true}}}' > "$FX/values-native-edge-orchestrator.json"
  run run_upgrade_dap < /dev/null; [ "$status" -eq 1 ]; [[ "$output" == *"out-of-band network"* ]]; [ ! -e "$base_dir/dap-upgrade-cmd.txt" ]
}
@test "upgrade ddpc: DDPC's own pull secret is checked too when it's there, because Dell's installer logs in with it" {
  api '["Orchestrator Administrator"]'; UP_CA_FILE="$FX/ca.pem"; : > "$UP_CA_FILE"
  upgrade_check_ddpc_registry registry.example.com:443/dell-automation > "$FX/out"; [ "$(grep -c 'pull secret' "$FX/out")" -eq 1 ]
  secret_json distpvtcloud-docker-secret '{"auths": {"old.example.com/dell": {"username": "u", "password": "p"}}}'
  upgrade_check_ddpc_registry registry.example.com:443/dell-automation > "$FX/out"
  [ "$UPGRADE_STOPS" -eq 1 ]; grep -q 'distpvtcloud-docker-secret is for old.example.com/dell' "$FX/out"; grep -q 'docker-secret is then used' "$FX/out"
  UPGRADE_STOPS=0; DDPC_SKIP_IMAGES_LOADER=true upgrade_check_ddpc_registry registry.example.com:443/dell-automation > "$FX/out"; [ "$UPGRADE_STOPS" -eq 0 ]
}
