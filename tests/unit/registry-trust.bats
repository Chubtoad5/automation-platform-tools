#!/usr/bin/env bats
# Spec 34. F2: trusting a registry's certificate doesn't restart Docker, which stopped every container on the host.
# F3: 'install ap-bundle' tries the registry login before the 16 GB download.
load ../helpers
setup() {
  setup_stubs
  load_script ap-tools
  base_dir=$BATS_TEST_TMPDIR WORKING_DIR=$BATS_TEST_TMPDIR/ap-install
  STATE_DIR=$BATS_TEST_TMPDIR/state STATE_FILE=$STATE_DIR/state.env
  REGISTRY_INFO=reg.example:8443 REG_FQDN=reg.example REG_USER=admin REG_PASS='p$ w"rd' AIR_GAPPED_MODE=0
  mkdir -p "$WORKING_DIR/ap-utilities/images" "$WORKING_DIR/rke2/rke2-install/rke2-utilities"
  printf '#!/bin/bash\necho "IPP $*" >> "$STUB_LOG"\n' > "$WORKING_DIR/ap-utilities/images/image_pull_push.sh"
  chmod +x "$WORKING_DIR/ap-utilities/images/image_pull_push.sh"
  image_pull_push_check() { :; }
  N=$BATS_TEST_TMPDIR/n; echo 0 > "$N"
  reg_ca_checksum() { local n; n=$(cat "$N"); echo $((n + CHANGES)) > "$N"; echo "$n"; }
  stub systemctl; stub docker
}
@test "F2: a new certificate restarts rke2-server, not Docker" {
  CHANGES=1
  install_reg_docker
  called "IPP reg-cert reg.example:8443"
  called "IPP docker"
  called "systemctl restart rke2-server.service"
  ! called "restart docker" || false
}
@test "F2: an unchanged certificate restarts nothing" {
  CHANGES=0
  install_reg_docker
  ! called "systemctl restart" || false
}
@test "F3: the login goes to Docker on stdin, and isn't saved" {
  stub docker 'echo "PASS=$(cat) CONFIG=$DOCKER_CONFIG" >> "$STUB_LOG"'
  run registry_login_check
  [ "$status" -eq 0 ]
  called "docker login --username admin --password-stdin reg.example:8443"
  called 'PASS=p$ w"rd CONFIG=/'
  ! grep '^docker' "$STUB_LOG" | grep -qF 'p$ w' || false
  [ ! -e "$(sed -n 's/.*CONFIG=//p' "$STUB_LOG")" ]
}
@test "F3: a refused login stops 'install ap-bundle' before the download" {
  stub docker 'echo "Error response from daemon: Get \"https://reg.example:8443/v2/\": unauthorized: authentication required" >&2; exit 1'
  INSTALL_TYPE=ap-bundle
  ap_host_config() { :; }; install_reg_docker() { :; }
  extract_ap_bundle() { echo DOWNLOADED; }
  run ap_bundle_prep
  [ "$status" -eq 1 ]
  [[ "$output" == *"the registry reg.example:8443 refuses the login given with -registry (user 'admin')"* ]]
  [[ "$output" != *DOWNLOADED* ]]
  [[ "$output" != *'p$ w'* ]]
}
@test "F3: a registry that doesn't answer isn't called a wrong password" {
  stub docker 'echo "Error response from daemon: Get \"https://reg.example:8443/v2/\": dial tcp 10.0.0.1:8443: connect: connection refused" >&2; exit 1'
  run registry_login_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"couldn't log in to the registry reg.example:8443:"*"connection refused"* ]]
}
