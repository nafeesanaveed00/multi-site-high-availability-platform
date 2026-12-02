#!/usr/bin/env bash
# Captures the report screenshots from the LIVE platform into docs/screenshots/.
#   * terminal figures: the real command is executed and its real output rendered
#     to PNG (scripts/render-terminal.py) - the command is shown in the image;
#   * browser figures: headless Firefox screenshots of the real pages.
# It runs a real failover/failback (and a network cut) and restores Site A at the end.
#
# Usage: ./scripts/capture-evidence.sh
source "$(dirname "$0")/lib.sh"
cd "$PROJECT_DIR" || exit 1
need firefox; need_cluster

OUT=docs/screenshots
mkdir -p "$OUT"
PROFILE="$HOME/aegis-ff-profile"          # snap Firefox can only write to non-hidden home paths
SHOTS="$HOME/aegis-ff-shots"
mkdir -p "$PROFILE" "$SHOTS"
trap 'kubectl -n site-a scale deploy/aegis-web --replicas=$SITE_REPLICAS >/dev/null 2>&1; sudo -n /usr/local/sbin/aegis-site-netctl restore site-a >/dev/null 2>&1; rm -rf "$PROFILE" "$SHOTS"' EXIT

term() {   # term FILE "command"  -> runs command in bash, renders output
  local file=$1 cmd=$2
  info "terminal: $file  <- $cmd"
  # a failing command is shown with its real exit status instead of aborting the capture
  bash -c "source scripts/lib.sh >/dev/null; set +e; $cmd; rc=\$?; (( rc )) && echo \"[exit status \$rc]\"; exit 0" 2>&1 \
    | ./scripts/render-terminal.py --cmd "$cmd" --out "$OUT/$file"
}
browser() {  # browser FILE URL [height]
  local file=$1 url=$2 h=${3:-900}
  info "browser:  $file  <- $url"
  timeout 90 firefox --headless --no-remote --profile "$PROFILE" --window-size="1280,$h" \
    --screenshot "$SHOTS/$file" "$url" >/dev/null 2>&1
  mv "$SHOTS/$file" "$OUT/$file"
}
wait_site() { wait_until 40 "front end on $1" bash -c "source scripts/lib.sh; [[ \$(site_id_of \$FRONTEND_URL) == $1 ]]"; }

# --- environment and build -------------------------------------------------------
term 01-environment-check.png      "./scripts/check-prereqs.sh"
term 02-repository-structure.png   "find . -maxdepth 2 -not -path './.git*' -not -path './terraform/.terraform*' -not -path './docs/screenshots/*' | sort | column -c 130"
term 03-ansible-host-automation.png "grep -h -A2 'PLAY RECAP' reports/bootstrap-*.log"
term 04-site-networks.png          "ip -br addr show | grep ha-site; ip route | grep 172.16"
term 05-firewall-ufw.png           "sed -n '/TASK \\[firewall : Show firewall status\\]/,/^\$/p' \$(ls reports/bootstrap-*.log | tail -1)"
term 06-kubernetes-cluster.png     "kubectl get nodes -o wide; echo; kubectl get ns --show-labels | grep -E 'NAME|site-'"
term 07-terraform-no-drift.png     "terraform -chdir=terraform plan -input=false -no-color -var kubeconfig_path=\$KUBECONFIG | tail -n 4"
term 08-platform-status.png        "./scripts/status.sh"
term 09-pod-security-context.png   "kubectl -n site-a get pod -l app.kubernetes.io/name=aegis-web -o jsonpath='{.items[0].spec.securityContext}{\"\\n\"}{.items[0].spec.containers[0].securityContext}{\"\\n\"}{.items[0].spec.containers[0].resources}{\"\\n\"}' | jq .; kubectl -n site-a get networkpolicy,resourcequota"

# --- normal operation -----------------------------------------------------------
browser 10-app-site-a.png      "$FRONTEND_URL/"
browser 11-about-page.png      "$FRONTEND_URL/about" 1000
term    12-health-endpoints.png "curl -s $FRONTEND_URL/health; curl -s http://172.16.10.10/health; curl -s http://172.16.20.10/health; curl -sI $FRONTEND_URL/ | grep -iE '^HTTP|x-site-id'"
browser 13-haproxy-stats-normal.png "http://127.0.0.1:8404/stats" 700

# --- workload failover / failback ------------------------------------------------
term    14-failover-watch.png "( sleep 3; ./scripts/simulate-failure.sh site-a fail >/dev/null 2>&1; sleep 9; ./scripts/simulate-failure.sh site-a restore >/dev/null 2>&1 ) & for i in \$(seq 1 34); do printf '%s  ' \$(date +%T); r=\$(curl -s -m 2 $FRONTEND_URL/api/info | jq -r '.site_name + \"  pod=\" + .pod' 2>/dev/null); echo \"\${r:-no answer}\"; sleep 0.75; done; wait"
wait_site site-a
term    15-simulate-failure.png "./scripts/simulate-failure.sh site-a fail"
wait_site site-b; sleep 1
browser 16-haproxy-stats-site-a-down.png "http://127.0.0.1:8404/stats" 700
browser 17-app-served-by-site-b.png "$FRONTEND_URL/"
term    18-status-during-failure.png "./scripts/status.sh | tail -n 9"
term    19-restore-site-a.png "./scripts/simulate-failure.sh site-a restore"
wait_site site-a; sleep 2
browser 20-app-failback-site-a.png "$FRONTEND_URL/"

# --- network cut -----------------------------------------------------------------
term    21-network-cut.png "./scripts/simulate-failure.sh site-a fail --mode network; sleep 7; kubectl -n site-a get pods; ./scripts/status.sh | tail -n 9; ./scripts/simulate-failure.sh site-a restore --mode network"
wait_site site-a

# --- automated tests, rebuild, validation ----------------------------------------
term    22-rebuild-and-ha-tests.png "ASSUME_YES=1 ./scripts/rebuild.sh 2>&1 | grep -E 'Removing|Destroy complete|created|OK   |FAIL|===|probe'"
term    23-validation-report.png "./scripts/validate.sh 2>&1 | grep -E 'OK|FAIL|NOT RUN|Summary'"

ok "Screenshots written to $OUT/"
ls -1 "$OUT"
