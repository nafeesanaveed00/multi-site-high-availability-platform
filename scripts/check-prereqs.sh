#!/usr/bin/env bash
# Checks that this Ubuntu VM can run the platform. Read-only: changes nothing.
source "$(dirname "$0")/lib.sh"

fail=0
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else warn "$1 -> $3"; fail=1; fi; }

info "Environment check for $(hostname)"
. /etc/os-release
check "Ubuntu detected ($PRETTY_NAME)"          '[[ $ID == ubuntu ]]'                        "This project is written for Ubuntu."
cpus=$(nproc); mem_mb=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)
disk_gb=$(df -BG --output=avail / | tail -1 | tr -dc 0-9)
check "CPUs: $cpus (need >= 2)"                 '(( cpus >= 2 ))'                            "Give the VM at least 2 vCPUs in VMware settings."
check "RAM: ${mem_mb} MB (need >= 3500)"        '(( mem_mb >= 3500 ))'                       "Give the VM at least 4 GB RAM in VMware settings."
# about 1.7 GB is consumed by the installation itself, so less is needed once K3s is installed
need_gb=3; command -v k3s >/dev/null && need_gb=1
check "Free disk: ${disk_gb} GB (need >= $need_gb)" '(( disk_gb >= need_gb ))'                  "Free disk space or enlarge the VMware disk."
check "Internet/DNS (get.k3s.io)"               'curl -sfI --max-time 8 https://get.k3s.io'  "Check the VMware network adapter (NAT) and DNS."
check "Docker Hub reachable"                    'curl -sI --max-time 8 https://registry-1.docker.io/v2/' "Needed to pull the Python base image."
for t in ansible-playbook terraform kubectl git curl python3; do
  check "tool: $t"                              "command -v $t"                              "Install $t (see docs/prerequisites.md)."
done
check "ansible collection community.general"    'ansible-galaxy collection list community.general | grep -q community.general' "ansible-galaxy collection install community.general"
check "user can sudo"                           'id -nG | grep -qw sudo'                     "Your user must be in the sudo group."
for p in 8080 8404; do
  check "port $p free or used by HAProxy"       "! ss -ltnH 'sport = :$p' | grep -q . || ss -ltnpH 'sport = :$p' 2>/dev/null | grep -q haproxy || pgrep -x haproxy" "Another program is using port $p."
done
check "subnets 172.16.10.0/24 and 172.16.20.0/24 not used elsewhere" \
  '! ip -4 route | grep -E "^172\.16\.(10|20)\." | grep -vq "ha-site-"' "Another network uses these subnets; change them in ansible/group_vars/all.yml."

(( fail == 0 )) && ok "All prerequisite checks passed." || { warn "Some checks failed (see above)."; exit 1; }
