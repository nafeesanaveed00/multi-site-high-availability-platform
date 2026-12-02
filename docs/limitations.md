# Limitations, honest scope and future work

## Single failure domain
Site A and Site B are **simulated, logically isolated sites on one VMware VM**. They have separate
subnets, interfaces, namespaces, quotas, policies and application copies, but they share:

* one Ubuntu VM, kernel and K3s node (control plane and datastore);
* one HAProxy instance (the front end is a single point of failure);
* one VMware Workstation hypervisor and one physical PC, disk and power supply.

If any of these fail, **both** sites fail. The lab is **not** equivalent to two data centres.

## What the tests prove

| Proven (by executed tests) | Not proven |
|----------------------------|------------|
| Health checks detect a failed Site A **workload** and traffic moves to Site B in seconds | Survival of a VM, host, hypervisor, power or physical data-centre failure |
| Health checks detect a **site network cut** (Site A unreachable, pods still running) and traffic moves to Site B | Survival of a front-end (HAProxy) failure |
| Users still reach the same application, which identifies Site B | Real WAN behaviour (latency, packet loss, split-brain between independent sites) |
| Automatic failback when Site A recovers | Data consistency across sites: the app is stateless, so there is no data to replicate |
| Both sites are isolated from each other (network policies) | Behaviour under heavy load: no load testing was done |
| Both sites can be deleted and rebuilt from code (`rebuild.sh`) | Rebuilding the VM itself from code (manual VMware step) |

## Tool boundaries
* **Terraform** provisions the Kubernetes site layer. It does not create VMware Workstation VMs:
  Workstation has no officially supported Terraform provider or API in this setup (the vSphere
  provider needs ESXi/vCenter). Creating the VM is a documented manual step. No fake Terraform
  for VMware was written.
* **Keepalived** is not used. With one proxy node, a VRRP virtual IP adds no redundancy.
* **Prometheus/Grafana** are not deployed because only about 4 GB of disk is free. Monitoring
  evidence comes from the HAProxy stats page, `status.sh` and the per-request traffic CSV
  recorded by the test.
* **Failover is not instant.** HAProxy needs 2 failed checks (2 s interval, then 500 ms, with a 1 s timeout).
  Measured: 2.5 s for a workload failure and 5.2 s for a network cut.
  In a workload failure, requests in that window can fail (the test counts them). A network cut
  makes connections time out, which is slower than a refused connection, so more requests can
  fail in that window.
* **Service `externalIPs` is deprecated** in Kubernetes 1.37 (the API prints a warning). kube-proxy still
  implements it, as the tests show. A future version may remove it, and the replacement would be a
  LoadBalancer implementation such as K3s ServiceLB or MetalLB announcing the site IPs.
* The VM gets its IP by DHCP. If it changes, the front-end URL changes too. UFW rules use the
  subnet, not the IP.

## Future improvements
1. **Real multi-site:** the multi-VM design in architecture.md, with two K3s clusters, two
   HAProxy nodes with Keepalived VRRP and a router VM with `tc netem` WAN emulation.
2. **TLS** at the front end, with HTTP → HTTPS redirect and HSTS.
3. **CI pipeline** (GitHub Actions): ShellCheck, unit tests, `terraform validate`, Ansible lint,
   Trivy image scan and kubeconform.
4. **GitOps** (Argo CD/Flux) so each site reconciles itself from Git.
5. **Monitoring and alerting**: Prometheus with the HAProxy exporter and Alertmanager notifications
   on failover, on a machine with more disk.
6. **Stateful demo**: add a replicated datastore to show data surviving failover.
7. **Global load balancing / DNS failover** for geographically separate sites.
