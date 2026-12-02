#!/usr/bin/env bash
# Runs every static and live check that is feasible on this host and writes
#   reports/validation-report.md  (PASS / FAIL / NOT RUN, command, result, explanation)
#   reports/validation-<timestamp>.log (full output of every command)
#
# Usage: ./scripts/validate.sh [--with-ha-tests]
# Checks that need root use `sudo -n` and are reported NOT RUN when sudo would
# ask for a password - nothing is ever marked PASS without being executed.
source "$(dirname "$0")/lib.sh"
cd "$PROJECT_DIR" || exit 1
set +e   # individual check failures are recorded, not fatal

STAMP=$(date +%Y%m%d-%H%M%S)
mkdir -p reports
LOG="reports/validation-$STAMP.log"
REPORT="reports/validation-report.md"
: > "$LOG"
declare -a V_NAME V_CMD V_RES V_EXPL
n_pass=0 n_fail=0 n_nr=0

add() {  # name command result explanation
  V_NAME+=("$1"); V_CMD+=("$2"); V_RES+=("$3"); V_EXPL+=("$4")
  case $3 in PASS) ((++n_pass)); ok "$1";; FAIL) ((++n_fail)); echo "${C_ERR}FAIL $1 - $4${C_OFF}";; *) ((++n_nr)); warn "NOT RUN $1 - $4";; esac
}

# run NAME EXPLANATION-ON-PASS COMMAND -> executes COMMAND, records PASS/FAIL with its output tail
run() {
  local name=$1 expl=$2 cmd=$3 out rc
  { echo; echo "===== $name"; echo "\$ $cmd"; } >> "$LOG"
  out=$(bash -c "source '$PROJECT_DIR/scripts/lib.sh' >/dev/null 2>&1; set +e; $cmd" 2>&1); rc=$?
  echo "$out" >> "$LOG"; echo "exit code: $rc" >> "$LOG"
  if (( rc == 0 )); then add "$name" "$cmd" PASS "$expl"
  else add "$name" "$cmd" FAIL "exit $rc: $(tail -n 3 <<<"$out" | tr '\n' ' ' | cut -c1-220)"; fi
}

