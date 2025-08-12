# ===== Scalable Minikube App — Makefile =====
# Usage:
#   make run        # full setup: start -> addons -> build -> deploy -> hosts -> wait -> open
#   make test       # run a 60s load test on /cpu?ms=500
#   make watch      # watch HPA and Pods scaling
#   make portfwd    # local port-forward to ingress (fallback if routing is blocked)
#   make restart    # restart deployment
#   make logs       # tail app logs
#   make clean      # delete k8s resources
#   make nuke       # delete k8s + minikube stop
#   make help       # show help

APP_NAME          ?= scalable-minikube-app
NAMESPACE         ?= default
IMAGE_TAG         ?= local
IMAGE             ?= $(APP_NAME):$(IMAGE_TAG)
INGRESS_HOST      ?= scalable-minikube.local
SERVICE_PORT      ?= 80
CONTAINER_PORT    ?= 3000
HPA_NAME          ?= $(APP_NAME)-hpa

SHELL := /bin/bash

## --- Helpers ---
.PHONY: help
help:
	@grep -E '^[a-zA-Z_-]+:.*?## ' Makefile | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

## --- Cluster bring-up ---
.PHONY: start
start: ## Start Minikube (4GB/2CPU recommended)
	minikube start --memory=4096 --cpus=2

.PHONY: addons
addons: ## Enable metrics-server and ingress
	minikube addons enable metrics-server
	minikube addons enable ingress
	kubectl wait --for=condition=available deploy/ingress-nginx-controller -n ingress-nginx --timeout=180s

## --- Build & Deploy ---
.PHONY: build
build: ## Build Docker image inside Minikube
	eval $$(minikube docker-env) && docker build -t $(IMAGE) .

.PHONY: deploy
deploy: ## Apply manifests and set image to the locally built one
	kubectl apply -f k8s/deployment.yaml
	kubectl apply -f k8s/service.yaml
	kubectl apply -f k8s/ingress.yaml
	kubectl apply -f k8s/hpa.yaml
	# override image so you don't need to edit YAML
	kubectl -n $(NAMESPACE) set image deploy/$(APP_NAME) app=$(IMAGE) --record=true || true

.PHONY: wait
wait: ## Wait for app pods to be Ready
	kubectl -n $(NAMESPACE) rollout status deploy/$(APP_NAME) --timeout=180s

## --- Host mapping & Open ---
.PHONY: hosts
hosts: ## Map $(INGRESS_HOST) to your Minikube IP in /etc/hosts
	@IP=$$(minikube ip); \
	if grep -q "$(INGRESS_HOST)" /etc/hosts; then \
	  echo "Updating existing host entry to $$IP"; \
	  sudo sed -i.bak -E "s#^[0-9\.]+\s+$(INGRESS_HOST)#$$IP $(INGRESS_HOST)#" /etc/hosts; \
	else \
	  echo "Adding host entry $$IP $(INGRESS_HOST)"; \
	  echo "$$IP $(INGRESS_HOST)" | sudo tee -a /etc/hosts >/dev/null; \
	fi; \
	echo "Resolved: $$(getent hosts $(INGRESS_HOST) 2>/dev/null || host $(INGRESS_HOST) 2>/dev/null || echo $$IP)"

.PHONY: open
open: ## Open the app in your browser (macOS 'open', Linux 'xdg-open')
	@URL="http://$(INGRESS_HOST)/"; \
	if command -v open >/dev/null 2>&1; then open $$URL; \
	elif command -v xdg-open >/dev/null 2>&1; then xdg-open $$URL; \
	else echo "Open $$URL manually."; fi

## --- One‑shot runner ---
.PHONY: run
run: start addons build deploy hosts wait open ## Full setup and open in browser
	@echo "✔ $(APP_NAME) deployed. Try: curl -i http://$(INGRESS_HOST)/"

## --- Load testing & Observability ---
.PHONY: test
test: ## Run a 60s load test against /cpu?ms=500
	@if command -v hey >/dev/null 2>&1; then \
	  hey -z 60s -c 50 "http://$(INGRESS_HOST)/cpu?ms=500"; \
	elif command -v ab >/dev/null 2>&1; then \
	  ab -n 5000 -c 50 "http://$(INGRESS_HOST)/cpu?ms=500"; \
	else \
	  echo "Install 'hey' (brew install hey) or use 'ab' to run load tests."; \
	fi

.PHONY: watch
watch: ## Watch HPA and pods
	@echo "HPA (Ctrl-C to stop)"; kubectl get hpa $(HPA_NAME) -w & \
	echo "Pods (Ctrl-C to stop)"; kubectl get pods -l app=$(APP_NAME) -w

.PHONY: logs
logs: ## Tail app logs
	kubectl logs -l app=$(APP_NAME) --tail=200 -f

## --- Convenience / Troubleshooting ---
.PHONY: portfwd
portfwd: ## Port-forward ingress service to localhost:8080 (fallback when routing/VPN blocks)
	kubectl -n ingress-nginx port-forward svc/ingress-nginx-controller 8080:80

.PHONY: restart
restart: ## Rollout restart your deployment
	kubectl -n $(NAMESPACE) rollout restart deploy/$(APP_NAME)

## --- Teardown ---
.PHONY: clean
clean: ## Delete k8s resources
	-kubectl delete -f k8s/hpa.yaml --ignore-not-found
	-kubectl delete -f k8s/ingress.yaml --ignore-not-found
	-kubectl delete -f k8s/service.yaml --ignore-not-found
	-kubectl delete -f k8s/deployment.yaml --ignore-not-found

.PHONY: nuke
nuke: clean ## Delete k8s resources and stop Minikube
	-minikube stop
