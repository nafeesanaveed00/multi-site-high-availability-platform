#!/usr/bin/env bash
# Safely fails or restores ONE simulated site.
#
#   ./scripts/simulate-failure.sh <site-a|site-b> fail    [--mode workload|network]
#   ./scripts/simulate-failure.sh <site-a|site-b> restore [--mode workload|network]
#
# workload (default): scales the site's project Deployment to 0 pods (app outage).
# network           : drops all traffic to the site's subnet (site link cut) using the
#                     root-owned helper /usr/local/sbin/aegis-site-netctl via sudo.
# Only project resources are touched.
source "$(dirname "$0")/lib.sh"

site=${1:-}; action=${2:-}; mode=workload
[[ "${3:-}" == --mode ]] && mode=${4:-}
[[ " ${SITES[*]} " == *" $site "* && $action =~ ^(fail|restore)$ && $mode =~ ^(workload|network)$ ]] \
  || die "usage: $0 <site-a|site-b> <fail|restore> [--mode workload|network]"

if [[ $mode == workload ]]; then
  need_cluster
  replicas=$([[ $action == fail ]] && echo 0 || echo "$SITE_REPLICAS")
  info "Scaling $site/aegis-web to $replicas replicas"
  kubectl -n "$site" scale deploy/aegis-web --replicas="$replicas"
  if [[ $action == restore ]]; then
    kubectl -n "$site" rollout status deploy/aegis-web --timeout=120s
  else
    kubectl -n "$site" wait --for=delete pod -l app.kubernetes.io/name=aegis-web --timeout=60s || true
  fi
else
  sudo -n /usr/local/sbin/aegis-site-netctl "$([[ $action == fail ]] && echo cut || echo restore)" "$site" \
    || die "network mode needs the helper installed by ./scripts/bootstrap-host.sh"
fi
ok "$site $action ($mode) done. HAProxy needs ~3-5 s to react; watch with ./scripts/status.sh"
