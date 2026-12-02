#!/usr/bin/env bash
# High-availability test suite for the Aegis multi-site platform.
#
# Runs the full failover/failback demonstration and writes evidence to reports/:
#   reports/ha-test-<timestamp>.log   full console output
#   reports/ha-test-<timestamp>.md    PASS/FAIL/NOT RUN report
#   reports/ha-traffic-<timestamp>.csv  every request a simulated user made during the test
#
# Safe: it only scales the project's Site A Deployment and toggles the project's
# own site-network cut rule; both are always restored on exit.
#
# Usage: ./tests/run-ha-tests.sh            (all tests)
#        SKIP_NETWORK_TEST=1 ./tests/run-ha-tests.sh

# shellcheck source=../scripts/lib.sh
source "$(dirname "$0")/../scripts/lib.sh"
cd "$PROJECT_DIR" || exit 1
need kubectl; need curl; need jq

STAMP=$(date +%Y%m%d-%H%M%S)
mkdir -p reports
LOG="reports/ha-test-$STAMP.log"
REPORT="reports/ha-test-$STAMP.md"
TRAFFIC="reports/ha-traffic-$STAMP.csv"
exec > >(tee "$LOG") 2>&1

FAILOVER_TIMEOUT=30     # seconds allowed for HAProxy to switch to Site B
FAILBACK_TIMEOUT=90     # seconds allowed for pods to start + HAProxy to switch back
declare -a R_ID R_NAME R_RESULT R_DETAIL
traffic_pid=""

record() {  # id name PASS|FAIL|NOT RUN detail
  R_ID+=("$1"); R_NAME+=("$2"); R_RESULT+=("$3"); R_DETAIL+=("$4")
  case $3 in
    PASS) ok   "[$1] $2 - $4" ;;
    FAIL) echo "${C_ERR}[$(ts)] FAIL [$1] $2 - $4${C_OFF}" ;;
    *)    warn "[$1] $2 - NOT RUN: $4" ;;
  esac
}

frontend_site()   { site_id_of "$FRONTEND_URL" 2; }
serving_is()      { [[ $(frontend_site) == "$1" ]]; }
haproxy_is()      { [[ $(haproxy_state "$1") == "$2" ]]; }
netctl_ok()       { sudo -n /usr/local/sbin/aegis-site-netctl status >/dev/null 2>&1; }

restore_everything() {
  [[ -n "$traffic_pid" ]] && kill "$traffic_pid" 2>/dev/null || true
  netctl_ok && sudo -n /usr/local/sbin/aegis-site-netctl restore site-a >/dev/null 2>&1 || true
  kubectl -n site-a scale deploy/aegis-web --replicas="$SITE_REPLICAS" >/dev/null 2>&1 || true
}
trap restore_everything EXIT

# A simulated user requesting the front end 4 times per second for the whole test.
start_traffic() {
  # Timestamps come from bash's $EPOCHREALTIME, not `date +%N`: Ubuntu 26.04's
  # uutils `date` mis-formats sub-second fields (see docs/troubleshooting.md).
  echo "epoch_s,http_code,site" > "$TRAFFIC"
  (
    # The generator must never stop because one request fails: disable errexit here.
    set +e +o pipefail
    trap 'echo "[traffic] generator stopped (signal/exit)" >&2' EXIT
    while true; do
      out=$(curl -s -o /dev/null -D - --max-time 2 -w '%{http_code}' "$FRONTEND_URL/health" 2>/dev/null | tr -d '\r' \
            | awk -F': ' 'tolower($1)=="x-site-id"{s=$2} /^[0-9][0-9][0-9]$/{c=$0} END{printf "%s,%s", (c?c:"000"), (s?s:"none")}')
      echo "$EPOCHREALTIME,$out" >> "$TRAFFIC"
      sleep 0.25
    done
  ) &
  traffic_pid=$!
}

# measure_switch TIMEOUT EXPECTED_SITE -> prints seconds (one decimal) or "timeout"
measure_switch() {
  local start end
  start=$EPOCHREALTIME
  if wait_until "$1" "front end served by $2" serving_is "$2"; then
    end=$EPOCHREALTIME; awk -v a="$start" -v b="$end" 'BEGIN{printf "%.1f", b-a}'
  else
    echo timeout
  fi
}

