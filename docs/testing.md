# Testing, failover demonstration and results

All results below come from commands that were **actually executed** on the lab VM on
2026-12-02. The raw evidence is in [`reports/`](../reports).

## 1. Test levels

| Level | Tool | What it checks |
|-------|------|----------------|
| Unit | `python3 -m unittest discover -s tests` | 10 tests of the app: health, pages, JSON, 404/405, security headers, HTML escaping |
| Static | `scripts/validate.sh` | bash -n, ShellCheck, Python compile, terraform fmt/validate, ansible syntax-check, kustomize render, `haproxy -c`, secret scan |
| Host | `scripts/validate.sh` | Docker build, services active, site interfaces, stats page loopback-only, UFW rules |
| Live platform | `scripts/validate.sh` | node Ready, server-side dry run, **Terraform drift = none**, rollouts, pod hardening, Pod Security, policies, endpoints, front end (localhost and LAN IP), HAProxy checks |
| HA | `tests/run-ha-tests.sh` | T1–T10 below |
| Rebuild | `scripts/rebuild.sh` | delete both sites, rebuild from code, re-run HA tests |
| Idempotency | `scripts/bootstrap-host.sh` re-run | a second Ansible run makes **0 changes** |

## 2. HA test suite (`tests/run-ha-tests.sh`)

| ID | Required step | How it is tested | Pass condition |
|----|---------------|------------------|----------------|
| T1 | Check Site A individually | `GET http://172.16.10.10/health` | 200, `status=ok`, `X-Site-Id: site-a` |
| T2 | Check Site B individually | `GET http://172.16.20.10/health` | 200, `site-b` |
| T3 | Check the front end | `GET http://127.0.0.1:8080/` and `/api/info` | 200 and valid JSON |
| T4 | Identify the serving site | `X-Site-Id` header and HAProxy stats CSV | served by site-a; both UP |
| T5 | Simulate Site A failure; proxy detects it | scale `site-a/aegis-web` to 0; poll the front end every 0.5 s | switches to site-b within 30 s; HAProxy site-a = DOWN |
| T6 | App reachable, identifies Site B | `GET /` | 200, page shows "Site B" |
| T7 | Restore Site A; failback | scale back to 2 | front end back on site-a within 90 s |
| T8 | Site-level **network** outage (extra) | `aegis-site-netctl cut site-a` (drops all traffic to 172.16.10.0/24; pods keep running), then restore | failover to B, then failback to A |
| T9 | Site isolation (extra) | probe pods in `site-b` and `default` try TCP to a Site A pod IP; the host tries the same; a positive control probe connects to kube-dns | site-b and default **BLOCKED**, host allowed, control CONNECTED |
| T10 | User impact (extra) | a background "user" requests the front end every 0.25 s (2 s timeout) for the whole test | ≥ 90 % OK and both sites seen |

Step 8 (save timestamped output and a pass/fail report) is satisfied by every run, which writes
`reports/ha-test-<ts>.log`, `reports/ha-test-<ts>.md` and `reports/ha-traffic-<ts>.csv`.
Site A is **always restored** on exit (bash `trap`), even if a test fails.

## 3. Actual results

Latest run, with the published app version 1.0.1 and right after a rebuild from code:
[`reports/ha-test-20261202-190121.md`](../reports/ha-test-20261202-190121.md): **PASS, 10/10.** T5 3.1 s,
T7 7.5 s, T8 5.1 s / 2.1 s, T10 95.79 % (longest gap 4.8 s). Rebuild from code took 23 s.

### Detailed run (app 1.0.0)

From [`reports/ha-test-20261202-183058.md`](../reports/ha-test-20261202-183058.md): **PASS, 10/10.**

| ID | Result | Measured |
|----|--------|----------|
| T1 | PASS | Site A endpoint 200, answered by site-a |
| T2 | PASS | Site B endpoint 200, answered by site-b |
| T3 | PASS | front end 200, `/api/info` site-a |
| T4 | PASS | served by site-a; HAProxy site-a=UP, site-b=UP |
| T5 | PASS | **failover to Site B in 2.5 s**; HAProxy site-a=DOWN |
| T6 | PASS | page shows "Site B", `X-Site-Id=site-b` |
| T7 | PASS | **failback 18.3 s after restore** (includes container start and readiness) |
| T8 | PASS | **network-outage failover in 5.2 s** (Site A pods still Running: 2); failback 1.3 s after the link was restored |
| T9 | PASS | site-b → site-a pod BLOCKED; default → site-a pod BLOCKED; host → pod allowed; control → kube-dns CONNECTED |
| T10 | PASS | 184 requests: **182 OK (98.91 %)**, 2 failed (client timeouts); longest gap between successful responses **4.9 s** (during the network cut); site-a 127, site-b 55 |

### Repeatability (all runs kept in reports/)

| Run | HAProxy timers | T5 failover | T8 failover | T10 availability | Longest gap | Result |
|-----|----------------|-------------|-------------|------------------|-------------|--------|
| 20261202-182534 (after rebuild) | inter 2s, check timeout 2s, connect 3s | 3.4 s | 7.7 s | 97.28 % | 8.2 s* | PASS |
| 20261202-182741 | **tuned**: + fastinter 500ms, check/connect timeout 1s | 2.6 s | 5.1 s | 97.87 % | 4.9 s | PASS |
| 20261202-183058 | tuned | 2.5 s | 5.2 s | 98.91 % | 4.9 s | PASS |
| 20261202-190121 (v1.0.1, after rebuild) | tuned | 3.1 s | 5.1 s | 95.79 % | 4.8 s | PASS |

