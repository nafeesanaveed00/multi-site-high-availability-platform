# Multi-Site, Fully Automated, Highly Available Platform: Project Report

**Course:** System and Security Administration, Part 1
**Student:** Nafeesa Naveed (ID 70154461)  **Date:** 2 December 2026
**Repository:** https://github.com/nafeesanaveed00/multi-site-high-availability-platform

> All figures are **real captures** from the lab VM, made on 2026-12-02 by
> `scripts/capture-evidence.sh`. Terminal figures show the exact command that was executed and its
> unmodified output (rendered to an image, with the capture time in the footer). Browser figures
> are headless-Firefox screenshots of the live pages. Export to PDF/Word with
> `pandoc docs/report.md -o report.docx --resource-path=docs`, or open it in VS Code with
> "Markdown PDF".

---

## 1. Introduction and objective
The goal was to create a resilient multi-site network and a Kubernetes-based platform that is
deployed and rebuilt entirely from code. A web application must stay reachable when one site
fails, and the whole platform must be reproducible from a Git repository.

## 2. Problem statement and scope
A single-site service fails whenever that site fails. This project provides (1) two equivalent
sites, (2) a health-checking front end that automatically steers users to a healthy site, and
(3) complete infrastructure-as-code. **Scope:** one VMware Workstation VM. The two sites are
*simulated, logically isolated sites*, not independent data centres (see §12).

## 3. Environment
| Item | Value |
|------|-------|
| Hypervisor | VMware Workstation, NAT network VMnet8 192.168.40.0/24 |
| Guest OS | Ubuntu 26.04.1 LTS, kernel 7.0 |
| Resources | 2 vCPU, 7.2 GB RAM, 20 GB disk (about 4 GB free before installation) |

![Figure 1 - environment check](screenshots/01-environment-check.png)
*Figure 1: `check-prereqs.sh` on the lab VM. All checks pass.*

## 4. Architecture
One K3s node hosts two site namespaces. Each sits on its own logical site network (a dummy
interface carrying the site subnet and the site endpoint IP). HAProxy on :8080 health-checks both,
with Site A as primary and Site B as backup. The diagram and design reasoning are in
[architecture.md](architecture.md).

![Figure 2 - repository structure](screenshots/02-repository-structure.png)
*Figure 2: The project working folder. Every component is code. (`terraform.tfstate*` and `__pycache__` are local files that are git-ignored and never published.)*

## 5. Automation (infrastructure as code)
| Layer | Tool | Files |
|-------|------|-------|
| Host configuration | Ansible | `ansible/site.yml`, 8 roles |
| Site infrastructure | Terraform | `terraform/`, module `site` (×2) |
| Application | Docker + Kustomize | `docker/Dockerfile`, `kubernetes/` |
| Operations | Bash/Make | `scripts/`, `Makefile` |

![Figure 3 - Ansible recaps](screenshots/03-ansible-host-automation.png)
*Figure 3: Ansible play recaps. First build: 21 changes, 0 failed. Re-run on the configured host: **0 changes** (idempotent). Third run: 2 changes, which is the rebuild and import of the fixed v1.0.1 image.*

![Figure 4 - cluster](screenshots/06-kubernetes-cluster.png)
*Figure 4: The K3s node is Ready. The site namespaces carry site labels and Pod Security "restricted".*

![Figure 5 - Terraform](screenshots/07-terraform-no-drift.png)
*Figure 5: `terraform plan` reports that the live cluster matches the code (no drift).*

## 6. Network design
| Network | CIDR |
|---------|------|
| VMware NAT | 192.168.40.0/24 |
| Site A | 172.16.10.0/24 (endpoint 172.16.10.10) |
| Site B | 172.16.20.0/24 (endpoint 172.16.20.10) |
| Pods / Services | 10.42.0.0/16 / 10.43.0.0/16 |

The full IP plan, ports and firewall are in [network-design.md](network-design.md).

![Figure 6 - site networks](screenshots/04-site-networks.png)
*Figure 6: Site interfaces `ha-site-a` and `ha-site-b` with their gateway and endpoint addresses, and their routes.*

## 7. Application and deployment
A Python web app shows the serving site, subnet, pod and node, with `/health` and `/about`.
It runs as 2 replicas per site.

![Figure 7 - status](screenshots/08-platform-status.png)
*Figure 7: `status.sh`: 2 pods per site, the site external IPs, both sites UP, and the front end served by Site A.*

![Figure 8 - Site A page](screenshots/10-app-site-a.png)
*Figure 8: The application through the front end, served by **Site A** (blue).*

![Figure 9 - about page](screenshots/11-about-page.png)
*Figure 9: The About/status page.*