info "=== Aegis HA test suite - $STAMP ==="
info "Host: $(hostname)  Kubernetes: $(kubectl version -o json 2>/dev/null | jq -r .serverVersion.gitVersion)  Front end: $FRONTEND_URL"
need_cluster

info "Pre-flight: making sure both sites start healthy"
restore_everything
kubectl -n site-a rollout status deploy/aegis-web --timeout=120s >/dev/null
wait_until 30 "site-a UP in HAProxy" haproxy_is site-a UP || true
start_traffic

# ---- T1/T2: each site individually ------------------------------------------
for s in "${SITES[@]}"; do
  id=$([[ $s == site-a ]] && echo T1 || echo T2)
  url="http://${SITE_ENDPOINT[$s]}"
  answered=$(site_id_of "$url")
  body=$(curl -s --max-time 3 "$url/health" || true)
  if [[ $answered == "$s" && $(jq -r .status <<<"$body" 2>/dev/null) == ok ]]; then
    record "$id" "$s endpoint $url/health" PASS "HTTP 200, status=ok, answered by $answered"
  else
    record "$id" "$s endpoint $url/health" FAIL "answered by '$answered', body: ${body:-<none>}"
  fi
done

# ---- T3: front end -------------------------------------------------------------
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$FRONTEND_URL/")
css=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$FRONTEND_URL/static/style.css")
info_json=$(curl -s --max-time 3 "$FRONTEND_URL/api/info" || true)
if [[ $code == 200 && $css == 200 ]] && jq -e .site_id <<<"$info_json" >/dev/null 2>&1; then
  record T3 "Front end $FRONTEND_URL" PASS "GET / -> 200, stylesheet -> 200, /api/info -> $(jq -c '{site_id,pod}' <<<"$info_json")"
else
  record T3 "Front end $FRONTEND_URL" FAIL "GET / -> $code, /static/style.css -> $css"
fi

# ---- T4: which site is serving --------------------------------------------------
serving=$(frontend_site)
states="site-a=$(haproxy_state site-a), site-b=$(haproxy_state site-b)"
if [[ $serving == site-a ]] && haproxy_is site-a UP && haproxy_is site-b UP; then
  record T4 "Normal operation: primary serves" PASS "served by $serving; HAProxy: $states"
else
  record T4 "Normal operation: primary serves" FAIL "served by $serving; HAProxy: $states"
fi

# ---- T5-T7: workload failure of Site A -----------------------------------------
info "Simulating Site A WORKLOAD failure (scale site-a/aegis-web to 0)"
kubectl -n site-a scale deploy/aegis-web --replicas=0
t=$(measure_switch "$FAILOVER_TIMEOUT" site-b)
if [[ $t != timeout ]] && wait_until 10 "site-a DOWN in HAProxy" haproxy_is site-a DOWN; then
  record T5 "Proxy detects Site A failure and fails over" PASS "front end switched to site-b in ${t}s; HAProxy site-a=$(haproxy_state site-a)"
else
  record T5 "Proxy detects Site A failure and fails over" FAIL "switch=$t; HAProxy site-a=$(haproxy_state site-a)"
fi

page=$(curl -s --max-time 3 "$FRONTEND_URL/" || true)
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$FRONTEND_URL/")
if [[ $code == 200 && $page == *"Site B"* && $(frontend_site) == site-b ]]; then
  record T6 "App reachable during outage, identifies Site B" PASS "GET / -> 200, page shows 'Site B', X-Site-Id=site-b"
else
  record T6 "App reachable during outage, identifies Site B" FAIL "GET / -> $code, X-Site-Id=$(frontend_site)"
fi

info "Restoring Site A workload (scale to $SITE_REPLICAS)"
kubectl -n site-a scale deploy/aegis-web --replicas="$SITE_REPLICAS"
t=$(measure_switch "$FAILBACK_TIMEOUT" site-a)
if [[ $t != timeout ]] && haproxy_is site-a UP; then
  record T7 "Site A recovery and automatic failback" PASS "front end back on site-a ${t}s after restore (includes pod start-up)"
