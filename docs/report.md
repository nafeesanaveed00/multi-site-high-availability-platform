# Multi-Site, Fully Automated, Highly Available Platform: Project Report

**Course:** System and Security Administration, Part 1
**Student:** Nafeesa Naveed (ID 70154461)  **Date:** 2 December 2026
**Repository:** https://github.com/nafeesanaveed00/multi-site-high-availability-platform

> Export: open this file in VS Code ("Markdown PDF" extension), or run
> `pandoc docs/report.md -o report.docx`. Replace every **[SCREENSHOT n]** placeholder with the
> screenshot from [screenshot-checklist.md](screenshot-checklist.md). No screenshots are included
> yet. They must be captured by you on your VM.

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
| Resources | 2 vCPU, 7.2 GB RAM, 20 GB disk (about 4 GB free) |

**[SCREENSHOT 1]** VM settings · **[SCREENSHOT 2]** `check-prereqs.sh`

## 4. Architecture
See [architecture.md](architecture.md) for the diagram and the design decision. In summary,
one K3s node hosts two site namespaces. Each sits on its own logical site network (a dummy
interface with the subnet and the site endpoint IP). HAProxy on :8080 health-checks both, with
Site A as primary and Site B as backup.

**[SCREENSHOT 3]** repository structure

## 5. Automation (infrastructure as code)
| Layer | Tool | Files |
|-------|------|-------|
| Host configuration | Ansible | `ansible/site.yml`, 8 roles |
| Site infrastructure | Terraform | `terraform/`, module `site` (×2) |
| Application | Docker + Kustomize | `docker/Dockerfile`, `kubernetes/` |
| Operations | Bash/Make | `scripts/`, `Makefile` |

Rebuild from code: `scripts/rebuild.sh` (measured results in §10).

**[SCREENSHOT 4]** Ansible recap · **[SCREENSHOT 7]** nodes/namespaces · **[SCREENSHOT 8]** Terraform "No changes" · **[SCREENSHOT 23]** rebuild

## 6. Network design
See [network-design.md](network-design.md) for the IP plan, ports and firewall.

| Network | CIDR |
|---------|------|
| VMware NAT | 192.168.40.0/24 |
| Site A | 172.16.10.0/24 (endpoint 172.16.10.10) |
| Site B | 172.16.20.0/24 (endpoint 172.16.20.10) |
| Pods / Services | 10.42.0.0/16 / 10.43.0.0/16 |

**[SCREENSHOT 5]** site interfaces

## 7. Application and deployment
A Python web app shows the serving site, subnet, pod and node, with `/health` and `/about`.
It runs as 2 replicas per site.

**[SCREENSHOT 9]** status · **[SCREENSHOT 10]** Site A page · **[SCREENSHOT 11]** about · **[SCREENSHOT 12]** health

## 8. Security
See [security.md](security.md): UFW least privilege, Pod Security restricted, non-root read-only
containers, default-deny network policies, no secrets in Git, and documented residual risks.

**[SCREENSHOT 6]** UFW · **[SCREENSHOT 24]** pod securityContext

## 9. High-availability demonstration
Steps: normal operation → Site A fails → HAProxy marks it DOWN → users are served by Site B →
Site A restored → automatic failback. This was repeated with a site network cut.

**[SCREENSHOT 13–19]**

## 10. Testing and results
See [testing.md](testing.md) for the test plan. Actual results (final run `reports/ha-test-20261202-183058.md`):

| Test | Result |
|------|--------|
| T1–T4 sites, front end, serving site | PASS (served by Site A, both UP) |
| T5 workload failure → Site B | PASS, 2.5 s |
| T6 app reachable and identifies Site B | PASS |
| T7 automatic failback | PASS, 18.3 s after restore (includes pod start-up) |
| T8 network cut → Site B → failback | PASS, 5.2 s / 1.3 s |
| T9 site isolation | PASS (Site B → Site A blocked; control connected) |
| T10 user availability during the test | PASS, 98.91 % of 184 requests; longest gap 4.9 s |
| Rebuild from code | 34 s, then 10/10 |
| Validation | 30 PASS / 0 FAIL / 0 NOT RUN |

**[SCREENSHOT 20–22]**

## 11. Publication
Published to GitHub after a secret scan. **[SCREENSHOT 25]**

## 12. Limitations
Single VM / node / proxy failure domain, no TLS, and a stateless app. See [limitations.md](limitations.md).

## 13. Conclusion and future work
The platform meets the stated goal in a lab-scale form. Two isolated sites, automatic
health-checked failover and failback, and full rebuild from code are demonstrated by executed,
logged tests. Future work: real multi-VM sites with Keepalived, TLS, CI and GitOps, monitoring
and a replicated stateful service.
