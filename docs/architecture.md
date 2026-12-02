# Architecture

```mermaid
%% Aegis multi-site HA platform - logical architecture (as implemented)
flowchart TB
  user["User browser<br/>(VMware host or VM)"]
  subgraph vm["Ubuntu 26.04 VMware VM - single physical failure domain"]
    direction TB
    ufw{{"UFW firewall<br/>8080/tcp allowed from 192.168.40.0/24 only"}}
    haproxy["HAProxy front end :8080<br/>health check GET /health every 2 s<br/>site-a = primary, site-b = backup"]
    stats["HAProxy stats<br/>127.0.0.1:8404 (loopback only)"]
    subgraph k3s["K3s v1.37.2 single-node cluster"]
      direction LR
      subgraph sa["Site A - namespace site-a<br/>subnet 172.16.10.0/24"]
        sva["Service aegis-web<br/>externalIP 172.16.10.10:80"]
        pa1["Pod aegis-web"]
        pa2["Pod aegis-web"]
        sva --> pa1 & pa2
      end
      subgraph sb["Site B - namespace site-b<br/>subnet 172.16.20.0/24"]
        svb["Service aegis-web<br/>externalIP 172.16.20.10:80"]
        pb1["Pod aegis-web"]
        pb2["Pod aegis-web"]
        svb --> pb1 & pb2
      end
    end
    haproxy -- "active" --> sva
    haproxy -. "backup (only if Site A is DOWN)" .-> svb
    haproxy --- stats
  end
  user --> ufw --> haproxy

  subgraph code["Git repository - everything built from code"]
    ans["Ansible<br/>host: packages, site networks,<br/>UFW, K3s, image, HAProxy"]
    tf["Terraform (kubernetes provider)<br/>site namespaces, quotas,<br/>limits, default-deny policies"]
    kz["Kustomize<br/>application per site"]
    tests["tests/run-ha-tests.sh<br/>failover + failback evidence"]
  end
  ans -.-> vm
  tf -.-> k3s
  kz -.-> k3s
  tests -.-> haproxy
```
*(Source: [diagrams/architecture.mmd](../diagrams/architecture.mmd). GitHub renders this diagram. For the report, paste the source into <https://mermaid.live> and export a PNG.)*

## 1. Resource-aware design decision

The Ubuntu VM was inspected before anything was designed:

| Resource | Found | Consequence |
|----------|-------|-------------|
| OS | Ubuntu 26.04.1 LTS, kernel 7.0 | K3s v1.37 and current packages are supported |
| CPU | 2 vCPU (AMD Ryzen 5 5600U, VMware) | Enough for **one** K3s node; not for 4-6 VMs |
| RAM | 7.2 GB | One K3s node uses about 1 GB; several VMs would leave nothing to spare |
| Disk | 20 GB, **about 4 GB free** | Rules out extra VMs, Prometheus/Grafana and large images |
| Network | VMnet8 NAT 192.168.40.0/24 with internet | Packages and images can be downloaded |
| Existing work | SNA-Project1 lab uses 192.168.10/20/100.0/24 | New subnets chosen to avoid any clash |

**Decision:** a **single K3s cluster with two site-labelled, isolated workloads**, each on its
own logical site network, behind a health-checking HAProxy. On this hardware it works
reliably and demonstrates every required behaviour. A larger multi-VM design (two clusters,
two proxies with Keepalived and a router VM) is described in section 5 as an **optional
design that is not implemented**.

## 2. How a "site" is simulated

Each site has its own network identity **and** its own platform resources:

| Site property | Site A | Site B |
|---------------|--------|--------|
| Linux interface (dummy) | `ha-site-a` | `ha-site-b` |
| Site subnet | 172.16.10.0/24 | 172.16.20.0/24 |
| Site gateway address | 172.16.10.1 | 172.16.20.1 |
| Site endpoint (Service externalIP) | 172.16.10.10:80 | 172.16.20.10:80 |
| Kubernetes namespace | `site-a` | `site-b` |
| Role in HAProxy | primary (active) | backup |
| Application replicas | 2 | 2 |
| Quota | 6 pods, 500m/256Mi requests | same |
| Network policy | default-deny + allow TCP 8080 from host/same site | same |
| Page accent colour | blue | green |

The sites are **isolated from each other**. A pod in Site B cannot open a connection to a pod in
Site A, and the reverse is also true (tested in T9). The application copies share no state.
Each site can be failed independently in two ways:

* **Workload failure:** the site's Deployment is scaled to 0. The application is gone, the
  network is still up.
* **Site network failure:** all traffic to the site subnet is dropped, as if the link to that
  site were cut. The pods keep running, but nobody can reach them.

## 3. Request path

1. A browser opens `http://192.168.40.128:8080`. UFW allows this only from the local
   VMware network.
2. **HAProxy** (`fe_aegis`) receives the request. It forwards to Site A
   (`172.16.10.10:80`) while Site A's health check passes. It uses Site B (`172.16.20.10:80`,
   marked `backup`) only when Site A is DOWN.
