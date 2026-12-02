#!/usr/bin/env bash
# Removes project resources only, after confirmation.
#   ./scripts/teardown.sh          -> deletes the application and site namespaces (keeps K3s/HAProxy)
#   ./scripts/teardown.sh --host   -> additionally uninstalls K3s and removes the host configuration
#                                    (asks for your sudo password)
# Set ASSUME_YES=1 to skip the prompt (used by rebuild.sh).
source "$(dirname "$0")/lib.sh"
cd "$PROJECT_DIR" || exit 1

host=0; [[ "${1:-}" == --host ]] && host=1
if (( host )); then
  confirm "This will DELETE the Aegis application, both site namespaces, the K3s cluster and its data, and the project's HAProxy/UFW/network settings. Other files and VMs are not touched."
else
  confirm "This will DELETE the Aegis application and the site-a/site-b namespaces (K3s and HAProxy stay installed)."
fi

if [[ -r "$KUBECONFIG" ]] && kubectl get --raw=/readyz >/dev/null 2>&1; then
  for s in "${SITES[@]}"; do
    info "Removing application from $s"
    kubectl delete -k "kubernetes/overlays/$s" --ignore-not-found --wait=true
  done
  info "Terraform destroy (site namespaces, quotas, policies)"
  terraform -chdir=terraform init -input=false -no-color >/dev/null
  terraform -chdir=terraform destroy -input=false -auto-approve -no-color -var "kubeconfig_path=$KUBECONFIG" | tail -n 3
else
  warn "Cluster not reachable - skipping Kubernetes/Terraform cleanup."
fi

if (( host )); then
  info "Removing host configuration with Ansible (enter your sudo password when asked)"
  (cd ansible && ansible-playbook teardown.yml -K)
  rm -f terraform/terraform.tfstate terraform/terraform.tfstate.backup
fi
ok "Teardown complete."
