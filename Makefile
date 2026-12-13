# RetailPulse — common tasks.  Override the client:  make build MYSQL="mysql -h 127.0.0.1 -uroot -pSecret"
MYSQL ?= mysql -u root

.PHONY: help data build test analytics docker clean

help:        ## Show available commands
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

data:        ## Regenerate the synthetic dataset (CSV + seed SQL)
	python3 scripts/generate_data.py

build:       ## Build database, load data, create objects, run tests
	MYSQL="$(MYSQL)" ./scripts/run_all.sh

test:        ## Run the 20-test data-quality suite
	$(MYSQL) --table < tests/test_data_quality.sql

analytics:   ## Print the 10 business-question answers
	$(MYSQL) --table < sql/06_analytics/01_business_analytics.sql

docker:      ## Start MySQL 8 in Docker with everything pre-built
	docker compose up -d

clean:       ## Drop the database
	$(MYSQL) -e "DROP DATABASE IF EXISTS retailpulse;"
