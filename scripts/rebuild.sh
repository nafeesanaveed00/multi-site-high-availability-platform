#!/usr/bin/env bash
# Demonstrates "rebuilt entirely from code": deletes both sites, deploys them
# again from the repository and re-runs the HA test suite.
source "$(dirname "$0")/lib.sh"
cd "$PROJECT_DIR" || exit 1
confirm "This deletes and re-creates both sites (short outage)."
start=$SECONDS
ASSUME_YES=1 ./scripts/teardown.sh
./scripts/deploy.sh
ok "Rebuild from code took $((SECONDS - start)) s"
./tests/run-ha-tests.sh