else
  record T7 "Site A recovery and automatic failback" FAIL "failback=$t; HAProxy site-a=$(haproxy_state site-a)"
fi

# ---- T8: network (site link) outage of Site A -----------------------------------
if [[ "${SKIP_NETWORK_TEST:-0}" == 1 ]]; then
  record T8 "Site A network outage failover/failback" "NOT RUN" "skipped by SKIP_NETWORK_TEST=1"
elif ! netctl_ok; then
  record T8 "Site A network outage failover/failback" "NOT RUN" "helper /usr/local/sbin/aegis-site-netctl not available via sudo -n (run ./scripts/bootstrap-host.sh)"
else
  info "Simulating Site A NETWORK outage (drop all traffic to 172.16.10.0/24; pods keep running)"
  sudo -n /usr/local/sbin/aegis-site-netctl cut site-a
  t1=$(measure_switch "$FAILOVER_TIMEOUT" site-b)
  pods=$(kubectl -n site-a get pods -l app.kubernetes.io/name=aegis-web --no-headers 2>/dev/null | grep -c Running || true)
  sudo -n /usr/local/sbin/aegis-site-netctl restore site-a
  t2=$(measure_switch "$FAILBACK_TIMEOUT" site-a)
  if [[ $t1 != timeout && $t2 != timeout ]]; then
    record T8 "Site A network outage failover/failback" PASS "failover ${t1}s (Site A pods still running: $pods), failback ${t2}s after link restore"
  else
    record T8 "Site A network outage failover/failback" FAIL "failover=$t1 failback=$t2"
  fi
fi

# ---- T9: site isolation (network policies) --------------------------------------
probe() {  # namespace target-ip [port] -> exit 0 if the TCP connection succeeded
  local ns=$1 ip=$2 port=${3:-8080} name="isolation-probe-$RANDOM"
  kubectl -n "$ns" run "$name" --quiet --rm -i --restart=Never --image=localhost/aegis-web:1.0.1 \
    --image-pull-policy=Never --pod-running-timeout=60s --overrides="$(cat <<JSON
{"spec":{"automountServiceAccountToken":false,
 "securityContext":{"runAsNonRoot":true,"runAsUser":10001,"seccompProfile":{"type":"RuntimeDefault"}},
 "containers":[{"name":"$name","image":"localhost/aegis-web:1.0.1","imagePullPolicy":"Never",
  "command":["python3","-c","import socket,sys\ntry:\n  socket.create_connection(('$ip',$port),timeout=3); print('CONNECTED'); sys.exit(0)\nexcept Exception as e:\n  print('BLOCKED', e); sys.exit(1)"],
  "resources":{"requests":{"cpu":"10m","memory":"16Mi"},"limits":{"cpu":"100m","memory":"48Mi"}},
  "securityContext":{"allowPrivilegeEscalation":false,"readOnlyRootFilesystem":true,"capabilities":{"drop":["ALL"]}}}]}}
JSON
)" 2>&1
}
pod_ip=$(kubectl -n site-a get pods -l app.kubernetes.io/name=aegis-web -o jsonpath='{.items[0].status.podIP}')
host_ok=$(curl -s --max-time 3 "http://$pod_ip:8080/health" | jq -r .status 2>/dev/null || true)
from_b=$(probe site-b "$pod_ip" || true)
from_default=$(probe default "$pod_ip" || true)
# Positive control: the same probe CAN connect to an unrestricted service (cluster DNS, TCP 53),
# so a BLOCKED result above is caused by the site network policies, not by the probe itself.
dns_ip=$(kubectl -n kube-system get svc kube-dns -o jsonpath='{.spec.clusterIP}')
control=$(probe default "$dns_ip" 53 || true)
info "probe default -> kube-dns $dns_ip:53 (control): $(grep -m1 -E 'CONNECTED|BLOCKED' <<<"$control")"
info "probe site-b -> $pod_ip:8080: $(grep -m1 -E 'CONNECTED|BLOCKED' <<<"$from_b")"
info "probe default -> $pod_ip:8080: $(grep -m1 -E 'CONNECTED|BLOCKED' <<<"$from_default")"
if [[ $host_ok == ok && $from_b == *BLOCKED* && $from_default == *BLOCKED* && $control == *CONNECTED* ]]; then
  record T9 "Site isolation (network policies)" PASS "host->site-a pod allowed; site-b pod->site-a pod BLOCKED; other-namespace pod->site-a BLOCKED; control probe->kube-dns CONNECTED"
