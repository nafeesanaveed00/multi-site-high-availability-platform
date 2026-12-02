# Aegis: Multi-Site, Fully Automated, Highly Available Platform

University project: System and Security Administration, **Part 1: Build a Multi-Site, Fully
Automated, Highly Available Platform.**
Goal: *a resilient multi-site network and a Kubernetes-based platform that is deployed and rebuilt
entirely from code.*

Two simulated sites (**Site A** 172.16.10.0/24 and **Site B** 172.16.20.0/24) each run the same
web application on **K3s**. An **HAProxy** front end health-checks both sites and serves users from
Site A. When Site A fails, users are moved to Site B automatically, and they move back when
Site A recovers. **Ansible, Terraform and Kustomize** build everything from this repository.
Automated tests prove the failover and save the evidence.

```mermaid
flowchart LR
  user([User]) -->|":8080"| hap["HAProxy<br/>health checks /health every 2 s"]
  hap -->|"primary"| A["Site A - 172.16.10.10<br/>namespace site-a, 2 pods"]
  hap -.->|"backup"| B["Site B - 172.16.20.10<br/>namespace site-b, 2 pods"]
  subgraph vm["One Ubuntu 26.04 VMware VM, one K3s node"]
    hap
    A
    B
  end
```

> **Honest scope:** both sites run on **one VMware VM**. They are logically isolated (separate
> subnets, interfaces, namespaces, quotas, network policies and app copies) but share one host,
> one K3s node and one HAProxy. The lab proves workload- and site-network-level failover, **not**
> survival of a real data-centre outage. See [docs/limitations.md](docs/limitations.md).

## Verified results (2026-12-02, executed on the lab VM)

| Check | Result |
|-------|--------|
| HA test suite ([report](reports/ha-test-20261202-183058.md)) | **10/10 PASS** |
| Site A workload failure → served by Site B | **2.5 s** |
| Site A network cut → served by Site B | **5.2 s** (Site A pods still running) |
| Failback to Site A | automatic (1.3 s after the link returned; 18 s after a workload restore, including pod start-up) |
| Simulated user during all failures | **98.9 %** of 184 requests OK; longest gap 4.9 s |
| Site isolation (network policies) | Site B → Site A pod **blocked** |
| Rebuild both sites from code ([log](reports/rebuild-20261202-182459.log)) | 34 s, then tests 10/10 |
| Ansible re-run (idempotency) | `changed=0` |
| Validation | **30 PASS / 0 FAIL / 0 NOT RUN** with sudo ([log](reports/validation-20261202-183409.log)); latest run as a normal user: 28 PASS, 2 NOT RUN (root-only checks) ([report](reports/validation-report.md)) |
| Latest HA run, app v1.0.1 ([report](reports/ha-test-20261202-190121.md)) | **10/10 PASS** after a 23 s rebuild from code |
| Report figures | 23 real captures in [docs/screenshots](docs/screenshots), embedded in [docs/report.md](docs/report.md) |

## Quick start

On an Ubuntu 26.04 VM (2 vCPU, ≥ 4 GB RAM, ≥ 3 GB free disk, NAT network) with `ansible`,
`terraform` and `kubectl` installed:

```bash
git clone https://github.com/nafeesanaveed00/multi-site-high-availability-platform.git
cd multi-site-high-availability-platform
./scripts/check-prereqs.sh      # 1. read-only environment check
./scripts/bootstrap-host.sh     # 2. host setup with Ansible (asks for your sudo password once)
./scripts/deploy.sh             # 3. Terraform + Kustomize deploy of both sites
./tests/run-ha-tests.sh         # 4. failover/failback test with a PASS/FAIL report in reports/
```

Open the app at **<http://127.0.0.1:8080>** in the VM, or **`http://<VM-IP>:8080`** from the
VMware host (find the IP with `hostname -I`).

| Task | Command |
|------|---------|
| Status | `./scripts/status.sh` |
| Fail / restore Site A (workload) | `./scripts/simulate-failure.sh site-a fail` / `... restore` |
| Cut / heal Site A network | `./scripts/simulate-failure.sh site-a fail --mode network` / `restore --mode network` |
| Full validation report | `./scripts/validate.sh` |
| Delete and rebuild both sites from code | `./scripts/rebuild.sh` |
| Tear down (asks first) | `./scripts/teardown.sh` (sites) or `./scripts/teardown.sh --host` (everything) |

`make help` shows the same tasks as Make targets.

## Repository layout

| Path | Contents |
|------|----------|
| `application/` | Python web app (standard library only): `/`, `/about`, `/health`, `/api/info` |
| `docker/Dockerfile` | Non-root, pinned container image `localhost/aegis-web:1.0.1` |
| `kubernetes/` | Kustomize base (Deployment, Service, PDB, NetworkPolicy, ServiceAccount) plus `overlays/site-a`, `overlays/site-b` |
| `terraform/` | Kubernetes provider: per-site namespace (Pod Security restricted), quota, limits, default-deny policy (`modules/site`) |
| `ansible/` | Host configuration: packages, site networks, UFW, K3s, image build/import, HAProxy, outage simulator, SSH hardening, plus `teardown.yml` |
| `haproxy/haproxy.cfg` | Health-checked front end (Site A primary, Site B backup) |
| `scripts/` | check, bootstrap, deploy, status, simulate-failure, validate, rebuild, teardown |
| `tests/` | `test_app.py` (unit tests) and `run-ha-tests.sh` (HA test suite) |
| `reports/` | **Real** outputs of executed runs: bootstrap log, HA test logs/reports/traffic CSV, validation report |
| `diagrams/` | Mermaid sources: architecture, network, failover sequence, optional multi-VM design |
| `docs/` | Full documentation (below) |

## Documentation
[Overview](docs/overview.md) · [Architecture](docs/architecture.md) ·
[Network design](docs/network-design.md) · [Prerequisites](docs/prerequisites.md) ·
[Installation](docs/installation.md) · [Deployment & operations](docs/deployment.md) ·
[Security](docs/security.md) · [Testing & results](docs/testing.md) ·
[Troubleshooting](docs/troubleshooting.md) · [Limitations](docs/limitations.md) ·
[Viva Q&A](docs/viva-questions.md) · [Screenshot checklist](docs/screenshot-checklist.md) ·
[Report](docs/report.md) · [Progress log](docs/progress-log.md)

## Technologies (as actually used)
Ubuntu 26.04 · VMware Workstation · K3s v1.37.2 (containerd, flannel, kube-router network
policies) · Docker 29 + buildx (image build) · Kustomize · Terraform 1.17 (hashicorp/kubernetes
3.6) · Ansible core 2.20 · HAProxy 3.2 · UFW / iptables · Bash · Python 3.13 · Git/GitHub.

Not used on purpose: Keepalived (only one proxy node, so it would add no redundancy) and
Prometheus/Grafana (not enough free disk). See [architecture.md](docs/architecture.md#4-technology-choices).

## License
MIT. See [LICENSE](LICENSE).
