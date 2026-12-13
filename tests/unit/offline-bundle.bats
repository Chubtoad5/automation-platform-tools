#!/usr/bin/env bats
# Spec 34. F4: ap-offline.tar.gz carried SeaweedFS's logs, which hold its password and S3 keys. F5: install velero, install
# monitoring and upgrade rke2 didn't unpack the bundle's RKE2 files, so they went online or used the previous bundle's.
load ../helpers
setup() {
  setup_stubs
  load_script ap-tools
  base_dir=$BATS_TEST_TMPDIR/b WORKING_DIR=$BATS_TEST_TMPDIR/b/ap-install
  mkdir -p "$WORKING_DIR/rke2" "$WORKING_DIR/ap-utilities/swfs"
  DEBUG=1 REGISTRY_MODE=0 PUSH_MODE=0 AIR_GAPPED_MODE=1
}
@test "F4: the bundle has SeaweedFS's files, but none of its logs" {
  generate_bundle_licenses() { mkdir -p "$base_dir/LICENSES"; }
  cp "$BATS_TEST_DIRNAME/../../ap-tools" "$base_dir/ap-tools"; SCRIPT_PATH=$base_dir/ap-tools
  for f in swfs-save.tar.gz install-seaweedfs seaweedfs-install.log seaweedfs-uninstall.log; do echo x > "$WORKING_DIR/ap-utilities/swfs/$f"; done
  create_offline_prep_archive
  run tar tzf "$base_dir/ap-offline.tar.gz"
  [[ "$output" == *"ap-install/ap-utilities/swfs/swfs-save.tar.gz"* ]]
  [[ "$output" == *"ap-install/ap-utilities/swfs/install-seaweedfs"* ]]
  [[ "$output" != *".log"* ]]
}
bundle() { # the new bundle's RKE2 files, over those of an older one
  local src=$BATS_TEST_TMPDIR/src
  mkdir -p "$src/rke2-install"
  echo new > "$src/rke2-install/version"; echo 1 > "$src/rke2-save-version.txt"
  tar czf "$WORKING_DIR/rke2/rke2-save.tar.gz" -C "$src" rke2-install rke2-save-version.txt
  mkdir -p "$WORKING_DIR/rke2/rke2-install"; echo old > "$WORKING_DIR/rke2/rke2-install/version"
  printf '#!/bin/bash\necho "ARGS $* files=$(cat rke2-install/version) sentinel=$(ls rke2-save-version.txt 2>/dev/null)" >> "$STUB_LOG"\n' > "$WORKING_DIR/rke2/rke2_installer.sh"
  chmod +x "$WORKING_DIR/rke2/rke2_installer.sh"
}
@test "F5: install velero works from the bundle that's there" {
  bundle
  run_install_velero
  called "ARGS install velero files=new sentinel=rke2-save-version.txt"
}
@test "F5: install monitoring too" {
  bundle
  MONITORING_HOST=mon.example
  resolve_prometheus_storage_class() { :; }
  run_install_monitoring
  called "ARGS install monitoring files=new sentinel=rke2-save-version.txt"
}
@test "F5: upgrade rke2 too" {
  bundle
  UPGRADE_TYPE=server UPGRADE_VERSION=v1.36.7+rke2r1
  run_upgrade_rke2
  called "ARGS upgrade server v1.36.7+rke2r1 files=new sentinel=rke2-save-version.txt"
}
@test "F5: without rke2-save.tar.gz they stop and say what to do, and online nothing is unpacked" {
  run unpack_rke2_bundle
  [ "$status" -eq 1 ]
  [[ "$output" == *"Extract ap-offline.tar.gz again."* ]]
  AIR_GAPPED_MODE=0
  run unpack_rke2_bundle
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