3. The site endpoint is a Kubernetes **Service externalIP**. kube-proxy translates
   (DNATs) the request to one of that site's Ready pods.
4. The pod answers. The page and the `X-Site-Id` response header say which site served it.

Health checking: `GET /health` every 2 s. After a change is first noticed, the next check comes after
500 ms (`fastinter`). 2 failures mark a site DOWN, and 2 successes mark it UP. Check and connect
timeouts are 1 s. **Measured failover: 2.5 s for a workload failure and 5.2 s for a site network cut**
(see testing.md). Failback to Site A is automatic once it is healthy again.
Inside each site, Kubernetes readiness probes remove unhealthy pods, and liveness probes
restart hung ones.

## 4. Technology choices

| Tool | Used for | Why |
|------|----------|-----|
| **Ubuntu 26.04 + VMware Workstation** | Host | Given environment |
| **K3s** | Kubernetes | Lightweight (one binary, about 1 GB RAM), certified Kubernetes. Traefik and ServiceLB are disabled because HAProxy is the front end. |
| **containerd (in K3s)** | Container runtime | Built into K3s |
| **Docker + buildx** | Building the app image | Standard Dockerfile build. The image is imported into K3s containerd, so no registry is needed. |
| **Kustomize** (in kubectl) | Application manifests | One shared base and two small site overlays. The two sites are guaranteed identical except for their identity. |
| **Terraform** (hashicorp/kubernetes ~> 3.6) | Site infrastructure layer: namespaces, Pod Security labels, quotas, limit ranges, default-deny policies | Declarative, with plan and drift detection (`terraform plan` shows "no changes"). Terraform genuinely provisions these resources. It does **not** create the VMware VM, because VMware Workstation has no supported Terraform provider (see limitations). |
| **Ansible** | Host configuration: packages, site networks, UFW, K3s, image, HAProxy, outage simulator, SSH hardening | Idempotent, readable, re-runnable. It runs locally (`ansible_connection=local`). |
| **HAProxy 3.2** | Health-checked front end, failover and failback | Mature L7 proxy with active health checks, `backup` servers and a stats page |
| **UFW** | Host firewall | Ubuntu's standard firewall front end |
| **Bash / Python** | Scripts, tests and the app (Python standard library only) | No extra dependencies to install or patch |
| **Git / GitHub** | Version control and publication | Required |

**Deliberately not used**
* **Keepalived:** there is only one proxy node. A VRRP virtual IP on a single node gives no
  redundancy, and adding it would be misleading. It belongs in the multi-VM design below.
* **Prometheus/Grafana:** the stack needs roughly 1–2 GB of disk and about 1 GB of RAM, and the
  disk only has about 4 GB free. The HAProxy stats page (`127.0.0.1:8404/stats`), the
  scripts and the test traffic CSV provide the monitoring evidence instead.
* **Ingress controller (Traefik):** not needed. HAProxy is the single entry point.

## 5. Optional multi-VM design (not implemented)

```mermaid
%% OPTIONAL design (NOT implemented here - needs ~6 VMs / 12+ GB RAM):
%% real per-site clusters and redundant proxies.
flowchart TB
  vip["VRRP virtual IP (Keepalived)"]
  subgraph A["Site A - VMnet2 172.16.10.0/24"]
    lba["lb-a HAProxy + Keepalived MASTER"]
    ka["k3s-a (own cluster)"]
  end
  subgraph B["Site B - VMnet3 172.16.20.0/24"]
    lbb["lb-b HAProxy + Keepalived BACKUP"]
    kb["k3s-b (own cluster)"]
  end
  r["router VM (inter-site routing, tc netem WAN latency)"]
  vip --> lba & lbb
  lba --> ka
  lba -.-> kb
  lbb --> kb
  lbb -.-> ka
  A --- r --- B
```

With about 12–16 GB RAM and 60 GB disk, each site could be made genuinely independent:

* separate host-only VMware networks per site (VMnet2/VMnet3) joined by a router VM;
* one K3s cluster per site (`k3s-a`, `k3s-b`);
* two HAProxy nodes (`lb-a`, `lb-b`) sharing a **Keepalived** VRRP virtual IP, so the front end
  is redundant too;
* Terraform with two `kubernetes` provider aliases deploying to both clusters;
* the same Ansible roles applied over SSH instead of locally.

This repository's code was written so the move is incremental: the Kustomize overlays, the
Terraform site module and the HAProxy configuration stay the same, and only the inventory and
the addresses change. Even that design would still share one physical PC.
