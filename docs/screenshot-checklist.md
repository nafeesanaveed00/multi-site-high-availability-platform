# Screenshot checklist

All figures were **captured from the live lab VM** on 2026-12-02 and are embedded in
[report.md](report.md). Nothing is mocked up:

* **Terminal figures**: `scripts/capture-evidence.sh` executes the real command and renders its real
  output to PNG (`scripts/render-terminal.py`). The command line is shown at the top and the
  capture time at the bottom.
* **Browser figures**: headless Firefox screenshots of the live pages.

To capture them again on a running platform (it performs a real failover, a network cut, a
rebuild and a validation, in about 3 minutes):
```bash
./scripts/capture-evidence.sh        # writes docs/screenshots/01-23
```

| # | File (docs/screenshots/) | What it demonstrates | Command / action | Report figure |
|---|--------------------------|----------------------|------------------|---------------|
| 1 | 01-environment-check.png | VM meets the requirements | `./scripts/check-prereqs.sh` | Fig. 1 |
| 2 | 02-repository-structure.png | Everything is code | `find . -maxdepth 2 ...` | Fig. 2 |
| 3 | 03-ansible-host-automation.png | Host automation, idempotency | `grep -A2 'PLAY RECAP' reports/bootstrap-*.log` | Fig. 3 |
| 4 | 04-site-networks.png | Site A/B logical networks | `ip -br addr`, `ip route` | Fig. 6 |
| 5 | 05-firewall-ufw.png | Least-privilege firewall | UFW status from the Ansible log | Fig. 11 |
| 6 | 06-kubernetes-cluster.png | K3s node and site namespaces | `kubectl get nodes,ns` | Fig. 4 |
| 7 | 07-terraform-no-drift.png | Terraform matches the cluster | `terraform plan` | Fig. 5 |
| 8 | 08-platform-status.png | Both sites running and UP | `./scripts/status.sh` | Fig. 7 |
| 9 | 09-pod-security-context.png | Pod hardening, policies, quota | `kubectl get pod -o jsonpath=...` | Fig. 12 |
| 10 | 10-app-site-a.png | App served by Site A | browser `http://127.0.0.1:8080` | Fig. 8 |
| 11 | 11-about-page.png | About/status page | browser `/about` | Fig. 9 |
| 12 | 12-health-endpoints.png | Health endpoints, `X-Site-Id` | `curl .../health` | Fig. 10 |
| 13 | 13-haproxy-stats-normal.png | Both sites UP | browser `127.0.0.1:8404/stats` | Fig. 13 |
| 14 | 14-failover-watch.png | Live failover and failback seen by a user | polling loop while failing/restoring Site A | Fig. 14 |
| 15 | 15-simulate-failure.png | Failure injected | `simulate-failure.sh site-a fail` | Fig. 15 |
| 16 | 16-haproxy-stats-site-a-down.png | Proxy detected the failure | stats page | Fig. 16 |
| 17 | 17-app-served-by-site-b.png | Same app served by Site B | browser | Fig. 17 |
| 18 | 18-status-during-failure.png | Status during the failure | `status.sh` | Fig. 18 |
| 19 | 19-restore-site-a.png | Recovery | `simulate-failure.sh site-a restore` | Fig. 19 |
| 20 | 20-app-failback-site-a.png | Automatic failback | browser | Fig. 20 |
| 21 | 21-network-cut.png | Site network outage failover | `simulate-failure.sh ... --mode network` | Fig. 21 |
| 22 | 22-rebuild-and-ha-tests.png | Rebuild from code + HA suite 10/10 | `rebuild.sh` | Fig. 22 |
| 23 | 23-validation-report.png | Validation PASS/FAIL/NOT RUN | `validate.sh` | Fig. 23 |
| 24 | 24-github-repository.png | Published repository | browser, GitHub page (captured separately after publishing) | Fig. 24 |

**Not captured:** the VMware Workstation *VM settings* window. It is outside the VM, so it cannot be
captured from inside it. If your instructor wants it, take it on the Windows host (VM → *Edit
virtual machine settings*) and add it to report section 3.
