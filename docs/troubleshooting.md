# Troubleshooting

Problems marked **(met)** actually happened while this project was built on the lab VM. The fix
shown is the one that is now in the code.

## Installation / Ansible

### "Timed out waiting for become success or become password prompt" (met)
**Cause:** Ubuntu 26.04 replaced `sudo` with **sudo-rs**, which ignores the custom password prompt
that Ansible waits for. The play hangs after `BECOME password:` and times out.
**Fix (in code):** `ansible/ansible.cfg` sets `become_exe = /usr/bin/sudo.ws`, the classic sudo
that Ubuntu still ships. The system default `sudo` is unchanged. Check with
`readlink -f /usr/bin/sudo` (it shows `/usr/lib/cargo/bin/sudo` for sudo-rs).

### "Unable to acquire the dpkg frontend lock … held by process … (unattended-upgr)" (met)
**Cause:** Ubuntu's automatic security updates were installing packages after boot.
**Fix (in code):** the apt task waits up to 15 minutes (`lock_timeout: 900`). To check it
yourself: `pgrep -a unattended-upgr`. Wait until it finishes and re-run
`./scripts/bootstrap-host.sh`. Do **not** delete lock files.

### "Temporary failure resolving 'archive.ubuntu.com'" (met)
**Cause:** VMware's NAT DNS (192.168.40.2) briefly stopped answering.
**Fix (in code):** the apt task retries 3 times, 20 s apart. Check DNS with
`getent hosts archive.ubuntu.com`. If it keeps failing, in VMware use *Edit → Virtual Network
Editor → Restore Defaults* (this affects all VMs, so only do it if needed), or reconnect the VM's
network adapter (*VM → Removable Devices → Network Adapter → Disconnect/Connect*).

### Bootstrap fails while K3s is starting ("Wait for the node to become Ready")
Run `sudo journalctl -u k3s -n 80 --no-pager`. Common causes are too little RAM or disk
(`free -h`, `df -h /`) and a port conflict on 6443 (`sudo ss -ltnp | grep 6443`).

## Cluster / kubectl

### `kubectl` says "connection refused" or uses the wrong cluster
The project uses its own kubeconfig. The scripts set it automatically. For manual commands:
```bash
export KUBECONFIG=~/.kube/aegis-k3s.yaml
kubectl get nodes
```
If the file is missing, re-run `./scripts/bootstrap-host.sh`.

### Pods stuck in `ErrImageNeverPull`
The image was not imported into K3s. Re-run `./scripts/bootstrap-host.sh` (the `app_image` role
rebuilds and imports it). Check with `sudo k3s crictl images | grep aegis`.

### Pod creation rejected: "violates PodSecurity restricted"
Something added to the manifests breaks the restricted profile, such as running as root or
missing `drop: [ALL]`. Restore the securityContext from `kubernetes/base/deployment.yaml`.

### `exceeded quota` when scaling
Each site's ResourceQuota allows 6 pods. Change `quota` in `terraform/modules/site/variables.tf`
and run `./scripts/deploy.sh`.

## Front end / HAProxy

### Front end returns 503 "No server is available"
Both sites are DOWN. Run `./scripts/status.sh`:
* namespaces or pods missing → `./scripts/deploy.sh`
* `ha-site-*` interfaces missing → `sudo systemctl restart aegis-site-network`
* a site network still cut → `sudo aegis-site-netctl restore-all`
* Site A scaled to 0 → `./scripts/simulate-failure.sh site-a restore`

### Site endpoint (172.16.10.10) does not answer but the pods are Running
Check that the Service has the external IP and endpoints:
`kubectl -n site-a get svc,endpointslices`. Check that kube-proxy rules exist:
`sudo iptables -t nat -S KUBE-SERVICES | grep 172.16.10.10`.

### HAProxy will not start
`sudo haproxy -c -f /etc/haproxy/haproxy.cfg` shows the error. `sudo journalctl -u haproxy -n 50`.
Port 8080 might already be in use: `sudo ss -ltnp | grep :8080`.

### Cannot open the app from the Windows host
* Use the VM's current IP: run `hostname -I` in the VM.
* The UFW rule allows only the VM's own subnet. Check with `sudo ufw status`.
* Test inside the VM first: `curl -I http://127.0.0.1:8080`.

## Terraform

### "Kubernetes cluster unreachable" / provider errors
Terraform uses `-var kubeconfig_path=$HOME/.kube/aegis-k3s.yaml` (the scripts pass it). Run
`./scripts/deploy.sh` rather than calling Terraform by hand.

### Namespace stuck in `Terminating` after teardown
Wait about 30 s, because the pods are shutting down. Check with `kubectl get ns`.

## Tests

### T8 shows NOT RUN
The outage helper or its sudoers rule is missing. Re-run `./scripts/bootstrap-host.sh`.

### T9 fails with "pod … timed out" or "ErrImageNeverPull"
The probe pod uses the local app image. Make sure it is imported (see above).

### Some requests failed during failover (T10 below 100 %)
This is expected and is not a bug. Until HAProxy has seen 2 failed health checks (about 2.5–5 s),
it still sends requests to Site A. See limitations.md and viva question 19.

## Ubuntu 26.04 specifics

### Timestamps from `date +%s%N` / `%3N` go backwards (met)
Ubuntu 26.04 ships **uutils coreutils** (Rust) as `date` (`date --version` shows "uutils"). In
testing, its sub-second output was not monotonic within the same second. The scripts use bash's
built-in `$EPOCHREALTIME` instead. If you need GNU behaviour, use `/usr/bin/gnudate`.

### Image ID changes on every build, so Ansible always re-imports it (met)
Docker 29 uses the containerd image store, and BuildKit adds provenance attestations with
timestamps. The `app_image` role builds with `--provenance=false --sbom=false`, which gives a
reproducible ID, so the role reports `changed=0` when nothing changed.

### "spec.externalIPs is deprecated" warning on deploy
This is expected on Kubernetes 1.37. It is a warning only, and kube-proxy still serves the site
endpoints. See limitations.md.
