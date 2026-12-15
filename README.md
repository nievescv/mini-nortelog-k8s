# mini-nortelog-k8s

[![Kubernetes](https://img.shields.io/badge/Kubernetes-326CE5?style=flat-square&logo=kubernetes&logoColor=white)](https://kubernetes.io/)
[![k3d](https://img.shields.io/badge/k3d-FF6B6B?style=flat-square)](https://k3d.io/)
[![K3s](https://img.shields.io/badge/K3s-FFC61C?style=flat-square&logo=k3s&logoColor=black)](https://k3s.io/)
[![Traefik](https://img.shields.io/badge/Traefik-24A1C1?style=flat-square&logo=traefikproxy&logoColor=white)](https://traefik.io/)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Docker](https://img.shields.io/badge/Docker-2496ED?style=flat-square&logo=docker&logoColor=white)](https://www.docker.com/)
[![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-2088FF?style=flat-square&logo=githubactions&logoColor=white)](https://github.com/features/actions)
[![Licencia MIT](https://img.shields.io/badge/Licencia-MIT-yellow?style=flat-square)](LICENSE)

[![CI](https://github.com/nievescv/mini-nortelog-k8s/actions/workflows/ci.yml/badge.svg)](https://github.com/nievescv/mini-nortelog-k8s/actions/workflows/ci.yml)
[![Pull requests](https://img.shields.io/github/issues-pr-closed/nievescv/mini-nortelog-k8s)](https://github.com/nievescv/mini-nortelog-k8s/pulls?q=is%3Apr+is%3Aclosed)
[![Issues](https://img.shields.io/github/issues/nievescv/mini-nortelog-k8s)](https://github.com/nievescv/mini-nortelog-k8s/issues)

> **Mini NorteLog** es un proyecto de portfolio que despliega, en un clúster Kubernetes local creado con k3d, una versión reducida de los servicios de la empresa ficticia de logística NorteLog: su web corporativa (nginx), un seguimiento de envíos simulado (`traefik/whoami`), PostgreSQL con persistencia y Adminer, todo publicado tras un único Ingress de Traefik. Cualquier persona con Docker, k3d y kubectl puede clonarlo y levantar el mismo entorno en unos minutos con cuatro órdenes de Make, sin credenciales en Git y con una pipeline de GitHub Actions que reproduce el despliegue en un clúster limpio.

> A minimal Kubernetes portfolio project: a fictional logistics company
> (NorteLog) running on a local k3d cluster with Traefik ingress.
> Three services — web, shipment tracking and Adminer — plus PostgreSQL.
> Clone, run `make cluster secret deploy test`, done in about two minutes.

## Arquitectura

El sistema tiene dos niveles. En el exterior, el navegador de Windows pide los nombres `*.nortelog.localhost:8080`; WSL2 reenvía el puerto 8080 y k3d lo entrega a su loadbalancer, que reparte entre los tres nodos-contenedor (1 server y 2 agents). En el interior, el Ingress de Traefik —incluido en K3s— enruta cada host a su Service: `web` y `envios` hacia sus Deployments con 2 y 3 réplicas, y `adminer` hacia su Deployment, que se conecta a PostgreSQL por el nombre del Service. PostgreSQL guarda sus datos en un PVC de 1 GiB (`local-path`) y lee sus credenciales de un Secret creado desde `.env`; la web sirve su `index.html` desde un ConfigMap.

![Arquitectura de mini-nortelog-k8s en dos niveles](docs/diagramas/arquitectura-nortelog.svg)

## Capturas

![Web corporativa de NorteLog](docs/capturas/web-nortelog.png)

## Tecnologías

| Herramienta | Para qué se usa | Versión |
| --- | --- | --- |
| Docker | Runtime de los contenedores-nodo de k3d | 29.1.3 (probada) |
| k3d | Crear el clúster local como código (`k3d/cluster.yaml`) | v5.9.0 |
| K3s | Kubernetes ligero dentro de cada nodo | v1.35.5 (`rancher/k3s:v1.35.5-k3s1`) |
| kubectl + Kustomize | Aplicar los manifiestos y esperar la disponibilidad | kubectl v1.34.1 · Kustomize v5.7.1 |
| Traefik | Ingress incluido en K3s: publica los 3 hosts en el :80 del clúster | el de K3s v1.35.5 |
| nginx | Sirve la web corporativa desde un ConfigMap | `nginx:1.28.0-alpine` |
| traefik/whoami | Simula el seguimiento de envíos mostrando el Pod que responde | `traefik/whoami:v1.11.0` |
| PostgreSQL | Base de datos persistente de la empresa | `postgres:17.4-alpine` |
| Adminer | Administración web de PostgreSQL | `adminer:5.3.0` |
| GNU Make | Todo el ciclo de vida en objetivos (`cluster`, `secret`, …) | 4.4.1 |
| GitHub Actions | Validación (yamllint, kubeconform, gitleaks) y despliegue real en k3d | — |

## Requisitos previos

- **Docker**, **k3d** y **kubectl** instalados (versiones probadas en la tabla anterior).
- Probado en **WSL2 con Ubuntu 26.04** sobre Windows 11. En el equipo de pruebas WSL disponía de unos 15 GiB de RAM (16 GiB en el equipo); se recomienda dejar **al menos 4 GiB libres** (8 GiB cómodos), porque los tres nodos son contenedores que consumen memoria en WSL mientras están activos (ese consumo se libera al detenerlos con `make stop`).
- El puerto **8080** del equipo debe estar libre.

## Cómo levantarlo

```bash
cp .env.example .env   # cambia la contraseña de ejemplo en .env
make cluster secret deploy test
```

Y abre en el navegador de Windows:

- Web: <http://web.nortelog.localhost:8080>
- Envíos: <http://envios.nortelog.localhost:8080>
- Adminer: <http://adminer.nortelog.localhost:8080> (servidor `postgres`, usuario y contraseña de tu `.env`)

El resto del ciclo de vida también es un objetivo de Make:

| Objetivo | Qué hace |
| --- | --- |
| `make cluster` | Crea el clúster desde `k3d/cluster.yaml` |
| `make secret` | Crea el Secret de PostgreSQL desde `.env` (nunca viaja por Git) |
| `make deploy` | `kubectl apply -k k8s/` y espera a que todo esté disponible |
| `make test` | Comprueba que las tres URLs responden |
| `make images` | Descarga las imágenes y las importa a los nodos del clúster |
| `make stop` / `make start` | Para o arranca el clúster sin borrarlo |
| `make destroy` | Borra el clúster completo |
| `make status` | Muestra el estado del clúster y del namespace |

## Estructura del repositorio

```text
mini-nortelog-k8s/
├── README.md
├── LICENSE
├── .gitignore                  # .env y kubeconfig, nunca versionados
├── .env.example
├── .yamllint.yaml
├── Makefile
├── k3d/
│   └── cluster.yaml            # definición del clúster como código
├── k8s/
│   ├── kustomization.yaml
│   ├── namespace.yaml
│   ├── web/                    # configmap, deployment (x2) y service
│   ├── envios/                 # deployment (x3, whoami) y service
│   ├── postgres/               # deployment, service y pvc (el Secret NO)
│   ├── adminer/                # deployment y service
│   └── ingress.yaml            # Traefik con 3 hosts
├── docs/
│   ├── pruebas.md              # las 7 pruebas con comandos y resultados
│   ├── adr/                    # 001 (k3d) y 002 (Secret idempotente)
│   ├── capturas/               # evidencias de terminal y web
│   └── diagramas/              # arquitectura (HTML/SVG)
├── runbooks/
│   └── RB-01-despliegue-desde-cero.md
└── .github/workflows/
    └── ci.yml                  # validar + desplegar en un clúster limpio
```

## Pruebas realizadas

Se ejecutaron y documentaron con salidas reales las pruebas del enunciado: autorreparación de un Pod de web (8 s), reparto 4/4/4 entre los Pods de Envíos, escalado 3→5→2, actualización a `whoami:v1.10.1` y vuelta atrás con `rollout undo`, caída de `agent-1` (sin servicio HTTP externo: el único Pod de Traefik vivía en ese nodo), persistencia de una tabla con 3 filas a tres niveles (sobrevive a borrar el Pod y a stop/start, **no** a `make destroy`, porque `local-path` guarda los datos dentro del contenedor del nodo) y reconstrucción total en 92 s. Detalle completo, con comandos, tiempos y capturas, en **[`docs/pruebas.md`](docs/pruebas.md)**.

## Limitaciones

Esto **no** es un entorno de producción, y conviene decirlo claro:

- k3d ejecuta los nodos como contenedores Docker: comparten kernel y recursos con el anfitrión y no hay tolerancia real a fallos de máquina.
- `local-path` guarda los datos **dentro del contenedor del agente**: sobreviven a borrar Pods y a parar el clúster, pero se pierden con `make destroy` (comprobado en la prueba 6c).
- PostgreSQL corre con **una sola réplica** y el plano de control K3s también es único (1 server): son puntos únicos de fallo, igual que el único Pod de Traefik que instala K3s (comprobado en la prueba 5).
- Los nombres `*.localhost` y el puerto 8080 publicado son una comodidad local de WSL2/Windows, sin TLS ni autenticación: Adminer queda expuesto solo en el equipo local.
- Las imágenes van con versión fijada y todos los contenedores tienen requests/limits, pero los valores son modestos y pensados para un portátil, no para carga real.

## Lo que he aprendido

He aprendido a pensar un clúster como código versionable: el `cluster.yaml` de k3d, los manifiestos por servicio con Kustomize y un Makefile que concentra todo el ciclo de vida hacen que el proyecto se reproduzca en minutos en cualquier máquina y en CI. También a desconfiar de las apariencias: un volumen «persistente» puede vivir dentro de un contenedor efímero, y tres réplicas no sirven de nada si el Ingress es único. Las pruebas de caída y persistencia me obligaron a seguir la cadena completa (serverlb de k3d → servicelb → Traefik → Services) antes de concluir nada. Si sigo, mi siguiente paso sería montar Traefik con varias réplicas y un PVC sobre un volumen Docker nombrado (o exportar la base antes de destruir), añadir TLS con certificados locales y una pequeña suite de tests automáticos de los manifiestos.

## Licencia

NorteLog es una empresa **ficticia** creada solo con fines formativos; ningún servicio, dato ni envío es real.

Licencia [MIT](LICENSE).

## Autora

**Nieves Casado Vicente** — ASIR · Big Data & IA · 2026/2027