\* computed afterwards from that run's traffic CSV with the same formula.

**Interpretation:**
* *Workload* failure is detected fast (about 2.5 s). With no endpoints, kube-proxy rejects the
  connection immediately, so the health check fails at once.
* A *network* cut is slower (about 5 s). Dropped packets give no answer, so each check must wait
  for its 1 s timeout.
* A few user requests fail during the detection window, because HAProxy still believes Site A is
  up. This is normal for health-check-based failover, and the suite counts these failures
  instead of hiding them.
* Failback after a *workload* failure takes longer than failover (≈ 15–18 s). That is expected:
  new pods must start and pass their readiness probe before HAProxy sees two good checks. This
  is safe behaviour, because traffic returns only to a ready site.

## 4. Rebuild from code
[`reports/rebuild-20261202-182459.log`](../reports/rebuild-20261202-182459.log): `scripts/rebuild.sh`
removed both applications, ran `terraform destroy` (**8 resources destroyed**: 2 × namespace,
quota, limit range, default-deny policy), recreated everything with Terraform and Kustomize, and
waited for HAProxy to see both sites UP. **Rebuild from code took 34 s.** The HA suite then
passed 10/10 on the rebuilt platform.

## 5. Host automation and idempotency
* [`reports/bootstrap-20261202-180816.log`](../reports/bootstrap-20261202-180816.log): first
  successful host build. `ok=39 changed=21 failed=0`.
* [`reports/bootstrap-20261202-182945.log`](../reports/bootstrap-20261202-182945.log): re-run on
  the configured host. **`changed=0 failed=0`**, so the host configuration is idempotent.

## 6. Validation report
* Run with sudo available ([`reports/validation-20261202-183409.log`](../reports/validation-20261202-183409.log)): **30 PASS, 0 FAIL, 0 NOT RUN.**
* Latest run as the normal user, after the temporary sudo access was removed
  ([`reports/validation-report.md`](../reports/validation-report.md)): **28 PASS, 0 FAIL, 2 NOT RUN**.
  The Docker build and UFW checks need root, so they are reported as NOT RUN and not assumed. The
  v1.0.1 image build itself ran in `reports/bootstrap-20261202-185745.log`.


It covers every check type requested: shell syntax, ShellCheck, Python compile and tests, Docker
build, Kubernetes server-side validation and rollout status, Terraform fmt/init/validate/plan
(no drift), Ansible syntax-check, HAProxy config validation, firewall/service status,
application health, front-end HTTP (localhost and LAN IP) and the HA suite.

## 7. Problems found by testing and fixed

| Problem | Found by | Fix |
|---------|----------|-----|
| The traffic generator stopped after 2 requests (T10 FAIL in the first run). `set -e` inherited from `lib.sh` killed the background loop. | first HA run | errexit disabled inside the generator; the suite checks that the generator is still alive |
| T9 could pass for the wrong reason (a probe that cannot connect anywhere would also read "BLOCKED") | review of T9 output | positive control added: the same probe must connect to kube-dns |
| Re-running Ansible re-imported the image every time (not idempotent) | idempotency re-run | BuildKit provenance attestations embed timestamps; build with `--provenance=false --sbom=false` |
| Traffic timestamps went backwards by up to 0.8 s, which made the timing figures unreliable | timeline analysis of the traffic CSV | `date +%s%N` from Ubuntu 26.04's **uutils coreutils** mis-formats sub-second fields; replaced with bash `$EPOCHREALTIME`. Earlier runs were discarded. |
| "Longest failure ~0.8 s" understated outages (it assumed 0.25 s per failed request, but a failure takes up to 2 s) | review of T10 | now measured as the largest gap between successful responses |
| 8.2 s outage window during a network cut | measurement | HAProxy `fastinter 500ms`, check/connect timeout 1 s, which cut it to 4.9 s |
| The web page showed without styling: `COPY --chmod=0644` also set 0644 on the `/app/static` directory, so the non-root app could not read `style.css` (HTTP 404) | real browser screenshot | permissions set with an explicit `RUN chmod` (directory 0755). Released as v1.0.1. T3 now also checks that the stylesheet returns 200. |

### Not executed
* `scripts/teardown.sh --host` (full host teardown) was **not run** on the lab VM, because it would
  uninstall the working platform before submission. Its playbook `ansible/teardown.yml` passes
  `ansible-playbook --syntax-check`. The application-level teardown (`teardown.sh` without
  `--host`) **was** executed as part of every `rebuild.sh` run.

## 8. What the tests cannot prove
See [limitations.md](limitations.md). In short: no host, hypervisor, HAProxy or physical-site
failure was (or can be) tested on one VM.

## 9. Run it yourself
```bash
./tests/run-ha-tests.sh          # about 75 s; prints PASS/FAIL per test and writes reports/
./scripts/validate.sh            # about 25 s; writes reports/validation-report.md
./scripts/rebuild.sh             # about 2 min; rebuild from code plus the HA suite
```
