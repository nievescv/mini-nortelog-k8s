# Ciclo de vida completo de mini-nortelog-k8s.
# Uso habitual:
#   cp .env.example .env
#   make cluster secret deploy test

CLUSTER_NAME ?= mini-nortelog
NAMESPACE ?= mini-nortelog
SECRET_NAME := nortelog-postgres-secret

# Imágenes con versión fijada (nunca latest). Deben coincidir con los manifiestos.
IMAGES := nginx:1.28.0-alpine traefik/whoami:v1.11.0 postgres:17.4-alpine adminer:5.3.0

.PHONY: help all cluster secret deploy test images stop start destroy status

help: ## Muestra esta ayuda
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-10s %s\n", $$1, $$2}'

all: cluster secret deploy test ## Crea el clúster, el Secret, despliega y prueba

cluster: ## Crea el clúster k3d desde k3d/cluster.yaml
	k3d cluster create --config k3d/cluster.yaml --wait --timeout 300s

secret: ## Crea (o actualiza) el Secret de PostgreSQL a partir de .env
	@test -f .env || { echo "Falta el fichero .env. Crea uno primero: cp .env.example .env"; exit 1; }
	kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	kubectl create secret generic $(SECRET_NAME) \
		--namespace $(NAMESPACE) \
		--from-env-file=.env \
		--dry-run=client -o yaml | kubectl apply -f -

deploy: ## Despliega todos los manifiestos con Kustomize y espera a que estén listos
	kubectl apply -k k8s/
	kubectl wait --namespace $(NAMESPACE) --for=condition=available deployment --all --timeout=300s

test: ## Comprueba que las tres URLs responden
	@echo "Probando http://web.nortelog.localhost:8080 ..."
	@curl -fsS --max-time 15 http://web.nortelog.localhost:8080/ >/dev/null && echo "web OK"
	@echo "Probando http://envios.nortelog.localhost:8080 ..."
	@curl -fsS --max-time 15 http://envios.nortelog.localhost:8080/ >/dev/null && echo "envios OK"
	@echo "Probando http://adminer.nortelog.localhost:8080 ..."
	@curl -fsS --max-time 15 http://adminer.nortelog.localhost:8080/ >/dev/null && echo "adminer OK"

# Tras k3d image import se verifica cada imagen en cada nodo (ctr images ls);
# si falta, se importa el tar de docker save con ctr dentro del nodo. Este
# respaldo cubre un fallo observado de k3d image import con Docker 29 y k3d
# v5.9.0 (errores "ctr: content digest ... not found" en los nodos).
images: ## Descarga las imágenes y las importa al clúster con k3d image import
	@for image in $(IMAGES); do echo "docker pull $$image"; docker pull $$image || exit 1; done
	k3d image import $(IMAGES) --cluster $(CLUSTER_NAME) || true
	@for image in $(IMAGES); do \
		tmp=$$(mktemp --suffix=.tar); docker save $$image -o $$tmp; \
		for node in $$(docker ps --format '{{.Names}}' | grep -E '^k3d-$(CLUSTER_NAME)-(server|agent)-'); do \
			if docker exec $$node ctr -n k8s.io images ls 2>/dev/null | grep -Fq "$$image"; then \
				echo "$$image ya está en $$node"; \
			else \
				docker cp $$tmp $$node:/tmp/images.tar && \
				docker exec $$node ctr -n k8s.io images import /tmp/images.tar >/dev/null && \
				docker exec $$node rm -f /tmp/images.tar && \
				echo "$$image importada en $$node"; \
			fi; \
		done; rm -f $$tmp; done

stop: ## Para el clúster sin borrarlo (libera memoria en WSL)
	k3d cluster stop $(CLUSTER_NAME)

start: ## Arranca el clúster parado
	k3d cluster start $(CLUSTER_NAME) --wait --timeout 180s

status: ## Muestra el estado del clúster y de los objetos del namespace
	k3d cluster list
	kubectl --context k3d-$(CLUSTER_NAME) get all,pvc,ingress -n $(NAMESPACE)

destroy: ## Borra el clúster completo
	k3d cluster delete $(CLUSTER_NAME)
