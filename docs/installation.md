# Installation (execution order)

Every command is run in a normal terminal on the Ubuntu VM, **as your normal user (not root)**.

## Step 0: get the code
```bash
cd ~
git clone https://github.com/nafeesanaveed00/multi-site-high-availability-platform.git
cd multi-site-high-availability-platform
```

## Step 1: check the VM (read-only)
```bash
./scripts/check-prereqs.sh
```
Expected: a list of `OK` lines ending with `OK   All prerequisite checks passed.`

## Step 2: configure the host (one password prompt)
```bash
./scripts/bootstrap-host.sh          # same as: make bootstrap
```
* When `BECOME password:` appears, type your Ubuntu password and press Enter. Nothing is shown
  while you type.
* It takes about 5–10 minutes the first time, longer if Ubuntu is installing updates in the
  background (the script waits up to 15 minutes for the package lock).
* Expected end: `PLAY RECAP ... failed=0` and `OK   Host configured.`
* A log is saved to `reports/bootstrap-<timestamp>.log`.

What Ansible does, in order (`ansible/site.yml`):

| Role | Result |
|------|--------|
| `packages` | haproxy, docker.io, docker-buildx, ufw, iptables, jq, shellcheck, gh installed |
| `site_network` | `ha-site-a` / `ha-site-b` interfaces with the site addresses, persistent through `aegis-site-network.service` |
| `firewall` | UFW: deny incoming by default; allow 8080/tcp from the VMware NAT subnet; allow the K3s pod/service networks |
| `k3s` | K3s v1.37.2+k3s1 installed with the official installer (checksum-verified) and a hardened config; kubeconfig copied to `~/.kube/aegis-k3s.yaml` (mode 0600) |
| `app_image` | `localhost/aegis-web:1.0.1` built with Docker and imported into K3s |
| `haproxy` | `haproxy/haproxy.cfg` validated (`haproxy -c`) and installed; service enabled |
| `site_netctl` | outage simulator `/usr/local/sbin/aegis-site-netctl` plus a sudoers rule for exactly that one program |
| `ssh_hardening` | SSH drop-in (no root login), applied only if an SSH server exists |

Re-running is safe (idempotent): a second run reports few or no changes.

## Step 3: deploy both sites
```bash
./scripts/deploy.sh                  # make deploy
```
Expected output ends with:
```
OK   site-a is UP in HAProxy
OK   site-b is UP in HAProxy
OK   Deployment complete. Open http://127.0.0.1:8080 ...
```

## Step 4: verify
```bash
./scripts/status.sh                  # make status
./tests/run-ha-tests.sh              # make test   (about 1-2 minutes)
./scripts/validate.sh                # make validate
```

Continue with [deployment.md](deployment.md) to use and operate the platform.

## What is automated and what is manual

| Task | Automated? |
|------|-----------|
| Creating the Ubuntu VM and installing Ubuntu | **Manual** (VMware UI). No supported Terraform provider for Workstation. |
| Changing VM CPU/RAM/disk | **Manual** (VMware UI), only if `check-prereqs.sh` says the VM is too small |
| Installing Ansible, Terraform and kubectl on a fresh VM | Manual, three documented commands (see prerequisites.md) |
| Typing the sudo password | Manual, once per `bootstrap-host.sh` run |
| GitHub login (`gh auth login`) | Manual, browser-based |
| Everything else (packages, networks, firewall, K3s, image, HAProxy, sites, app, tests, reports, rebuild, teardown) | **Automated** |
