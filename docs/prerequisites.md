# Prerequisites

## Hardware (VMware Workstation VM)

| Resource | Minimum | Used in this lab |
|----------|---------|------------------|
| vCPU | 2 | 2 |
| RAM | 4 GB (3.5 GB checked) | 7.2 GB |
| Free disk | 3 GB | about 4 GB free of 20 GB |
| Network adapter | NAT (VMnet8) with internet access | NAT, 192.168.40.0/24 |

Measured usage once everything runs: about **1.2 GB RAM** (k3s-server 650 MB, containerd 370 MB,
dockerd 100 MB, 4 app pods × 13 MB, HAProxy 40 MB) and about **1.7 GB of disk** (free space went
from 4.0 GB to 2.3 GB: packages, K3s 0.9 GB, images).

To change VM resources: **VMware Workstation → select the VM → Edit virtual machine settings →
Memory / Processors / Hard Disk.** The VM must be powered off for most of these changes.
This is the only manual VMware UI action and is needed only if the VM is too small.

## Software

| Software | Version | Installed by |
|----------|---------|--------------|
| Ubuntu | 26.04 LTS (tested). 24.04 should work but was not tested. | you |
| git, curl, python3, jq | Ubuntu packages | Ubuntu default / you |
| Ansible core + collection `community.general` | 2.20 / 12.x | you (`sudo apt install ansible`) |
| Terraform | ≥ 1.6 (1.17.2 used) | you ([HashiCorp apt repo](https://developer.hashicorp.com/terraform/install)) |
| kubectl | 1.37 (any version within ±1 minor of K3s) | you ([Kubernetes docs](https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/)) |
| K3s | v1.37.2+k3s1 (pinned) | **Ansible** |
| HAProxy | 3.2 (Ubuntu package) | **Ansible** |
| Docker + buildx | 29.1 / 0.30 (Ubuntu packages) | **Ansible** |
| UFW, iptables | Ubuntu packages | **Ansible** |
| GitHub CLI `gh`, shellcheck | Ubuntu packages | **Ansible** |

## Access
* A user account in the `sudo` group. You type your password once, when Ansible asks for the
  "BECOME password".
* Internet access during installation, to reach: `archive.ubuntu.com`, `get.k3s.io`,
  `github.com` (K3s binary), `registry-1.docker.io` (Python base image) and
  `registry.terraform.io` (Terraform provider).

## Check automatically
```bash
./scripts/check-prereqs.sh     # read-only; prints OK/WARN for every item above
```
