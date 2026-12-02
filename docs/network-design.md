# Network design

```mermaid
%% Aegis network design (addresses as implemented)
flowchart LR
  host["VMware host<br/>(Windows/Linux)"]
  nat["VMware NAT network VMnet8<br/>192.168.40.0/24<br/>gateway/DNS 192.168.40.2"]
  subgraph vm["Ubuntu VM"]
    ens33["ens33<br/>192.168.40.128/24 (DHCP)"]
    hap["HAProxy<br/>*:8080 front end<br/>127.0.0.1:8404 stats"]
    subgraph siteA["ha-site-a (dummy iface) - Site A 172.16.10.0/24"]
      gwa["gateway 172.16.10.1"]
      epa["site endpoint 172.16.10.10:80"]
    end
    subgraph siteB["ha-site-b (dummy iface) - Site B 172.16.20.0/24"]
      gwb["gateway 172.16.20.1"]
      epb["site endpoint 172.16.20.10:80"]
    end
    subgraph cluster["K3s internal networks"]
      pods["Pod CIDR 10.42.0.0/16 (flannel, cni0 10.42.0.1)"]
      svcs["Service CIDR 10.43.0.0/16"]
      api["API server :6443 (blocked by UFW from outside)"]
    end
  end
  host --- nat --- ens33 --> hap
  hap -->|"health check + traffic"| epa
  hap -.->|"backup"| epb
  epa -->|"kube-proxy DNAT"| pods
  epb -->|"kube-proxy DNAT"| pods
```

## IP plan

| Network | CIDR | Gateway | Purpose | Created by |
|---------|------|---------|---------|------------|
| VMware NAT (VMnet8) | 192.168.40.0/24 | 192.168.40.2 (also DNS) | VM uplink, user access, internet | VMware (existing) |
| Site A | **172.16.10.0/24** | 172.16.10.1 | Site A network identity and endpoint | Ansible `site_network` |
| Site B | **172.16.20.0/24** | 172.16.20.1 | Site B network identity and endpoint | Ansible `site_network` |
| K3s pods | 10.42.0.0/16 | 10.42.0.1 (cni0) | Pod IPs (flannel VXLAN) | K3s |
| K3s services | 10.43.0.0/16 | — | ClusterIP services | K3s |
| Reserved, not used | 192.168.10/20/100.0/24 | — | Existing SNA-Project1 lab routes | — |

Docker's default bridge (172.17.0.0/16) does not overlap 172.16.10/20.0/24.

## Interfaces and addresses on the VM

| Interface | Addresses | Notes |
|-----------|-----------|-------|
| `ens33` | 192.168.40.128/24 (DHCP) | If DHCP gives a different address, use the new one in the URL. Nothing else depends on it. |
| `ha-site-a` | 172.16.10.1/24, 172.16.10.10/24 | Dummy interface brought up at boot by `aegis-site-network.service` |
| `ha-site-b` | 172.16.20.1/24, 172.16.20.10/24 | same |
| `cni0`, `flannel.1` | 10.42.0.1/24, … | Managed by K3s |

## Routing

* The default route goes via 192.168.40.2 (VMware NAT). It is unchanged.
* `172.16.10.0/24 dev ha-site-a` and `172.16.20.0/24 dev ha-site-b` are connected routes,
  created automatically with the interfaces.
* Traffic to a site endpoint is translated by kube-proxy (iptables `KUBE-SERVICES`, external
  IPs) to that site's pods on `cni0`. Only pods of that site are endpoints of its Service.
* **Inter-site connectivity:** both site networks are attached to the same host, which routes
  between them (`ip_forward=1`, needed by Kubernetes). Application-level traffic between the
  sites is blocked by Kubernetes network policies (each site denies everything except TCP 8080
  from the host and from its own pods). That gives isolated sites with one controlled entry
  path through the front end.

## DNS assumptions
* The VM resolves internet names through VMware's DNS forwarder 192.168.40.2. This is needed only
  for installation (apt, get.k3s.io, Docker Hub, Terraform registry, GitHub).
* The application uses no DNS. HAProxy uses literal site IPs, so a DNS failure cannot break
  failover.
* CoreDNS runs inside K3s for cluster use. The app pods are not allowed egress at all, so they
  make no DNS queries.

## Service ports

| Port | Bound on | Service | Who may reach it |
|------|----------|---------|------------------|
| 8080/tcp | all interfaces | HAProxy front end (the application) | 192.168.40.0/24 (UFW), localhost |
| 8404/tcp | **127.0.0.1 only** | HAProxy stats page | local user on the VM only |
| 80/tcp | 172.16.10.10, 172.16.20.10 | Site endpoints (kube-proxy) | local host (HAProxy, tests) |
| 8080/tcp | pod IPs | App containers | host and same-site pods (NetworkPolicy) |
| 6443/tcp | all interfaces | Kubernetes API (K3s) | localhost and pods only; **blocked by UFW** from the LAN |
| 10250/tcp | all interfaces | kubelet | localhost and pods only; **blocked by UFW** |
| 8472/udp | — | flannel VXLAN (single node, unused externally) | blocked by UFW |
| 22/tcp | — | No SSH server installed | — |

## Firewall (UFW) rules added by Ansible

```
Default: deny (incoming), allow (outgoing)
8080/tcp      ALLOW IN  192.168.40.0/24   # aegis-frontend
Anywhere      ALLOW IN  10.42.0.0/16      # aegis-k3s-internal (pods -> API server, DNS)
Anywhere      ALLOW IN  10.43.0.0/16      # aegis-k3s-internal (service network)
```
UFW is never reset, so rules from other projects stay (on the lab VM, a `22/tcp` rule from the
earlier SNA lab, from 192.168.20.0/24, was left in place). The allowed LAN CIDR is detected from the
VM's default route, which means a different VMware NAT subnet is handled automatically.

## Simulated site network outage
`/usr/local/sbin/aegis-site-netctl cut site-a` adds a single iptables rule in a dedicated
`raw`-table chain (`AEGIS-SITE-CUT`) that drops every packet addressed to 172.16.10.0/24. That is
how a severed WAN link to Site A would look: the pods keep running, but nobody can reach them.
`restore site-a` deletes the rule. The helper accepts only these fixed arguments.
