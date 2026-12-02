# Progress log

Build log kept phase by phase (2026-12-02, Ubuntu 26.04 VMware VM).

| Phase | What was done | Outcome |
|-------|---------------|---------|
| 1. Inspect environment | Ubuntu 26.04.1, kernel 7.0, 2 vCPU, 7.2 GB RAM, about 4 GB free disk, VMnet8 NAT 192.168.40.0/24, internet OK. Tools: ansible 2.20, terraform 1.17, kubectl 1.37. Missing: docker, k3s, haproxy, gh. Existing lab routes 192.168.10/20/100.0/24 noted. sudo requires a password (sudo-rs). | Design decision: single K3s node, two isolated site namespaces, each on its own site network, behind HAProxy (architecture.md §1) |
| 2. Structure and application | Repo `multi-site-high-availability-platform`. Python stdlib app with `/`, `/about`, `/health`, `/api/info`. 10 unit tests. Pinned non-root Dockerfile. | Unit tests: 10/10 OK |
| 3. Site networking | Ansible `site_network`: dummy interfaces `ha-site-a` (172.16.10.0/24) and `ha-site-b` (172.16.20.0/24) through a systemd unit. Outage simulator `aegis-site-netctl`. | Rendered templates pass `bash -n` |
| 4. Kubernetes | Kustomize base plus two overlays (Service externalIPs on the site addresses, PDB, NetworkPolicy, hardened Deployment). Terraform module per site (namespace with PSA restricted, quota, limits, default-deny). | `kubectl kustomize` OK. `terraform validate` OK. |
| 5. Front end and failover | HAProxy: GET /health every 2 s, fall 2 / rise 2, Site B `backup`, loopback-only stats | Validated with `haproxy -c` during bootstrap |
| 6. Security | UFW least privilege, no docker group, narrow sudoers rule, K3s secrets encryption and no anonymous auth, kubeconfig 0600, secret scan | See security.md |
| 7. Automation | `bootstrap-host.sh`, `deploy.sh`, `status.sh`, `simulate-failure.sh`, `validate.sh`, `rebuild.sh`, `teardown.sh`, Makefile | All scripts pass `bash -n` |
| 7a. Bootstrap issues met | (1) sudo-rs broke Ansible become: fixed with `become_exe=/usr/bin/sudo.ws`. (2) unattended-upgrades held the dpkg lock: fixed with `lock_timeout: 900`. (3) VMware NAT DNS failure: fixed with apt retries. | See troubleshooting.md |
| 7b. Host built | `bootstrap-host.sh`: ok=39 changed=21 failed=0 (K3s v1.37.2+k3s1, HAProxy 3.2.25, Docker 29.1) | `reports/bootstrap-20261202-180816.log` |
| 8. Deploy and test | `deploy.sh`: Terraform 8 resources, both sites rolled out, both UP in HAProxy. The first HA run was 9/10: the T10 traffic generator was killed by `set -e` (test bug, fixed). T9 got a positive control. | HA suite 10/10 |
| 8a. Measurement fixes | Found that uutils `date +%N` gives non-monotonic timestamps, so switched to `$EPOCHREALTIME` and re-ran. T10 now measures the real gap between successful responses. | Timings trustworthy |
| 8b. Idempotency | The second Ansible run re-imported the image (BuildKit provenance timestamps). Fixed with `--provenance=false`. Re-run: changed=0. | `reports/bootstrap-20261202-182945.log` |
| 8c. Rebuild from code | `rebuild.sh`: 8 resources destroyed and recreated in 34 s, then HA 10/10 | `reports/rebuild-20261202-182459.log` |
| 8d. Tuning | HAProxy `fastinter 500ms` and 1 s timeouts: network-cut failover 7.7 s → 5.2 s, workload 3.4 s → 2.5 s, longest user-visible gap 8.2 s → 4.9 s | `reports/ha-test-20261202-183058.md` |
| 8e. Validation | `validate.sh`: 30 PASS, 0 FAIL, 0 NOT RUN | `reports/validation-report.md` |
| 9. Documentation | README, 13 docs, 4 Mermaid diagrams, screenshot checklist, viva Q&A, report template, all updated with measured results | `docs/` |
| 10. Publish | Secret scan, temporary sudo access removed, GitHub publication | see README |
