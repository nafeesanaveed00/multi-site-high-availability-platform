# Validation report

Generated: 2026-12-02 18:34:47 PKT on `nafeesa-VMware-Virtual-Platform` by `scripts/validate.sh`. Full command output: `reports/validation-20261202-183409.log`.

**Summary: 30 PASS, 0 FAIL, 0 NOT RUN**

| # | Check | Result | Command | Result / explanation |
|---|-------|--------|---------|----------------------|
| 1 | Shell syntax (bash -n) | **PASS** | `for f in scripts/bootstrap-host.sh scripts/check-prereqs.sh scripts/deploy.sh scripts/l...` | 10 scripts parse |
| 2 | ShellCheck lint | **PASS** | `shellcheck -x -S warning scripts/bootstrap-host.sh scripts/check-prereqs.sh scripts/dep...` | no warnings at severity 'warning' or above |
| 3 | Python compile | **PASS** | `python3 -m py_compile application/app.py tests/test_app.py` | application compiles |
| 4 | Python unit tests | **PASS** | `python3 -m unittest discover -s tests 2>&1 \| tail -3 \| grep -q '^OK'` | all application unit tests pass |
| 5 | Terraform fmt | **PASS** | `terraform -chdir=terraform fmt -recursive -check` | formatting is canonical |
| 6 | Terraform init | **PASS** | `terraform -chdir=terraform init -input=false -no-color` | providers installed from lock file |
| 7 | Terraform validate | **PASS** | `terraform -chdir=terraform validate -no-color` | configuration is valid |
| 8 | Ansible syntax-check | **PASS** | `cd ansible && ansible-playbook --syntax-check site.yml teardown.yml` | both playbooks parse |
| 9 | Kustomize render | **PASS** | `kubectl kustomize kubernetes/overlays/site-a >/dev/null && kubectl kustomize kubernetes...` | both site overlays render |
| 10 | HAProxy config check | **PASS** | `haproxy -c -f haproxy/haproxy.cfg` | haproxy -c accepts the configuration |
| 11 | Secret scan (tracked files) | **PASS** | `! git ls-files -z \| xargs -0 grep -nEI '(BEGIN [A-Z ]*PRIVATE KEY\|ghp_[A-Za-z0-9]{20,...` | no private keys, tokens or passwords in Git |
| 12 | No state/kubeconfig tracked | **PASS** | `! git ls-files \| grep -Eq '(tfstate\|kubeconfig\|k3s.yaml\|\.env$)'` | .tfstate and kubeconfig files are git-ignored |
| 13 | Docker build | **PASS** | `sudo -n docker build -q -f docker/Dockerfile -t localhost/aegis-web:validate . && sudo ...` | image builds from docker/Dockerfile |
| 14 | Services active | **PASS** | `for s in k3s haproxy aegis-site-network ufw; do systemctl is-active --quiet $s \|\| { e...` | k3s, haproxy, aegis-site-network and ufw are running |
| 15 | Site interfaces | **PASS** | `ip -br addr show ha-site-a \| grep -q 172.16.10.10 && ip -br addr show ha-site-b \| gre...` | ha-site-a/ha-site-b up with site addresses |
| 16 | Stats page loopback-only | **PASS** | `ss -ltnH 'sport = :8404' \| awk '{print $4}' \| grep -qx '127.0.0.1:8404' && ! ss -ltnH...` | HAProxy stats bound to 127.0.0.1:8404 only |
| 17 | UFW rules | **PASS** | `out=$(sudo -n ufw status verbose); echo "$out"; grep -q 'deny (incoming)' <<<"$out" && ...` | deny-incoming default; 8080 only from the LAN; no rule for 6443/10250/8404 |
| 18 | Node Ready | **PASS** | `kubectl wait --for=condition=Ready node --all --timeout=20s` | K3s node is Ready |
| 19 | Server-side dry run | **PASS** | `kubectl apply --dry-run=server -k kubernetes/overlays/site-a >/dev/null && kubectl appl...` | API server accepts both overlays |
| 20 | Terraform plan (drift) | **PASS** | `terraform -chdir=terraform plan -input=false -no-color -detailed-exitcode -var kubeconf...` | live cluster matches Terraform code (no changes) |
| 21 | Rollout status | **PASS** | `kubectl -n site-a rollout status deploy/aegis-web --timeout=60s && kubectl -n site-b ro...` | both sites fully rolled out |
| 22 | Pod hardening | **PASS** | `kubectl get pods -n site-a -n site-b -A -l app.kubernetes.io/name=aegis-web -o json \| ...` | pods run non-root, read-only root FS, no privilege escalation, all caps dropped |
| 23 | Pod Security Admission | **PASS** | `for s in site-a site-b; do kubectl get ns $s -o jsonpath='{.metadata.labels.pod-securit...` | site namespaces enforce 'restricted' |
| 24 | Network policies present | **PASS** | `for s in site-a site-b; do kubectl -n $s get networkpolicy default-deny-all aegis-web-a...` | default-deny + app allow policy in each site |
| 25 | Site A health endpoint | **PASS** | `[[ $(site_id_of http://172.16.10.10) == site-a ]]` | http://172.16.10.10/health answered by site-a |
| 26 | Site B health endpoint | **PASS** | `[[ $(site_id_of http://172.16.20.10) == site-b ]]` | http://172.16.20.10/health answered by site-b |
| 27 | Front end HTTP | **PASS** | `[[ $(curl -s -o /dev/null -w '%{http_code}' $FRONTEND_URL/) == 200 && $(site_id_of $FRO...` | http://127.0.0.1:8080/ returns 200 and is served by the primary |
| 28 | Front end on VM LAN address | **PASS** | `[[ $(curl -s -o /dev/null -w '%{http_code}' --max-time 3 http://192.168.40.128:8080/) =...` | http://192.168.40.128:8080/ reachable (URL for the VMware host browser) |
| 29 | HAProxy health checks | **PASS** | `[[ $(haproxy_state site-a) == UP && $(haproxy_state site-b) == UP ]]` | HAProxy sees both sites UP |
| 30 | HA failover/failback suite | **PASS** | `./tests/run-ha-tests.sh` | latest run passed: reports/ha-test-20261202-183058.md |
