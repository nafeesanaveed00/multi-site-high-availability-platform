# Convenience targets. Each one calls a commented script in scripts/ or tests/.
.PHONY: help check bootstrap deploy status test fail-a restore-a cut-a heal-a validate rebuild teardown teardown-host

help:            ## Show this help
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-14s %s\n", $$1, $$2}'
check:           ## Check this VM's resources and tools (read-only)
	./scripts/check-prereqs.sh
bootstrap:       ## Configure the host with Ansible (asks for sudo password once)
	./scripts/bootstrap-host.sh
deploy:          ## Deploy both sites (Terraform + Kustomize) and wait until healthy
	./scripts/deploy.sh
status:          ## Show cluster, sites, HAProxy and front-end status
	./scripts/status.sh
test:            ## Run the full HA failover/failback test suite (writes reports/)
	./tests/run-ha-tests.sh
fail-a:          ## Simulate a Site A workload failure
	./scripts/simulate-failure.sh site-a fail
restore-a:       ## Restore the Site A workload
	./scripts/simulate-failure.sh site-a restore
cut-a:           ## Simulate a Site A network outage
	./scripts/simulate-failure.sh site-a fail --mode network
heal-a:          ## Restore the Site A network
	./scripts/simulate-failure.sh site-a restore --mode network
validate:        ## Run all static + live checks, write reports/validation-report.md
	./scripts/validate.sh
rebuild:         ## Delete both sites and rebuild them from code, then test
	./scripts/rebuild.sh
teardown:        ## Remove the application and site namespaces (asks first)
	./scripts/teardown.sh
teardown-host:   ## Also uninstall K3s and project host config (asks first)
	./scripts/teardown.sh --host
