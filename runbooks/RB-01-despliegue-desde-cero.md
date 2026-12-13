# RB-01: despliegue desde cero de mini-nortelog-k8s

Este runbook deja el entorno funcionando desde un repositorio recién clonado,
en un equipo con Docker, k3d y kubectl. Tiempo estimado: entre 2 y 5 minutos
(la primera vez incluye la descarga de imágenes).

## Antes de empezar

Comprueba las herramientas y sus versiones mínimas:

```bash
docker --version
k3d version
kubectl version --client
```

Versiones probadas: Docker 29.1.3, k3d v5.9.0 (K3s v1.35.5) y kubectl v1.34.1,
en WSL2 con Ubuntu 26.04. Se recomiendan al menos 4 GiB de memoria libres (8 GiB
cómodos) porque cada nodo de k3d es un contenedor.

## Procedimiento

1. Clona el repositorio y entra en él.
2. Crea tu fichero de credenciales locales a partir de la plantilla y cambia
   la contraseña de ejemplo:

   ```bash
   cp .env.example .env
   ```

3. Crea el clúster, el Secret de PostgreSQL, despliega y prueba:

   ```bash
   make cluster secret deploy test
   ```

4. Abre los tres servicios desde el navegador de Windows:

   - Web: <http://web.nortelog.localhost:8080>
   - Envíos (seguimiento simulado): <http://envios.nortelog.localhost:8080>
   - Adminer: <http://adminer.nortelog.localhost:8080>

5. Para conectarte a PostgreSQL desde Adminer usa el servidor `postgres`, el
   usuario y la base de `.env`, y su contraseña.

## Verificación rápida

```bash
kubectl get nodes
kubectl get all -n mini-nortelog
kubectl get ingress -n mini-nortelog
```

Los tres Deployments deben estar disponibles y los Pods `Running` y `Ready`.
Si `make test` falla, consulta la tabla siguiente antes de repetir el despliegue.

## Problemas frecuentes

| Síntoma | Causa probable | Acción |
| --- | --- | --- |
| Error al crear el clúster: puerto 8080 ocupado | Otro proceso o el loadbalancer de un clúster anterior usa el 8080 | Para el proceso conflictivo o borra el clúster viejo con `k3d cluster delete mini-nortelog`; libera el puerto y reintenta |
| `make secret` falla: no existe `.env` | No se ha copiado la plantilla | `cp .env.example .env` y cambia la contraseña |
| Los Pods tardan en arrancar pese a `make images` | La primera descarga de imágenes o la importación a k3d aún está en curso | Espera y revisa con `kubectl get pods -n mini-nortelog -w` |
| PostgreSQL en `Pending` | El PVC con `local-path` aún no se ha ligado a un nodo | Revisa `kubectl get pvc -n mini-nortelog` y `kubectl describe pvc postgres-data -n mini-nortelog` |
| Las URL `.localhost` no resuelven en el navegador | El navegador no resuelve `*.localhost` o WSL no reenvía el 8080 | Prueba primero `curl -H "Host: web.nortelog.localhost" http://localhost:8080` dentro de WSL; si responde, el problema es de resolución en Windows |
| `ImagePullBackOff` | Docker Hub no responde o se usa una etiqueta inexistente | Comprueba `docker pull <imagen>:<version>`; todas las imágenes llevan versión fijada |
| Falta de memoria en WSL | Hay varios clústeres o contenedores parados consumiendo | `make stop` para este proyecto y borra los clústeres que no uses |

## Parar y borrar

```bash
make stop      # para el clúster sin borrarlo (libera memoria)
make start     # lo vuelve a arrancar
make destroy   # borra el clúster; los datos de PostgreSQL se pierden
```

> Advertencia sobre persistencia: el PVC `postgres-data` usa la StorageClass
> `local-path` de K3s. Como los nodos son contenedores Docker, los datos viven
> en el sistema de ficheros del contenedor del agente. Sobreviven a borrar el
> Pod y a parar/arrancar el clúster, pero **no** a `make destroy`. La prueba
> completa está en `docs/pruebas.md`.
