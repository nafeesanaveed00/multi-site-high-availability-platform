#!/usr/bin/env bash
# Configures this Ubuntu VM with Ansible: packages, simulated site networks,
# UFW firewall, K3s, container image, HAProxy and the outage simulator.
# It asks ONCE for your sudo password ("BECOME password"). Safe to re-run.
source "$(dirname "$0")/lib.sh"
cd "$PROJECT_DIR"

"$PROJECT_DIR/scripts/check-prereqs.sh" || warn "Continuing despite warnings above."
need ansible-playbook
mkdir -p reports
log="reports/bootstrap-$(date +%Y%m%d-%H%M%S).log"
info "Running Ansible (log: $log). When asked for 'BECOME password', type your Ubuntu login password."
cd ansible
set +e   # keep going after a failure so the log is still cleaned and reported
ANSIBLE_FORCE_COLOR=1 ansible-playbook site.yml -K "$@" 2>&1 | tee "../$log"
rc=${PIPESTATUS[0]}
set -e
sed -i 's/\x1b\[[0-9;]*m//g' "../$log"   # strip colours from the saved log
(( rc == 0 )) || die "Ansible failed (exit $rc). See $log and docs/troubleshooting.md."
ok "Host configured. Next: ./scripts/deploy.sh"
