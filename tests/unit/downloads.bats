#!/usr/bin/env bats
# Spec 34, F9: downloads are tried three times, and the pod check looks at the pods before the clock.
load ../helpers
setup() {
  setup_stubs
  load_script ap-tools
  stub sleep
  N=$BATS_TEST_TMPDIR/n; echo 0 > "$N"
  flaky() { local n; n=$(cat "$N"); echo $((n + 1)) > "$N"; [ "$n" -ge "$FAILS" ]; }
}
@test "a download that fails twice works on the third try" {
  FAILS=2
  run retry_download "the chart" flaky
  [ "$status" -eq 0 ]
  [ "$(cat "$N")" = 3 ]
  [[ "$output" == *"Couldn't download the chart (try 1 of 3)"*"(try 2 of 3)"* ]]
  [ "$(grep -c '^sleep 10' "$STUB_LOG")" = 2 ]
}
@test "after three tries it stops, with no last wait" {
  FAILS=99
  run retry_download "the chart" flaky
  [ "$status" -eq 1 ]
  [ "$(cat "$N")" = 3 ]
  [[ "$output" == *"Error: couldn't download the chart after 3 tries."* ]]
  [ "$(grep -c '^sleep' "$STUB_LOG")" = 2 ]
}
@test "a sub-tool's script is fetched again after a failed try" {
  AIR_GAPPED_MODE=0
  stub curl 'n=$(cat '"$N"'); echo $((n + 1)) > '"$N"'; [ "$n" -ge 1 ] || exit 22
prev=""; for a in "$@"; do [ "$prev" = "-o" ] && echo "#!/bin/bash" > "$a"; prev=$a; done'
  run fetch_subtool "$BATS_TEST_TMPDIR/x.sh" https://example.invalid/x.sh v1.0.0
  [ "$status" -eq 0 ]
  [ -x "$BATS_TEST_TMPDIR/x.sh" ]
}
@test "every chart and tool download that can stop an install is tried again" {
  # A plain curl -f or helm pull or helm repo in ap-tools is one that isn't. k9s and the log collector may fail.
  run bash -c 'grep -nE "curl -[a-z]*f|/helm (pull|repo)" "$1" | grep -vE "retry_download|^[0-9]+: *#|k9s|kb_000216838"' _ "$BATS_TEST_DIRNAME/../../ap-tools"
  [ -z "$output" ] || { echo "$output"; false; }
}
@test "pods that are ready when the time is up count as ready" {
  stub kubectl 'case "$*" in *--no-headers) echo "p 1/1 Running 0 5m" ;; esac'
  stub date 'n=$(cat '"$N"'); echo $((n + 301)) > '"$N"'; echo "$n"'
  run check_namespace_pods_ready metallb-system
  [ "$status" -eq 0 ]
  [[ "$output" == *"All pods are ready"* ]]
}
@test "pods that still aren't ready when the time is up fail" {
  stub kubectl 'case "$*" in *--no-headers) echo "p 0/1 Pending 0 5m" ;; esac'
  stub date 'n=$(cat '"$N"'); echo $((n + 301)) > '"$N"'; echo "$n"'
  run check_namespace_pods_ready metallb-system
  [ "$status" -eq 1 ]
  [[ "$output" == *"Timeout reached after 300 seconds"* ]]
}
@test "a chart is installed from the file that came, whatever way its version was written" {
  WORKING_DIR=$BATS_TEST_TMPDIR/w; mkdir -p "$WORKING_DIR/ap-utilities/helm/metallb"
  touch "$WORKING_DIR/ap-utilities/helm/metallb/metallb-0.14.0.tgz"
  # helm is called by its full path, so the stub stands in for the whole download
  retry_download() { touch "$WORKING_DIR/ap-utilities/helm/metallb/metallb-0.15.3.tgz"; }
  fetch_chart metallb/metallb v0.15.3 metallb
  [ "$CHART_FILE" = "$WORKING_DIR/ap-utilities/helm/metallb/metallb-0.15.3.tgz" ]
  retry_download() { :; }
  run fetch_chart metallb/metallb v0.15.3 metallb
  [ "$status" -eq 1 ]
}
