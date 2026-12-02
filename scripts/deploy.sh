#!/usr/bin/env bash
# Deploys (or re-deploys) both sites from code:
#   1. Terraform  -> site namespaces, quotas, limits, default-deny policies
#   2. Kustomize  -> application into site-a and site-b
#   3. waits until both sites are healthy and HAProxy sees them UP
# Idempotent: running it again converges to the same state.
source "$(dirname "$0")/lib.sh"
cd "$PROJECT_DIR" || exit 1
need terraform; need kubectl; need_cluster

info "Terraform: site infrastructure layer"
terraform -chdir=terraform init -input=false -no-color >/dev/null
terraform -chdir=terraform apply -input=false -auto-approve -no-color -var "kubeconfig_path=$KUBECONFIG" | tail -n 8

for s in "${SITES[@]}"; do
  info "Kustomize: deploying application to $s"
  kubectl apply -k "kubernetes/overlays/$s"
done
for s in "${SITES[@]}"; do
  kubectl -n "$s" rollout status deploy/aegis-web --timeout=180s
done

info "Waiting for HAProxy health checks to see both sites UP"
for s in "${SITES[@]}"; do
  wait_until 60 "HAProxy marks $s UP" bash -c "source '$PROJECT_DIR/scripts/lib.sh'; [[ \$(haproxy_state $s) == UP ]]" \
    || die "HAProxy does not see $s as UP. Run ./scripts/status.sh"
  ok "$s is UP in HAProxy"
done
ok "Deployment complete. Open $FRONTEND_URL (or http://<VM-IP>:8080 from the VMware host)."
