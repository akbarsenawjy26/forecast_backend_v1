.PHONY: run-api build-api run-frontend build-frontend install-frontend migrate-up migrate-down migrate-up-docker migrate-down-docker db-shell make-script-exec simulate-telemetry docker-login docker-build-all docker-push-all

MIGRATIONS_DIR := migrations
POSTGRES_SERVICE := db
POSTGRES_USER := postgres
POSTGRES_DB := solar_forecast
BUILD_GOOS := linux
BUILD_GOARCH := amd64

# Registry Config
GHCR_USER := akbarsenawijaya
GHCR_REPO := solar-forecast
API_IMAGE := ghcr.io/$(GHCR_USER)/$(GHCR_REPO)-api
WEB_IMAGE := ghcr.io/$(GHCR_USER)/$(GHCR_REPO)-web
TAG := latest

run-api:
	go run ./cmd/api

build-api:
	CGO_ENABLED=0 GOOS=$(BUILD_GOOS) GOARCH=$(BUILD_GOARCH) go build -o solar-be ./cmd/api

migrate-up:
	@set -a; . ./.env; set +a; \
	for file in $(MIGRATIONS_DIR)/*.up.sql; do \
		echo "Applying $$file"; \
		psql "$$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$$file"; \
	done

migrate-down:
	@set -a; . ./.env; set +a; \
	for file in $$(ls $(MIGRATIONS_DIR)/*.down.sql | sort -r); do \
		echo "Reverting $$file"; \
		psql "$$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$$file"; \
	done

migrate-up-docker:
	@for file in $(MIGRATIONS_DIR)/*.up.sql; do \
		echo "Applying $$file to Docker PostgreSQL"; \
		docker compose exec -T $(POSTGRES_SERVICE) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB) -v ON_ERROR_STOP=1 -f - < "$$file"; \
	done

migrate-down-docker:
	@for file in $$(ls $(MIGRATIONS_DIR)/*.down.sql | sort -r); do \
		echo "Reverting $$file from Docker PostgreSQL"; \
		docker compose exec -T $(POSTGRES_SERVICE) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB) -v ON_ERROR_STOP=1 -f - < "$$file"; \
	done

db-shell:
	docker compose exec $(POSTGRES_SERVICE) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB)

run-frontend:
	cd frontend_v2 && pnpm run dev

run-exposed:
	@echo "Starting backend and frontend on local network..."
	@export LOCAL_IP=$$(ifconfig | grep 'inet ' | grep -v 127.0.0.1 | awk '{print $$2}' | head -n 1); \
	export NEXT_PUBLIC_API_URL=http://$$LOCAL_IP:8085; \
	echo "Access on your phone: http://$$LOCAL_IP:3000"; \
	cd frontend_v2 && pnpm next start -H 0.0.0.0

build-frontend:
	cd frontend_v2 && pnpm run build

install-frontend:
	cd frontend_v2 && pnpm install

# Docker Registry Operations
docker-login:
	@echo "Logging into GitHub Container Registry..."
	@echo $$CR_PAT | docker login ghcr.io -u $(GHCR_USER) --password-stdin

docker-build-api:
	docker build -t $(API_IMAGE):$(TAG) .

docker-build-web:
	docker build -t $(WEB_IMAGE):$(TAG) ./frontend_v2

docker-push-api: docker-build-api
	docker push $(API_IMAGE):$(TAG)

docker-push-web: docker-build-web
	docker push $(WEB_IMAGE):$(TAG)

docker-build-all: docker-build-api docker-build-web

docker-push-all: docker-push-api docker-push-web

make-script-exec:
	chmod +x requests/simulate_telemetry.sh

simulate-telemetry: make-script-exec
	@echo "Usage: DEVICE_KEY=dvc_xxx DEVICE_ID=plant-A-01 make simulate-telemetry"
	@BASE_URL=$${BASE_URL:-http://localhost:8080} DEVICE_KEY=$$DEVICE_KEY DEVICE_ID=$${DEVICE_ID:-plant-A-01} POINTS=$${POINTS:-6} INTERVAL_MINUTES=$${INTERVAL_MINUTES:-10} requests/simulate_telemetry.sh
