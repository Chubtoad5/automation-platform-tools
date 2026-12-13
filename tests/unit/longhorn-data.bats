#!/usr/bin/env bats
# Spec 34, F6: 'uninstall rke2' says it deletes every Longhorn volume, and left their files on the host. Now it deletes
# them, names them first, and keeps what isn't Longhorn's.
load ../helpers
setup() {
  setup_stubs
  load_script ap-tools
  T=$BATS_TEST_TMPDIR
  STATE_DIR=$T/state STATE_FILE=$T/state/state.env
  LONGHORN_DEFAULT_DATA=$T/var/lib/longhorn
  INSTALL_LOCAL_PATH_PROVISIONER=false PVC_DATA=default KEEP_LONGHORN_DATA=false AP_ASSUME_YES=true
  base_dir=$T WORKING_DIR=$T/ap-install AIR_GAPPED_MODE=0
  mkdir -p "$WORKING_DIR/rke2"
  printf '#!/bin/bash\necho "ARGS $*" >> "$STUB_LOG"\n' > "$WORKING_DIR/rke2/rke2_installer.sh"
  chmod +x "$WORKING_DIR/rke2/rke2_installer.sh"
  remove_ap_host_changes() { :; }
  stub systemctl 'exit 3'   # rke2-server isn't running, unless a test says so
}
longhorn_disk() { # longhorn_disk <folder>: what Longhorn leaves in one of its disks
  mkdir -p "$1/replicas/pvc-1"
  echo data > "$1/replicas/pvc-1/volume-head-000.img"
  echo '{"diskUUID":"x"}' > "$1/longhorn-disk.cfg"
}

@test "the default folder is deleted, and the warning names it and its size" {
  longhorn_disk "$LONGHORN_DEFAULT_DATA"
  mkdir -p "$LONGHORN_DEFAULT_DATA/engine-binaries"
  run run_uninstall_rke2
  [ "$status" -eq 0 ]
  [[ "$output" == *"Longhorn's data on this host is deleted: $LONGHORN_DEFAULT_DATA ("[0-9]*"). KEEP_LONGHORN_DATA=true keeps it."* ]]
  [ ! -e "$LONGHORN_DEFAULT_DATA" ]
}
@test "KEEP_LONGHORN_DATA=true keeps it, and the warning says so" {
  longhorn_disk "$LONGHORN_DEFAULT_DATA"
  KEEP_LONGHORN_DATA=TRUE
  run run_uninstall_rke2
  [ "$status" -eq 0 ]
  [[ "$output" == *"KEEP_LONGHORN_DATA=true: Longhorn's data stays on this host, in $LONGHORN_DEFAULT_DATA"* ]]
  [ -f "$LONGHORN_DEFAULT_DATA/replicas/pvc-1/volume-head-000.img" ]
}
@test "an answer other than yes-destroy deletes nothing" {
  longhorn_disk "$LONGHORN_DEFAULT_DATA"
  AP_ASSUME_YES=false
  run run_uninstall_rke2 <<< "no"
  [ "$status" -eq 1 ]
  [ -f "$LONGHORN_DEFAULT_DATA/longhorn-disk.cfg" ]
  ! called "ARGS uninstall" || false
}
@test "when RKE2's uninstall fails, the data stays" {
  longhorn_disk "$LONGHORN_DEFAULT_DATA"
  printf '#!/bin/bash\nexit 1\n' > "$WORKING_DIR/rke2/rke2_installer.sh"
  set +e
  ( set -e; run_uninstall_rke2 ) > /dev/null   # strict, as ap-tools runs it; 'run' would turn that off
  local rc=$?
  set -e
  [ "$rc" -ne 0 ]
  [ -f "$LONGHORN_DEFAULT_DATA/longhorn-disk.cfg" ]
}
@test "a custom PVC_DATA loses Longhorn's own entries only" {
  PVC_DATA=$T/data/
  longhorn_disk "$T/data"
  head -c 5000000 /dev/zero > "$T/data/big"   # not Longhorn's, so not in the size
  echo mine > "$T/data/mine.txt"; mkdir "$T/data/other"; echo mine > "$T/data/other/f"
  run run_uninstall_rke2
  [ "$status" -eq 0 ]
  [[ "$output" =~ "is deleted: $T/data ("[0-9.]+"K, Longhorn's own files only)" ]]
  [ -f "$T/data/big" ]
  [ ! -e "$T/data/replicas" ]
  [ ! -e "$T/data/longhorn-disk.cfg" ]
  [ "$(cat "$T/data/mine.txt" "$T/data/other/f")" = "mine
mine" ]
}
@test "a custom PVC_DATA that Longhorn never used is left alone" {
  PVC_DATA=$T/data
  mkdir -p "$T/data/replicas"; echo mine > "$T/data/replicas/f"
  run run_uninstall_rke2
  [ "$status" -eq 0 ]
  [[ "$output" == *"No Longhorn data was found on this host."* ]]
  [ -f "$T/data/replicas/f" ]
}
@test "the install records the folder, and uninstall finds it without PVC_DATA" {
  PVC_DATA=$T/data
  record_longhorn_data
  longhorn_disk "$T/data"
  PVC_DATA=default
  record_longhorn_data   # a re-run without PVC_DATA doesn't forget it
  [ "$(state_get AP_LONGHORN_DATA)" = "$T/data" ]
  run run_uninstall_rke2
  [ ! -e "$T/data/replicas" ]
  [ -d "$T/data" ]
  [ -z "$(state_get AP_LONGHORN_DATA)" ]
}
@test "a running cluster's own list of disks is used too" {
  longhorn_disk "$T/disk2"
  stub systemctl 'exit 0'
  stub kubectl "printf '%s\n' '$LONGHORN_DEFAULT_DATA/' '$T/disk2/' '/on/another/node'"
  find_longhorn_data
  [ "${LONGHORN_DATA[*]}" = "$T/disk2" ]
  called "nodes.longhorn.io"
}
@test "on local-path, data kept from an earlier Longhorn cluster isn't touched" {
  longhorn_disk "$LONGHORN_DEFAULT_DATA"
  INSTALL_LOCAL_PATH_PROVISIONER=true
  record_longhorn_data
  [ "$(state_get AP_LONGHORN_DATA)" = none ]
  INSTALL_LOCAL_PATH_PROVISIONER=false   # not set again at uninstall
  run run_uninstall_rke2
  [ -f "$LONGHORN_DEFAULT_DATA/longhorn-disk.cfg" ]
}
@test "KEEP_LONGHORN_DATA=true stops when the data is inside a folder RKE2's uninstall deletes" {
  longhorn_disk "$T/rke2/longhorn"
  KEEP_LONGHORN_DATA=true PVC_DATA=$T/rke2/longhorn RKE2_DATA=$T/rke2/
  run run_uninstall_rke2
  [ "$status" -eq 1 ]
  [[ "$output" == *"can't keep $T/rke2/longhorn: it's inside $T/rke2, which RKE2's uninstall deletes."* ]]
  ! called "ARGS uninstall" || false
  RKE2_DATA=$T/rke   # only the start of the name is the same
  run run_uninstall_rke2
  [ "$status" -eq 0 ]
  [ -f "$T/rke2/longhorn/longhorn-disk.cfg" ]
}
