# Viva questions and answers

### 1. What does "highly available" mean in your project?
The application stays reachable when part of the system fails. Here, if Site A's application
or its network fails, HAProxy detects it with health checks (measured 2.5 s and 5.2 s) and sends users
to Site B. When Site A recovers, traffic returns automatically. The test suite measures this.

### 2. Are Site A and Site B really two data centres?
No. They are simulated, logically isolated sites on one VMware VM. Each has its own subnet,
network interface, namespace, quota, network policy and copy of the application. Because they
share one VM, one K3s node, one HAProxy and one physical PC, a host failure would take down both.
I documented this as the single failure domain.

### 3. Why one K3s cluster instead of two?
The VM has 2 vCPUs and only about 4 GB of free disk. Two clusters on separate VMs, plus proxies
and a router, would not fit. A single node with two isolated site namespaces still demonstrates
every required behaviour reliably. The multi-VM design is documented as an optional upgrade.

### 4. How does HAProxy decide a site is down?
It sends `GET /health` to each site every 2 s (`inter 2s`). Once a check result changes, it
re-checks after 500 ms (`fastinter`). After 2 consecutive failures (`fall 2`) the server is
marked DOWN, and after 2 successes (`rise 2`) it is UP again. A failure is a refused connection,
a timeout over 1 s or any status other than 200.

### 5. What does `backup` mean on the Site B server line?
A backup server receives traffic only when all non-backup servers are DOWN. That makes Site A
the primary and Site B the standby (active/passive). Failback is automatic, because as soon as
Site A is UP again it becomes the active server.

### 6. What is the difference between your two failure tests?
* **Workload failure**: Site A's Deployment is scaled to 0. The pods are gone, the network is
  fine, and connections are refused.
* **Network failure**: an iptables rule drops all packets to 172.16.10.0/24. The pods keep
  running, but they are unreachable, as if the WAN link to Site A were cut. Connections time out.

Both cause failover. The network case shows that health checks detect unreachability, not just
crashed software.

### 7. How is each site's endpoint (172.16.10.10) connected to the pods?
It is a Kubernetes Service with `externalIPs: [172.16.10.10]`. The address lives on the
`ha-site-a` dummy interface. kube-proxy installs iptables rules that DNAT traffic for
172.16.10.10:80 to the **Ready** pods of the `site-a` namespace only.

### 8. What happens inside a site if one pod crashes?
Kubernetes handles it before HAProxy notices. The readiness probe removes the pod from the
Service, the other replica keeps serving, and the Deployment recreates the pod. The liveness
probe restarts a hung container. Site-level failover happens only when the whole site is
unhealthy.

### 9. What does "deployed and rebuilt entirely from code" mean here?
Everything after the VM exists is defined in Git. Ansible configures the host, Terraform creates
each site's namespace, quota, limits and default-deny policy, and Kustomize deploys the app.
`scripts/rebuild.sh` deletes both sites, recreates them from the repository and re-runs the
tests. `teardown.sh --host` followed by `bootstrap-host.sh` rebuilds K3s itself.

### 10. Why use both Terraform and Kustomize for Kubernetes?
They have different jobs. Terraform owns the long-lived **site infrastructure** (namespaces,
security labels, quotas, policies) and can detect drift with `terraform plan`. Kustomize owns the
frequently changed **application**, with one shared base and two small overlays, which guarantees
both sites run identical code. The application never duplicates Terraform's resources.

### 11. Why didn't you use Terraform to create the VMware VM?
VMware Workstation has no officially supported Terraform provider or API in this setup; the
vSphere provider needs ESXi/vCenter. Rather than write fake automation, I documented VM creation
as a manual step and used Terraform where it genuinely provisions resources.

### 12. Why no Keepalived?
Keepalived moves a virtual IP between two or more machines with VRRP. With only one proxy node
there is nothing to fail over to, so adding it would give no real redundancy. It is part of the
optional multi-VM design.

### 13. What is idempotency and where is it used?
Running something again changes nothing if the system is already in the desired state. The
Ansible roles, `terraform apply`, `kubectl apply` and `deploy.sh` are all idempotent. For
example, the image is re-imported into K3s only when its ID changes.

### 14. Which firewall rules did you add and why?
Default deny incoming. Allow 8080/tcp only from the VMware NAT subnet, so the host browser can
open the app. Allow traffic from the K3s pod (10.42.0.0/16) and service (10.43.0.0/16) networks,
which K3s needs so pods can reach the API server and DNS. Nothing is opened for 6443, 10250 or the
stats page (8404, bound to localhost).

### 15. How are the containers hardened?
They run as non-root (UID 10001) with a read-only root filesystem, no privilege escalation, all
Linux capabilities dropped, the default seccomp profile, no service-account token, and CPU and
memory limits. The namespaces enforce Pod Security "restricted", so the API server would reject
a pod that breaks these rules.

### 16. How do network policies isolate the sites?
Terraform adds a default-deny (ingress and egress) policy in each site. The app's own policy
allows only TCP 8080 from the host and from pods in the same namespace, and excludes the whole
pod network otherwise. Test T9 starts a pod in Site B (and one in another namespace) and shows
that neither can connect to a Site A pod, while the host can.

### 17. Why is the user not in the docker group?
Membership in the docker group is effectively root access, because any container can mount the
host filesystem. Image builds go through Ansible with sudo instead.

### 18. Where are the secrets?
The project needs none in Git. The only credential is the K3s kubeconfig, kept at
`~/.kube/aegis-k3s.yaml` with mode 0600 and git-ignored. Terraform state is git-ignored too.
`validate.sh` scans tracked files for secret patterns before publishing.

### 19. How long does failover take, and do users see errors?
The measured values are in the latest `reports/ha-test-*.md` (T5, T8, T10). The theoretical
measured values are 2.5 s for a workload failure and 5.2 s for a network cut. Tuning HAProxy
(`fastinter`, 1 s timeouts) reduced the network case from 7.7 s. During that window some requests can fail, because
HAProxy still believes Site A is up. The test's continuous traffic generator counts exactly how
many failed and reports overall availability.

### 20. How could failover be made faster or invisible to users?
Use shorter check intervals (at the cost of more false positives), active/active load balancing
of both sites, or HAProxy `observe layer7` with `on-error mark-down` so that real user errors
mark the server down immediately. Client retries and a redundant front end would also help.

### 21. What is the single biggest weakness of the lab, and how would you fix it?
Everything shares one VM, and HAProxy is a single point of failure. The fix is the multi-VM
design: separate site VMs and networks, a K3s cluster per site, two HAProxy nodes with a
Keepalived VIP, ideally on separate physical hosts.

### 22. Why K3s rather than full Kubernetes (kubeadm)?
K3s is a certified Kubernetes distribution packaged as one binary with an embedded datastore,
flannel CNI and a network-policy controller. It needs about 1 GB RAM, which fits a 2 vCPU lab VM.
kubeadm would need more resources and setup without adding value for this goal.

### 23. Why HAProxy and not the Kubernetes Ingress for failover?
The front end must sit **outside** the sites, so that it can keep working when one site is down
and choose between sites. An ingress controller lives inside a cluster. HAProxy gives explicit
active health checks, backup servers and a stats page.

### 24. What would change for a stateful application (with a database)?
Data would need replicating between sites (e.g. PostgreSQL streaming replication). Promoting the
standby on failover would need fencing to avoid split-brain, and failback would need planning,
because the old primary must resync first. This app is deliberately stateless, which is stated
as a limitation.
