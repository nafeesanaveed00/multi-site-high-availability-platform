#!/usr/bin/env bash
# Shared helpers for the Aegis project scripts. Source it, do not run it.
# shellcheck disable=SC2034  # variables are used by the scripts that source this file

set -euo pipefail
export LC_NUMERIC=C   # "." as decimal separator for $EPOCHREALTIME and awk

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export KUBECONFIG="${KUBECONFIG_AEGIS:-$HOME/.kube/aegis-k3s.yaml}"
FRONTEND_URL="${FRONTEND_URL:-http://127.0.0.1:8080}"
STATS_CSV_URL="http://127.0.0.1:8404/stats;csv"
SITES=(site-a site-b)
declare -A SITE_ENDPOINT=([site-a]=172.16.10.10 [site-b]=172.16.20.10)
SITE_REPLICAS=2

if [[ -t 1 ]]; then
  C_OK=$'\e[32m' C_ERR=$'\e[31m' C_WARN=$'\e[33m' C_INFO=$'\e[36m' C_OFF=$'\e[0m'
else
  C_OK="" C_ERR="" C_WARN="" C_INFO="" C_OFF=""
fi

ts()    { date '+%Y-%m-%d %H:%M:%S'; }
info()  { echo "${C_INFO}[$(ts)] $*${C_OFF}"; }
ok()    { echo "${C_OK}[$(ts)] OK   $*${C_OFF}"; }
warn()  { echo "${C_WARN}[$(ts)] WARN $*${C_OFF}" >&2; }
die()   { echo "${C_ERR}[$(ts)] ERROR $*${C_OFF}" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is not installed. Run ./scripts/bootstrap-host.sh first."; }

need_cluster() {
  [[ -r "$KUBECONFIG" ]] || die "Kubeconfig $KUBECONFIG not found. Run ./scripts/bootstrap-host.sh first."
  kubectl get --raw=/readyz >/dev/null 2>&1 || die "The K3s cluster is not reachable (is the k3s service running? try: systemctl status k3s)."
}

# site_id_of URL -> prints the site that answered (from the X-Site-Id header) or "none"
site_id_of() {
  local hdr
  hdr=$(curl -s -o /dev/null -D - --max-time "${2:-3}" "$1/health" 2>/dev/null | tr -d '\r' | awk -F': ' 'tolower($1)=="x-site-id"{print $2}')
  echo "${hdr:-none}"
}

# haproxy_state SERVER -> UP / DOWN / ... as seen by the HAProxy health checks
haproxy_state() {
  curl -s --max-time 3 "$STATS_CSV_URL" 2>/dev/null \
    | awk -F, -v s="$1" '$1=="be_sites" && $2==s {print $18; found=1} END{if(!found) print "UNKNOWN"}' \
    | awk '{print $1}'
}

# wait_until SECONDS DESCRIPTION COMMAND... -> polls every 0.5 s
wait_until() {
  local timeout=$1 desc=$2; shift 2
  local end=$((SECONDS + timeout))
  until "$@"; do
    (( SECONDS >= end )) && { warn "timed out after ${timeout}s waiting for: $desc"; return 1; }
    sleep 0.5
  done
}

confirm() {
  local prompt=$1 answer
  [[ "${ASSUME_YES:-0}" == 1 ]] && return 0
  read -r -p "$prompt Type 'yes' to continue: " answer
  [[ "$answer" == yes ]] || die "Cancelled - nothing was changed."
}
