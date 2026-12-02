# Deployment and operations

All commands are run from the project directory: `cd ~/multi-site-high-availability-platform`.
`make help` lists every shortcut.

## Command reference

| Goal | Command | Make shortcut |
|------|---------|---------------|
| Check VM | `./scripts/check-prereqs.sh` | `make check` |
| Configure host (sudo once) | `./scripts/bootstrap-host.sh` | `make bootstrap` |
| Deploy / re-deploy both sites | `./scripts/deploy.sh` | `make deploy` |
| Status | `./scripts/status.sh` | `make status` |
| Full HA test with report | `./tests/run-ha-tests.sh` | `make test` |
| Fail Site A (workload) | `./scripts/simulate-failure.sh site-a fail` | `make fail-a` |
| Restore Site A (workload) | `./scripts/simulate-failure.sh site-a restore` | `make restore-a` |
| Cut Site A network | `./scripts/simulate-failure.sh site-a fail --mode network` | `make cut-a` |
| Restore Site A network | `./scripts/simulate-failure.sh site-a restore --mode network` | `make heal-a` |
| All checks and validation report | `./scripts/validate.sh` | `make validate` |
| Delete and rebuild both sites from code | `./scripts/rebuild.sh` | `make rebuild` |
| Remove the app and sites (asks first) | `./scripts/teardown.sh` | `make teardown` |
| Also uninstall K3s and host config (asks first) | `./scripts/teardown.sh --host` | `make teardown-host` |

## Using the application

| Where you are | URL |
|---------------|-----|
| Inside the Ubuntu VM (Firefox) | <http://127.0.0.1:8080> |
| On the Windows/VMware host | `http://<VM-IP>:8080`, e.g. <http://192.168.40.128:8080>. Find the VM IP with `hostname -I`. |
| Site A directly (VM only) | <http://172.16.10.10> |
| Site B directly (VM only) | <http://172.16.20.10> |
| HAProxy stats (VM only) | <http://127.0.0.1:8404/stats> |

Pages: `/` (which site served you), `/about` (explanation and status), `/health` (JSON),
`/api/info` (JSON with site, pod and node).

With curl:
```bash
curl -s http://127.0.0.1:8080/api/info | jq          # which site and pod answered
curl -sI http://127.0.0.1:8080/ | grep -i x-site-id   # header shows site-a or site-b
```

## Manual failover demonstration (for screenshots and the viva)

Use two terminals.

**Terminal 1**: watch which site answers, twice per second:
```bash
while true; do printf '%s  ' "$(date +%T)"; curl -s -m 2 http://127.0.0.1:8080/api/info | jq -r '.site_name + "  pod=" + .pod' || echo "no answer"; sleep 0.5; done
```

**Terminal 2**:
```bash
./scripts/status.sh                                   # 1. both sites UP, front end -> site-a
./scripts/simulate-failure.sh site-a fail             # 2. Site A workload fails
#    Terminal 1 switches to "Site B" within about 3 seconds
./scripts/status.sh                                   # 3. HAProxy: site-a DOWN, front end -> site-b
./scripts/simulate-failure.sh site-a restore          # 4. Site A comes back
#    Terminal 1 switches back to "Site A" (automatic failback)
./scripts/simulate-failure.sh site-a fail --mode network     # 5. optional: cut Site A's network
./scripts/simulate-failure.sh site-a restore --mode network  # 6. heal it
```
In the browser, keep refreshing <http://127.0.0.1:8080>. The banner changes from blue
**Site A** to green **Site B** and back. The HAProxy stats page shows `site-a` turning red (DOWN)
and green again.

## Rebuild from code

```bash
./scripts/rebuild.sh
```
This deletes both sites (application, namespaces, quotas and policies), recreates them with
Terraform and Kustomize from the repository, then runs the full HA test suite. For a complete
host rebuild, including K3s itself:
```bash
./scripts/teardown.sh --host      # type 'yes', then your sudo password
./scripts/bootstrap-host.sh
./scripts/deploy.sh
./tests/run-ha-tests.sh
```

## Teardown safety
* Both teardown modes ask you to type `yes` first.
* Only project resources are removed: the `site-a`/`site-b` namespaces, the application, the
  K3s installation, project files under `/usr/local`, the project's three UFW rules, the
  project's HAProxy config (Ubuntu's original is restored) and the site interfaces.
* Packages are left installed. Other UFW rules, other files and other VMs are never touched.

## Updating the application
1. Edit `application/app.py` and set a new `app_version` in `ansible/group_vars/all.yml`. Use
   the same version in `kubernetes/base/deployment.yaml` (the `image:` tag).
2. `./scripts/bootstrap-host.sh` rebuilds and imports the image (sudo needed for Docker).
3. `./scripts/deploy.sh` rolls it out. `maxUnavailable: 0` keeps each site serving during the
   rollout.