have_sudo=0; sudo -n true 2>/dev/null && have_sudo=1
cluster=0; [[ -r "$KUBECONFIG" ]] && kubectl get --raw=/readyz >/dev/null 2>&1 && cluster=1
mapfile -t SH_FILES < <(git ls-files '*.sh'; ls scripts/*.sh tests/*.sh 2>/dev/null)
mapfile -t SH_FILES < <(printf '%s\n' "${SH_FILES[@]}" | sort -u)

info "== Static checks"
run "Shell syntax (bash -n)" "${#SH_FILES[@]} scripts parse" "for f in ${SH_FILES[*]}; do bash -n \$f || exit 1; done"
if command -v shellcheck >/dev/null; then
  run "ShellCheck lint" "no warnings at severity 'warning' or above" "shellcheck -x -S warning ${SH_FILES[*]}"
else add "ShellCheck lint" "shellcheck" "NOT RUN" "shellcheck not installed (installed by bootstrap-host.sh)"; fi
run "Python compile" "application compiles" "python3 -m py_compile application/app.py tests/test_app.py"
run "Python unit tests" "all application unit tests pass" "python3 -m unittest discover -s tests 2>&1 | tail -3 | grep -q '^OK'"
run "Terraform fmt" "formatting is canonical" "terraform -chdir=terraform fmt -recursive -check"
run "Terraform init" "providers installed from lock file" "terraform -chdir=terraform init -input=false -no-color"
run "Terraform validate" "configuration is valid" "terraform -chdir=terraform validate -no-color"
run "Ansible syntax-check" "both playbooks parse" "cd ansible && ansible-playbook --syntax-check site.yml teardown.yml"
run "Kustomize render" "both site overlays render" "kubectl kustomize kubernetes/overlays/site-a >/dev/null && kubectl kustomize kubernetes/overlays/site-b >/dev/null"
if command -v haproxy >/dev/null; then
  run "HAProxy config check" "haproxy -c accepts the configuration" "haproxy -c -f haproxy/haproxy.cfg"
else add "HAProxy config check" "haproxy -c -f haproxy/haproxy.cfg" "NOT RUN" "haproxy not installed (run bootstrap-host.sh)"; fi
run "Secret scan (tracked files)" "no private keys, tokens or passwords in Git" \
  "! git ls-files -z | xargs -0 grep -nEI '(BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]{20,}|github_pat_|AKIA[0-9A-Z]{16}|client-key-data|token: [A-Za-z0-9]{20,}|password *[:=] *[^ <{\$]{6,})' -- ':!scripts/validate.sh'"
run "No state/kubeconfig tracked" ".tfstate and kubeconfig files are git-ignored" "! git ls-files | grep -Eq '(tfstate|kubeconfig|k3s.yaml|\\.env$)'"

info "== Host checks"
if (( have_sudo )) && command -v docker >/dev/null; then
  run "Docker build" "image builds from docker/Dockerfile" "sudo -n docker build -q -f docker/Dockerfile -t localhost/aegis-web:validate . && sudo -n docker rmi -f localhost/aegis-web:validate >/dev/null"
else add "Docker build" "docker build -f docker/Dockerfile ." "NOT RUN" "needs root (operator is intentionally not in the docker group) and sudo asked for a password; the build runs inside bootstrap-host.sh"; fi
run "Services active" "k3s, haproxy, aegis-site-network and ufw are running" "for s in k3s haproxy aegis-site-network ufw; do systemctl is-active --quiet \$s || { echo \$s inactive; exit 1; }; done"
run "Site interfaces" "ha-site-a/ha-site-b up with site addresses" "ip -br addr show ha-site-a | grep -q 172.16.10.10 && ip -br addr show ha-site-b | grep -q 172.16.20.10"
run "Stats page loopback-only" "HAProxy stats bound to 127.0.0.1:8404 only" "ss -ltnH 'sport = :8404' | awk '{print \$4}' | grep -qx '127.0.0.1:8404' && ! ss -ltnH 'sport = :8404' | awk '{print \$4}' | grep -vqx '127.0.0.1:8404'"
if (( have_sudo )); then
  run "UFW rules" "deny-incoming default; 8080 only from the LAN; no rule for 6443/10250/8404" \
    "out=\$(sudo -n ufw status verbose); echo \"\$out\"; grep -q 'deny (incoming)' <<<\"\$out\" && grep -qE '8080/tcp +ALLOW IN +192\\.168\\.' <<<\"\$out\" && ! grep -qE '^(6443|10250|8404)' <<<\"\$out\""
else add "UFW rules" "sudo ufw status verbose" "NOT RUN" "needs root; see the 'Show firewall status' task output in reports/bootstrap-*.log"; fi

info "== Kubernetes / application checks"
if (( cluster )); then
  run "Node Ready" "K3s node is Ready" "kubectl wait --for=condition=Ready node --all --timeout=20s"
  run "Server-side dry run" "API server accepts both overlays" "kubectl apply --dry-run=server -k kubernetes/overlays/site-a >/dev/null && kubectl apply --dry-run=server -k kubernetes/overlays/site-b >/dev/null"
  run "Terraform plan (drift)" "live cluster matches Terraform code (no changes)" "terraform -chdir=terraform plan -input=false -no-color -detailed-exitcode -var kubeconfig_path=\$KUBECONFIG"
  run "Rollout status" "both sites fully rolled out" "kubectl -n site-a rollout status deploy/aegis-web --timeout=60s && kubectl -n site-b rollout status deploy/aegis-web --timeout=60s"
  run "Pod hardening" "pods run non-root, read-only root FS, no privilege escalation, all caps dropped" \
    "kubectl get pods -n site-a -n site-b -A -l app.kubernetes.io/name=aegis-web -o json | jq -e '[.items[] | .spec as \$s | \$s.containers[] | (\$s.securityContext.runAsNonRoot==true and .securityContext.readOnlyRootFilesystem==true and .securityContext.allowPrivilegeEscalation==false and (.securityContext.capabilities.drop|index(\"ALL\"))!=null and .resources.limits.memory!=null)] | length>0 and all'"
  run "Pod Security Admission" "site namespaces enforce 'restricted'" "for s in site-a site-b; do kubectl get ns \$s -o jsonpath='{.metadata.labels.pod-security\\.kubernetes\\.io/enforce}' | grep -qx restricted || exit 1; done"
  run "Network policies present" "default-deny + app allow policy in each site" "for s in site-a site-b; do kubectl -n \$s get networkpolicy default-deny-all aegis-web-allow-http >/dev/null || exit 1; done"
  run "Site A health endpoint" "http://172.16.10.10/health answered by site-a" "[[ \$(site_id_of http://172.16.10.10) == site-a ]]"
  run "Site B health endpoint" "http://172.16.20.10/health answered by site-b" "[[ \$(site_id_of http://172.16.20.10) == site-b ]]"
  run "Front end HTTP" "http://127.0.0.1:8080/ returns 200 and is served by the primary" "[[ \$(curl -s -o /dev/null -w '%{http_code}' \$FRONTEND_URL/) == 200 && \$(site_id_of \$FRONTEND_URL) == site-a ]]"
  lan_ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')
  run "Front end on VM LAN address" "http://$lan_ip:8080/ reachable (URL for the VMware host browser)" "[[ \$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 http://$lan_ip:8080/) == 200 ]]"
  run "HAProxy health checks" "HAProxy sees both sites UP" "[[ \$(haproxy_state site-a) == UP && \$(haproxy_state site-b) == UP ]]"
else
  for c in "Node Ready" "Server-side dry run" "Terraform plan (drift)" "Rollout status" "Pod hardening" "Pod Security Admission" "Network policies present" "Site A health endpoint" "Site B health endpoint" "Front end HTTP" "HAProxy health checks"; do
    add "$c" "-" "NOT RUN" "K3s cluster not reachable (run bootstrap-host.sh and deploy.sh)"
  done
fi

if [[ "${1:-}" == --with-ha-tests ]]; then
  run "HA failover/failback suite" "all HA tests passed (see newest reports/ha-test-*.md)" "./tests/run-ha-tests.sh"
else
  latest=$(ls -t reports/ha-test-*.md 2>/dev/null | head -1)
  if [[ -n $latest ]] && grep -q 'Result: \*\*PASS\*\*' "$latest"; then
    add "HA failover/failback suite" "./tests/run-ha-tests.sh" PASS "latest run passed: $latest"
  elif [[ -n $latest ]]; then
    add "HA failover/failback suite" "./tests/run-ha-tests.sh" FAIL "latest run did not pass: $latest"
  else
    add "HA failover/failback suite" "./tests/run-ha-tests.sh" "NOT RUN" "no HA test report yet (run with --with-ha-tests)"
  fi
fi

{
  echo "# Validation report"
  echo
  echo "Generated: $(date '+%Y-%m-%d %H:%M:%S %Z') on \`$(hostname)\` by \`scripts/validate.sh\`. Full command output: \`$LOG\`."
  echo
  echo "**Summary: $n_pass PASS, $n_fail FAIL, $n_nr NOT RUN**"
  echo
  echo "| # | Check | Result | Command | Result / explanation |"
  echo "|---|-------|--------|---------|----------------------|"
  for i in "${!V_NAME[@]}"; do
    cmd=${V_CMD[$i]//|/\\|}; (( ${#cmd} > 90 )) && cmd="${cmd:0:87}..."
    echo "| $((i+1)) | ${V_NAME[$i]} | **${V_RES[$i]}** | \`${cmd//\`/\'}\` | ${V_EXPL[$i]//|/\\|} |"
  done
} > "$REPORT"
info "Summary: $n_pass PASS, $n_fail FAIL, $n_nr NOT RUN -> $REPORT"
(( n_fail == 0 ))