![Figure 10 - health endpoints](screenshots/12-health-endpoints.png)
*Figure 10: Health endpoints of the front end, Site A and Site B, and the `X-Site-Id` header.*

## 8. Security
UFW least privilege, Pod Security restricted, non-root read-only containers, default-deny network
policies and no secrets in Git. Residual risks are documented in [security.md](security.md).

![Figure 11 - firewall](screenshots/05-firewall-ufw.png)
*Figure 11: UFW status recorded by Ansible. Only 8080/tcp is open, and only from the VMware
network, plus the K3s internal networks. (The `22/tcp` rule predates this project, from the
earlier SNA lab, and was deliberately left untouched.)*

![Figure 12 - pod security](screenshots/09-pod-security-context.png)
*Figure 12: Pod and container security context, resource limits, network policies and quota of Site A.*

## 9. High-availability demonstration

![Figure 13 - stats normal](screenshots/13-haproxy-stats-normal.png)
*Figure 13: HAProxy statistics in normal operation. site-a and site-b are UP, and site-b is the backup.*

![Figure 14 - live failover](screenshots/14-failover-watch.png)
*Figure 14: A user polling the front end while Site A is failed and then restored. Answers move
from Site A to Site B (one request lost during detection) and back to Site A automatically.*

![Figure 15 - inject failure](screenshots/15-simulate-failure.png)
*Figure 15: Injecting a Site A workload failure.*

![Figure 16 - stats site A down](screenshots/16-haproxy-stats-site-a-down.png)
*Figure 16: HAProxy has marked **site-a DOWN** (red, `L4CON` = connection refused), and site-b is serving.*

![Figure 17 - Site B page](screenshots/17-app-served-by-site-b.png)
*Figure 17: The same URL is now served by **Site B** (green).*

![Figure 18 - status during failure](screenshots/18-status-during-failure.png)
*Figure 18: `status.sh` during the failure.*

![Figure 19 - restore](screenshots/19-restore-site-a.png)
*Figure 19: Restoring Site A.*

![Figure 20 - failback](screenshots/20-app-failback-site-a.png)
*Figure 20: After automatic failback, the front end is served by Site A again.*

![Figure 21 - network cut](screenshots/21-network-cut.png)
*Figure 21: Site A **network** outage. The pods are still Running, but Site A is unreachable;
HAProxy marks it DOWN and the front end is served by Site B. The link is then restored.*

## 10. Testing and results
The test plan is in [testing.md](testing.md). The final measured run with the published version
is `reports/ha-test-20261202-190121.md` (Figure 22):

| Test | Result |
|------|--------|
| T1–T4: sites, front end incl. stylesheet, serving site | PASS (served by Site A, both UP) |
| T5: workload failure → Site B | PASS, 3.1 s |
| T6: app reachable and identifies Site B | PASS |
| T7: automatic failback | PASS, 7.5 s after restore (includes pod start-up) |
| T8: network cut → Site B → failback | PASS, 5.1 s / 2.1 s |
| T9: site isolation | PASS (Site B → Site A blocked; control connected) |
| T10: user availability during the test | PASS, 95.79 % of 95 requests; longest gap 4.8 s |
| Rebuild from code | 23 s, then 10/10 |

![Figure 22 - rebuild and tests](screenshots/22-rebuild-and-ha-tests.png)
*Figure 22: `rebuild.sh` deletes both sites, rebuilds them from code and runs the HA suite: 10/10 PASS.*

![Figure 23 - validation](screenshots/23-validation-report.png)
*Figure 23: `validate.sh` run as the normal user: 28 PASS, 0 FAIL, 2 NOT RUN. The 2 checks that
need root (Docker build, UFW status) are reported as NOT RUN rather than assumed. The earlier
run with sudo available (`reports/validation-20261202-183409.log`) passed all 30 checks, and the
image build itself ran in `reports/bootstrap-20261202-185745.log`.*

## 11. Publication
The project was published to GitHub after a secret scan (no keys, tokens, kubeconfig or
Terraform state in the repository):
https://github.com/nafeesanaveed00/multi-site-high-availability-platform

![Figure 24 - GitHub](screenshots/24-github-repository.png)
*Figure 24: The published public repository: 7 commits, with nafeesanaveed00 as the only contributor.*

## 12. Limitations
Single VM / node / proxy failure domain, no TLS and a stateless app. See [limitations.md](limitations.md).
Not captured as a figure: the VMware Workstation VM settings dialog, which is outside the VM and
cannot be captured from inside it. The values are given in §3.

## 13. Conclusion and future work
The platform meets the stated goal in a lab-scale form. Two isolated sites, automatic
health-checked failover and failback, and a full rebuild from code are demonstrated by executed,
logged tests. Future work: real multi-VM sites with Keepalived, TLS, CI/GitOps, monitoring and a
replicated stateful service.
