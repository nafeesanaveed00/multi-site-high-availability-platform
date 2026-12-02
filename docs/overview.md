# Project overview

## Title
**Aegis: a multi-site, fully automated, highly available platform**
(System and Security Administration, Part 1)

## Objective
Build a resilient multi-site network and a Kubernetes-based platform that is deployed, and can be
rebuilt, entirely from code. When one site fails, users must still reach the same application
through the other site.

## Problem statement
An application that runs in one place goes offline when that place fails: a crashed workload,
a broken network link or a lost data centre. Two things are needed:

1. **Redundancy:** an equivalent copy of the application in a second, independent site.
2. **Automatic traffic steering:** something that continuously checks both sites and sends
   users only to a healthy one, with no manual action.

The platform must also be reproducible. If it is destroyed, it can be rebuilt identically from
the Git repository instead of being configured by hand.

## What was built (summary)

| Layer | Implementation |
|-------|----------------|
| Sites | **Site A** (172.16.10.0/24) and **Site B** (172.16.20.0/24). Each is a dedicated Linux network interface plus a dedicated Kubernetes namespace with its own quota, policies and application copy. |
| Platform | One **K3s** Kubernetes node (v1.37.2+k3s1) on the Ubuntu 26.04 VMware VM |
| Application | Python web app (container image `localhost/aegis-web:1.0.1`). It shows which site answered and exposes `/health`. |
| Front end | **HAProxy** on port 8080. It health-checks both sites every 2 s. Site A is the primary and Site B the backup, with automatic failover and failback. |
| Automation | **Ansible** (host), **Terraform** (site infrastructure in Kubernetes), **Kustomize** (application), and Bash scripts with a Makefile (operations) |
| Security | UFW least-privilege rules, Pod Security "restricted", non-root read-only containers, default-deny network policies, no secrets in Git |
| Evidence | `tests/run-ha-tests.sh` writes timestamped logs, a traffic CSV and a PASS/FAIL report to `reports/` |

## Scope and assumptions
- **One VMware Workstation VM** (2 vCPU, 7.2 GB RAM, about 4 GB free disk). The two sites are
  **simulated, logically isolated sites** on that VM, not independent data centres. The VM, the
  hypervisor and the physical PC are a single shared failure domain
  (see [limitations.md](limitations.md)).
- The instructor gave no requirements beyond the stated goal. Design choices are justified in
  [architecture.md](architecture.md).
- The VM uses the VMware NAT network (VMnet8, 192.168.40.0/24) with internet access for
  downloading packages and images.
- No external DNS name is used. The application is reached by IP: `http://<VM-IP>:8080`.

## Documents
| File | Contents |
|------|----------|
| [architecture.md](architecture.md) | Design, technology choices and reasons |
| [network-design.md](network-design.md) | IP plan, interfaces, routes, ports, firewall |
| [prerequisites.md](prerequisites.md) | Hardware and software needed |
| [installation.md](installation.md) | Step-by-step install in execution order |
| [deployment.md](deployment.md) | Deploy, use, operate, rebuild and tear down |
| [security.md](security.md) | Security controls and residual risks |
| [testing.md](testing.md) | Test plan, failover demo and actual results |
| [troubleshooting.md](troubleshooting.md) | Problems met and how to fix them |
| [limitations.md](limitations.md) | What the lab cannot prove, and future work |
| [viva-questions.md](viva-questions.md) | Likely viva questions with answers |
| [screenshot-checklist.md](screenshot-checklist.md) | The 24 captured report figures and how to recapture them |
| [report.md](report.md) | Report template ready for PDF/Word export |
| [progress-log.md](progress-log.md) | Phase-by-phase build log |