else
  record T9 "Site isolation (network policies)" FAIL "host=$host_ok site-b=$(grep -m1 -E 'CONNECTED|BLOCKED' <<<"$from_b") default=$(grep -m1 -E 'CONNECTED|BLOCKED' <<<"$from_default") control=$(grep -m1 -E 'CONNECTED|BLOCKED' <<<"$control")"
fi

# ---- T10: user-visible availability during the whole test -----------------------
if kill -0 "$traffic_pid" 2>/dev/null; then info "traffic generator ran for the whole test"; else warn "traffic generator died early"; fi
kill "$traffic_pid" 2>/dev/null || true; wait "$traffic_pid" 2>/dev/null || true; traffic_pid=""
# gap = longest time between two consecutive successful responses (what a user would notice)
read -r total good bad a_cnt b_cnt gap < <(awk -F, 'NR>1{n++; if($2==200){g++; if(last && $1-last>gap) gap=$1-last; last=$1} else b++; if($3=="site-a")a++; if($3=="site-b")bb++}
  END{printf "%d %d %d %d %d %.1f\n", n, g, b, a, bb, gap}' "$TRAFFIC")
avail=$(awk -v g="$good" -v n="$total" 'BEGIN{printf "%.2f", n? 100*g/n : 0}')
detail="$total requests (one every ~0.25 s, 2 s client timeout): $good OK ($avail%), $bad failed; longest gap between successful responses ${gap}s; served by site-a=$a_cnt, site-b=$b_cnt"
if (( total > 0 && b_cnt > 0 && a_cnt > 0 )) && awk -v a="$avail" 'BEGIN{exit !(a>=90)}'; then
  record T10 "Continuous user traffic during failover/failback" PASS "$detail"
else
  record T10 "Continuous user traffic during failover/failback" FAIL "$detail"
fi

# ---- Report ------------------------------------------------------------------------
pass=0; fail=0; notrun=0
for r in "${R_RESULT[@]}"; do case $r in PASS) ((++pass));; FAIL) ((++fail));; *) ((++notrun));; esac; done
overall=$([[ $fail == 0 ]] && echo PASS || echo FAIL)
{
  echo "# HA test report - $STAMP"
  echo
  echo "- Host: \`$(hostname)\`, Kubernetes \`$(kubectl version -o json 2>/dev/null | jq -r .serverVersion.gitVersion)\`, HAProxy \`$(haproxy -v 2>/dev/null | head -1 | awk '{print $3}')\`"
  echo "- Front end: \`$FRONTEND_URL\`  Site A: \`http://${SITE_ENDPOINT[site-a]}\`  Site B: \`http://${SITE_ENDPOINT[site-b]}\`"
  echo "- Result: **$overall** - $pass passed, $fail failed, $notrun not run"
  echo "- Evidence: \`$LOG\`, traffic samples \`$TRAFFIC\`"
  echo
  echo "| ID | Test | Result | Detail |"
  echo "|----|------|--------|--------|"
  for i in "${!R_ID[@]}"; do
    echo "| ${R_ID[$i]} | ${R_NAME[$i]} | **${R_RESULT[$i]}** | ${R_DETAIL[$i]//|/\\|} |"
  done
  echo
  echo "## What this test does not prove"
  echo
  echo "Both sites run on one VMware VM and one K3s node. These tests prove failover when the"
  echo "Site A *workload* fails and when the Site A *site network* is cut. They do not prove"
  echo "survival of a host, hypervisor or physical data-centre failure, and HAProxy itself is a"
  echo "single instance (single point of failure). See docs/limitations.md."
} > "$REPORT"

info "=== $overall: $pass passed, $fail failed, $notrun not run ==="
info "Report: $REPORT"
[[ $overall == PASS ]]
