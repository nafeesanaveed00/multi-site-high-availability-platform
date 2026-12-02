#!/usr/bin/env bash
# Shows the state of the whole platform. Read-only.
source "$(dirname "$0")/lib.sh"
need kubectl; need_cluster

info "Kubernetes node"
kubectl get nodes -o wide
for s in "${SITES[@]}"; do
  info "Site $s: pods and service"
  kubectl -n "$s" get pods -o wide 2>/dev/null || warn "namespace $s missing (run ./scripts/deploy.sh)"
  kubectl -n "$s" get svc aegis-web 2>/dev/null || true
done

info "Logical site networks"
ip -br addr show | grep -E '^ha-site-' || warn "site interfaces missing (sudo systemctl start aegis-site-network)"
if [[ -x /usr/local/sbin/aegis-site-netctl ]]; then sudo -n /usr/local/sbin/aegis-site-netctl status 2>/dev/null || true; fi

info "Direct site endpoints (bypassing the proxy)"
for s in "${SITES[@]}"; do
  printf '  %-7s http://%s/health -> answered by: %s\n' "$s" "${SITE_ENDPOINT[$s]}" "$(site_id_of "http://${SITE_ENDPOINT[$s]}")"
done

info "HAProxy health-check view"
for s in "${SITES[@]}"; do printf '  %-7s %s\n' "$s" "$(haproxy_state "$s")"; done

info "Front end"
printf '  %s -> currently served by: %s\n' "$FRONTEND_URL" "$(site_id_of "$FRONTEND_URL")"
