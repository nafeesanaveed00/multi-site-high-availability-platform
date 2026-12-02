# Security controls

The guiding rule is **least privilege**: open only what the demonstration needs, run nothing
as root that does not have to, and keep secrets out of Git.

## Host (Ubuntu VM)

| Control | Implementation | Where |
|---------|----------------|-------|
| Host firewall | UFW default **deny incoming**. Only `8080/tcp` from the local VMware NAT subnet, plus the K3s pod/service CIDRs that K3s requires. | `ansible/roles/firewall` |
| No exposed admin interfaces | Kubernetes API (6443), kubelet (10250) and flannel (8472) have no UFW allow rule. The HAProxy stats page listens on **127.0.0.1** only. The HAProxy admin socket is root-only (`mode 600`). | `haproxy/haproxy.cfg`, firewall role |
| No unnecessary remote root login | No SSH server is installed on this VM. If one is installed later, the `ssh_hardening` role adds `PermitRootLogin no`, `MaxAuthTries 3` and no X11/agent forwarding, validated with `sshd -t`. Password authentication is deliberately not changed, to avoid a lock-out. | `ansible/roles/ssh_hardening` |
| Least-privilege operator | Daily work (kubectl, terraform, tests) runs as the normal user. sudo is needed only for `bootstrap-host.sh` and `teardown.sh --host`. | scripts |
| Docker group avoided | The user is **not** added to the `docker` group (that is equivalent to root). Images are built by Ansible with sudo. | `ansible/roles/app_image` |
| Narrow sudo rule | The user may run exactly one program without a password: `/usr/local/sbin/aegis-site-netctl` (root-owned, 0755), which accepts only `cut/restore site-a/site-b`, `restore-all` and `status`. The sudoers file is validated with `visudo -cf`. | `ansible/roles/site_netctl` |
| Kubeconfig protection | K3s writes its admin kubeconfig with mode `0600`. The user copy `~/.kube/aegis-k3s.yaml` is `0600` in a `0700` directory. It is never committed (`.gitignore`). | `ansible/roles/k3s` |
| Secrets encryption at rest | K3s `secrets-encryption: true` encrypts Kubernetes Secrets in its datastore | `k3s/templates/config.yaml.j2` |
| Anonymous API access disabled | `kube-apiserver-arg: anonymous-auth=false` | same |
| Pinned versions | K3s `v1.37.2+k3s1` (the installer verifies its SHA-256), base image `python:3.13.13-alpine3.23`, Terraform provider `~> 3.6` with a checksum lock file, Ubuntu packages from the official archive | various |

## Kubernetes / containers

| Control | Implementation |
|---------|----------------|
| Pod Security Admission | Both site namespaces enforce the **`restricted`** profile (set by Terraform). Pods that run as root or keep capabilities are rejected by the API server. |
| Non-root container | Image `USER 10001`. Pod `runAsNonRoot: true`, `runAsUser: 10001`. |
| Read-only root filesystem | `readOnlyRootFilesystem: true`. The app needs no writable paths, and its code files are root-owned and read-only. |
| No privilege escalation, no capabilities | `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault` |
| No API credentials | Dedicated ServiceAccount with no RBAC bindings. `automountServiceAccountToken: false`. |
| Resource limits | Per container: requests 25m CPU / 32Mi, limits 200m / 96Mi. Per site: ResourceQuota (6 pods, 1 CPU, 512Mi) and a LimitRange with defaults. |
| Network policies | Terraform installs **default-deny ingress and egress** in each site. The app policy allows only TCP 8080 from the host and from pods of the same site. The app has **no egress at all**, so even a compromised pod cannot call out. Cross-site traffic is blocked (verified by test T9). |
| Small attack surface | The app uses only the Python standard library (no third-party packages). It is read-only (POST/PUT/DELETE → 405) and sends security headers (CSP `default-src 'none'`, `X-Frame-Options: DENY`, `nosniff`, `no-referrer`). All dynamic output is HTML-escaped (unit-tested). |
| Availability | 2 replicas per site, a PodDisruptionBudget (`minAvailable: 1`), readiness/liveness probes, and rolling updates with `maxUnavailable: 0` |

## Secrets and Git hygiene
* This project needs **no passwords, tokens or keys** in its configuration, so there is no
  `.env.example`. The only credential is the K3s kubeconfig, which stays in `~/.kube` with mode 0600.
* `.gitignore` excludes `.env`, keys, kubeconfigs, Terraform state (it describes the live
  cluster) and the `.terraform/` plugin cache. `.terraform.lock.hcl` is committed on purpose,
  because it pins provider checksums.
* `scripts/validate.sh` runs a secret-pattern scan over all tracked files (private keys, GitHub
  tokens, AWS keys, kubeconfig client keys, `password=`). It also checks that no state or
  kubeconfig file is tracked.
* Commits use the GitHub `noreply` e-mail address, not a personal address.
* GitHub authentication uses the official `gh auth login` browser flow. No token is ever written
  to a file, a URL or a command line.

## Residual risks and lab-only compromises

| Risk / compromise | Why accepted here | Production fix |
|-------------------|-------------------|----------------|
| Plain HTTP on 8080, no TLS | Lab on a private NAT network. Certificates would need a PKI or a domain. | Terminate TLS in HAProxy (Let's Encrypt or an internal CA) and redirect 80 → 443 |
| Single HAProxy instance = single point of failure | Only one VM is available | Two proxies plus Keepalived VRRP (see the optional design) |
| Both sites on one host and one K3s node | Hardware limits | Separate clusters in separate failure domains |
| K3s API listens on all interfaces (blocked by UFW) | Pods reach the API through the node IP. Binding to loopback breaks in-cluster access. | Separate control-plane network and API allow-lists |
| Images are not signed, no vulnerability scanning | No registry or scanner is installed (disk limit) | Trivy/Grype in CI, cosign signatures, a private registry |
| `NOPASSWD` sudo rule for the outage simulator | Lets the tests cut a site network without a password prompt. The program accepts only fixed arguments. | Remove the rule outside lab use (`teardown.sh --host` does this) |
| The operator holds the cluster-admin kubeconfig | Single-person lab | Per-user RBAC with least-privilege roles |
| Unattended upgrades can change package versions | Security updates are more valuable than strict pinning for apt packages | Pin with apt preferences or build golden images |
| UFW allows all traffic from the pod/service CIDRs | Required by K3s on UFW hosts (pods → API server, DNS) | Network-level segmentation of the node |
