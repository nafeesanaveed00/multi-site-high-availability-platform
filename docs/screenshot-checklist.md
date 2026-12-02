# Screenshot checklist

Capture these yourself on the Ubuntu VM: **PrtSc** → select an area, or the *Screenshot* app.
Save them in `docs/screenshots/` as `01-....png`, `02-....png`, and so on. **No screenshots are
included in this repository yet.** The report contains placeholders where they belong.

Tip: run `cd ~/multi-site-high-availability-platform` first in every terminal.

| # | What to demonstrate | Exact command / action | Expected visible result | Report section |
|---|---------------------|------------------------|-------------------------|----------------|
| 1 | VM resources (VMware) | VMware Workstation → VM → *Edit virtual machine settings* | 2 processors, about 7.2 GB memory, NAT adapter | 3. Environment |
| 2 | Environment check | `./scripts/check-prereqs.sh` | All `OK` lines, "All prerequisite checks passed" | 3. Environment |
| 3 | Repository structure | `tree -L 2 -I '.terraform'` (or `ls -R` in the file manager) | Folders application, kubernetes, terraform, ansible, haproxy, scripts, tests, docs | 4. Implementation |
| 4 | Host automation result | `tail -n 25 reports/bootstrap-*.log` | `PLAY RECAP ... failed=0` | 5. Automation |
| 5 | Site networks | `ip -br addr show \| grep ha-site` | ha-site-a 172.16.10.1/24 172.16.10.10/24, and the same for B | 6. Network |
| 6 | Firewall | `sudo ufw status verbose` | Default deny incoming; 8080/tcp ALLOW IN 192.168.40.0/24; no 6443 rule | 8. Security |
| 7 | Kubernetes cluster | `kubectl --kubeconfig ~/.kube/aegis-k3s.yaml get nodes,ns -o wide` | Node Ready (v1.37.2+k3s1); namespaces site-a, site-b | 5. Automation |
| 8 | Terraform | `terraform -chdir=terraform plan -var kubeconfig_path=$HOME/.kube/aegis-k3s.yaml` | "No changes. Your infrastructure matches the configuration." | 5. Automation |
| 9 | Workloads in both sites | `./scripts/status.sh` | 2 Running pods per site, externalIPs, both sites UP, front end → site-a | 7. Deployment |
| 10 | App in the browser (Site A) | Firefox → `http://127.0.0.1:8080` (or from Windows: `http://<VM-IP>:8080`) | Blue banner **Site A**, subnet 172.16.10.0/24, "via front-end proxy" | 7. Deployment |
| 11 | About page | Browser → `/about` | Explanation table for the site | 7. Deployment |
| 12 | Health endpoint | `curl -s http://127.0.0.1:8080/health; curl -s http://172.16.20.10/health` | `{"status":"ok","site_id":"site-a"}` / `site-b` | 7. Deployment |
| 13 | HAProxy stats, normal | Browser → `http://127.0.0.1:8404/stats` | site-a and site-b green (UP), site-b marked backup | 9. Failover |
| 14 | Failure injected | `./scripts/simulate-failure.sh site-a fail` | "Scaling site-a/aegis-web to 0 replicas" | 9. Failover |
| 15 | Proxy detected failure | Refresh the stats page | site-a red (DOWN), site-b serving | 9. Failover |
| 16 | App still reachable on Site B | Refresh `http://127.0.0.1:8080` | Green banner **Site B** | 9. Failover |
| 17 | Watch loop during failover | Terminal loop from deployment.md | Lines switch from "Site A" to "Site B" | 9. Failover |
| 18 | Recovery / failback | `./scripts/simulate-failure.sh site-a restore`, then refresh the browser | Blue **Site A** again; stats site-a green | 9. Failover |
| 19 | Network outage test | `./scripts/simulate-failure.sh site-a fail --mode network`, then `./scripts/status.sh` | Site A pods still Running but site-a DOWN; front end → site-b | 9. Failover |
| 20 | Automated HA test | `./tests/run-ha-tests.sh` | All tests PASS, summary line, report path | 10. Testing |
| 21 | HA test report | Open the newest `reports/ha-test-*.md` (VS Code preview or GitHub) | PASS table with measured failover times | 10. Testing |
| 22 | Validation report | `./scripts/validate.sh`, then open `reports/validation-report.md` | PASS/FAIL/NOT RUN table | 10. Testing |
| 23 | Rebuild from code | `./scripts/rebuild.sh` (type `yes`) | Namespaces deleted and recreated; "Rebuild from code took N s"; tests PASS | 5. Automation |
| 24 | Pod hardening | `kubectl --kubeconfig ~/.kube/aegis-k3s.yaml -n site-a get pod -o yaml \| grep -A8 securityContext` | runAsNonRoot, readOnlyRootFilesystem, drop ALL | 8. Security |
| 25 | GitHub repository | Browser → your GitHub repository page | Files, README rendered, commits | 11. Publication |
