# Pruebas realizadas en mini-nortelog-k8s

Cada prueba se ejecutó en WSL2 (Ubuntu, zsh) contra el clúster k3d
`mini-nortelog` (K3s v1.35.5+k3s1, 1 server y 2 agents), con kubectl v1.34.1.
Las salidas de las pruebas 1 a 4, 6 y 7 proceden de sesiones completas
registradas con tiempos medidos por sentencia (`date +%s`); la prueba 5
registra comprobaciones a los 0, 52 y 84 s desde la parada del nodo.

## Resumen

| Prueba | Qué se comprueba | Resultado |
| --- | --- | --- |
| 0. Despliegue inicial | `make cluster secret deploy test` | OK: 3 URLs responden |
| 1. Autorreparación | Borrar un Pod de web | OK en 8 s: el Deployment crea otro Pod |
| 2. Reparto de carga | 12 peticiones a Envíos | OK: 4/4/4 entre los 3 Pods |
| 3. Escalado | Envíos 3 → 5 → 2 réplicas | OK: 5/5 en 8 s; al bajar a 2 quedan 2/2 |
| 4. Actualización y rollback | `whoami` v1.11.0 → v1.10.1 → v1.11.0 | OK: rollout 22 s, undo 17 s |
| 5. Caída de un nodo | Parar `agent-1` 84 s | HTTP externo caído (Traefik estaba en ese nodo); recupera al rearrancar |
| 6a. Persistencia: borrar Pod | Borrar el Pod de PostgreSQL | Sobreviven las 3 filas (13 s) |
| 6b. Persistencia: stop/start | `make stop` + `make start` | Sobreviven las 3 filas (74 s) |
| 6c. Persistencia: destroy | `make destroy` + reconstruir | **No** sobreviven: la tabla no existe |
| 7. Reconstrucción total | Destroy + chain completa | OK en 92 s (100 s contando el destroy) |
| Extra. `make images` | Importar las 4 imágenes a los nodos | OK tras el respaldo documentado (96 s) |

## Prueba 0: despliegue inicial

```bash
cp .env.example .env
make cluster secret deploy test
```

Salida relevante (extracto):

```text
Cluster 'mini-nortelog' created successfully!
deployment.apps/adminer condition met
deployment.apps/envios condition met
deployment.apps/postgres condition met
deployment.apps/web condition met
Probando http://web.nortelog.localhost:8080 ...
web OK
Probando http://envios.nortelog.localhost:8080 ...
envios OK
Probando http://adminer.nortelog.localhost:8080 ...
adminer OK
```

La primera ejecución reveló un problema de orden: `make secret` fallaba con
`namespaces "mini-nortelog" not found` porque el namespace aún no existía (se
crea en el `kubectl apply -k` del despliegue). Se corrigió el objetivo
`secret` para crear el namespace de forma idempotente antes que el Secret, y
la cadena completa pasó a funcionar desde un clúster vacío. Es la incidencia
I-01 del informe.

## Prueba 1: autorreparación

Se borra un Pod de `web` y el Deployment repone el número de réplicas:

```bash
kubectl delete pod -n mini-nortelog web-8685fff495-8grs2
kubectl wait --namespace mini-nortelog --for=condition=ready pod -l app=web --timeout=180s
kubectl get pods -n mini-nortelog -l app=web
```

Resultado: el nuevo Pod (`web-...-p6xd4`) estuvo Ready a los **8 s**, con lo
que `web` volvió a tener 2/2 réplicas sin intervención manual. La web siguió
respondiendo durante la sustitución porque la otra réplica nunca dejó de
estar Ready.

![Autorreparación de un Pod de web](capturas/terminal-autorreparacion.png)

## Prueba 2: reparto de carga

Doce peticiones consecutivas a Envíos atendidas por los tres Pods:

```bash
for i in $(seq 1 12); do
  curl -fsS http://envios.nortelog.localhost:8080/ | grep -i '^Hostname:'
done
```

Resultado: **4 peticiones por Pod** (4/4/4). El Service reparte las
conexiones entre los endpoints Ready, y `traefik/whoami` permite ver qué Pod
ha atendido cada petición por su nombre. No es un reparto garantizado al
50 % exacto en todas las tiradas, pero en esta medición fue perfectamente
equilibrado.

![Reparto de carga y escalado de envíos](capturas/terminal-reparto-escalado.png)

## Prueba 3: escalado horizontal

```bash
kubectl scale deployment envios -n mini-nortelog --replicas=5
# 5/5 Ready en 8 s
kubectl scale deployment envios -n mini-nortelog --replicas=2
# quedan 2/2 Ready
```

Salida literal de la bajada a 2 réplicas (extracto de la sesión cronometrada,
al terminar el `wait` de la incidencia I-03 del informe):

```text
deployment.apps/envios scaled
NAME READY STATUS RESTARTS AGE NODE
envios-6fc5d6dbff-4dwk6 1/1 Running 0 4m45s k3d-mini-nortelog-agent-0
envios-6fc5d6dbff-vw52m 1/1 Running 0 4m45s k3d-mini-nortelog-agent-1
```

Al escalar a 5, los dos Pods nuevos estuvieron Ready en **8 s** (las imágenes
ya estaban en los nodos). Al bajar a 2, el Deployment eliminó los Pods
excedentes, pero `kubectl wait --for=condition=ready pod -l app=envios` caducó
a los 180 s: al escalar hacia abajo, ese comando espera también a los Pods que
se están terminando, que nunca cumplen la condición Ready. Para el
scale-down hay que comprobar el número de Pods (`kubectl get pods -l
app=envios` → 2 Running) o esperar a que el Deployment esté disponible, no a
los Pods por selector. Tras las pruebas se restableció el valor del manifiesto
(3 réplicas).

## Prueba 4: actualización con vuelta atrás

```bash
kubectl set image deployment/envios envios=traefik/whoami:v1.10.1 -n mini-nortelog
kubectl rollout status deployment/envios -n mini-nortelog --timeout=300s
kubectl rollout undo deployment/envios -n mini-nortelog
kubectl rollout status deployment/envios -n mini-nortelog --timeout=300s
```

Resultado: el rollout a `v1.10.1` completó en **22 s** y la vuelta atrás a
`v1.11.0` en **17 s**, siguiendo el despliegue con `kubectl rollout status`.
Durante el cambio convivieron Pods de ambas versiones (la estrategia por
defecto crea los nuevos antes de retirar los viejos) y el servicio respondió
en todo momento desde los Pods Ready de cada ReplicaSet. Los Pods antiguos
tardan unos segundos extra en desaparecer por el periodo de gracia de
terminación (30 s por defecto), que es lo que alarga el `rollout status`
aunque la nueva versión ya esté disponible antes.

![Actualización de envíos y vuelta atrás con rollout undo](capturas/terminal-actualizacion.png)

## Prueba 5: caída de un nodo (`agent-1`)

```bash
kubectl get nodes
kubectl get pods -n mini-nortelog -o wide
k3d node stop k3d-mini-nortelog-agent-1
# comprobaciones a los 0 s, 52 s y 84 s, en cada momento:
curl -fsS http://web.nortelog.localhost:8080/
curl -fsS http://envios.nortelog.localhost:8080/
curl -fsS http://adminer.nortelog.localhost:8080/
kubectl exec -n mini-nortelog deploy/postgres -- sh -c 'psql ... "SELECT 1;"'
k3d node start k3d-mini-nortelog-agent-1
```

### Lo observado

| Momento | `agent-1` | Web/Envíos/Adminer (URL :8080) | PostgreSQL por `kubectl exec` |
| --- | --- | --- | --- |
| Antes | Ready | OK | OK |
| Recién parado | (dejando de ser Ready) | Fallan: respuesta vacía | OK |
| A los 52 s | NotReady | Fallan: respuesta vacía | OK |
| A los 84 s | NotReady | Fallan: respuesta vacía | OK |
| Tras rearrancar (94 s) | Ready | OK | OK |

En cada momento de la tabla se comprobaron con `curl` las tres URL públicas
(web, envíos y adminer) y PostgreSQL con un `SELECT 1` por `kubectl exec`.

Los Pods de `web` y `envios` que vivían en otros nodos siguieron `1/1 Ready`
durante toda la caída, y PostgreSQL (que estaba en `agent-0`) respondió por
`kubectl exec` sin interrupción. Sin embargo, **ninguna URL externa
respondió** mientras el nodo estuvo parado, contra la intuición de que
bastaría con tener réplicas en los nodos supervivientes.

### Causa confirmada

K3s instala **un solo Pod de Traefik** (Deployment con 1 réplica), y en este
clúster quedó programado en `agent-1`:

```text
$ kubectl get endpoints traefik -n kube-system
NAME      ENDPOINTS                         AGE
traefik   10.42.1.11:8443,10.42.1.11:8000   8m
$ kubectl get pods -n kube-system -l app.kubernetes.io/name=traefik -o wide
traefik-9bcdbbd9-kgg7v   1/1   Running   0   ...   k3d-mini-nortelog-agent-1
```

El Service `traefik` (LoadBalancer con klipper/servicelb) tiene un único
endpoint: ese Pod. Aunque el `serverlb` de k3d reenvía el puerto 8080 a los
nodos `agent-0`, `agent-1` y `server-0`, el servicelb de cada nodo superviviente
reenviaba al Pod de Traefik caído. El log del serverlb durante la caída lo
confirma:

```text
upstream: "172.31.0.5:80" ... timed out while connecting to upstream
"no live upstreams while connecting to upstream"
```

No hubo recuperación automática en los 84 s observados: el Pod de Traefik no
fue desalojado del nodo NotReady en esa ventana, porque el desalojo de Pods
de un nodo NotReady respeta la tolerancia por defecto de 300 s antes de la
evicción (`pod-eviction-timeout` en el taint `node.kubernetes.io/not-ready`),
muy superior a los 84 s observados. La recuperación solo llegó al rearrancar
el nodo: `agent-1` Ready a los **94 s** desde el stop y los seis Pods del
namespace Ready a los **101 s**.

Conclusión de la prueba: la réplica de los Pods de aplicación no basta si el
punto de entrada es único. En un clúster real se pondrían varias réplicas de
Traefik repartidas y un balanceador con health checks que retire los nodos
caídos.

> **Nota sobre la colocación del Pod de Traefik.** Que la caída de `agent-1`
> tumbe también el HTTP depende de dónde haya programado el scheduler el
> único Pod de Traefik, y eso cambia entre reconstrucciones del clúster. En
> la sesión cronometrada de esta prueba estaba en `agent-1` (endpoint
> `10.42.1.11`). Tras las reconstrucciones de las pruebas 6c y 7, el mismo Pod
> quedó en `agent-0`, y al repetir la parada de `agent-1` la web respondió
> `HTTP 200` con el nodo en `NotReady` (captura siguiente): el riesgo no ha
> desaparecido, solo ha cambiado de nodo. Por eso la corrección correcta no
> es «mover Traefik a otro nodo», sino replicarlo.

![Caída de agent-1 en una reconstrucción posterior: Traefik está en agent-0 y la web sigue respondiendo](capturas/terminal-nodo.png)

## Prueba 6: persistencia en tres niveles

Preparación: tabla `envios` con tres filas, creada conectando por `exec` al
contenedor de PostgreSQL con las variables del Secret:

```bash
kubectl exec -n mini-nortelog deploy/postgres -- sh -c \
  'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "CREATE TABLE envios (...); INSERT ...;"'
```

Antes de los tres niveles se comprobó **dónde** vive el volumen. El PV
`local-path` apunta a una ruta del sistema de ficheros del nodo:

```text
/var/lib/rancher/k3s/storage/pvc-a6ae7774-..._mini-nortelog_postgres-data
nodo seleccionado: k3d-mini-nortelog-agent-0
```

y dentro del contenedor Docker de ese agente se ven los ficheros de datos de
PostgreSQL (`PG_VERSION`, `base/`, `global/`, …; 47 MiB) ejecutando
`docker exec k3d-mini-nortelog-agent-0 ls -la <ruta>`. Es decir: el volumen
«persistente» es un directorio dentro del contenedor-nodo, no un volumen
Docker ni almacenamiento externo. De ahí los tres resultados siguientes.

### 6a. Borrar el Pod de PostgreSQL: sobreviven

Se borró el Pod y el Deployment creó otro en el mismo nodo (`agent-0`, la
afinidad del PV local-path obliga a ese nodo). A los **13 s** PostgreSQL
estaba disponible y `SELECT count(*) FROM envios` devolvió **3**. El PVC se
vuelve a montar tal cual porque el directorio sigue en el contenedor del nodo.

### 6b. `make stop` y `make start`: sobreviven

Con el clúster parado y arrancado (74 s hasta tener los cuatro Deployments
disponibles), la tabla siguió teniendo **3 filas**: parar un contenedor no
borra su sistema de ficheros.

### 6c. `make destroy` y reconstruir: no sobreviven

Tras destruir el clúster y reconstruirlo completo (106 s), la base de datos
arrancó vacía:

```text
$ psql -c '\dt'
Did not find any relations.
$ psql -c 'SELECT count(*) FROM envios;'
ERROR:  relation "envios" does not exist
```

Al borrar el clúster, k3d borra los contenedores-nodo, y con ellos el
directorio de `local-path`: el nuevo PVC se aprovisiona en un directorio
nuevo y PostgreSQL inicializa una base vacía. «Persistente» aquí significa
persistente mientras exista el contenedor del nodo; la persistencia real
frente a la destrucción exigiría un volumen Docker nombrado montado en el
nodo, una StorageClass con almacenamiento externo o copias/exportaciones de
la base, ninguna de las cuales es el alcance de este proyecto: es una de las
limitaciones documentadas en el README y en el ADR 001.

![Persistencia: la tabla sobrevive a borrar el Pod de PostgreSQL](capturas/terminal-persistencia.png)

## Prueba 7: reconstrucción total

```bash
make destroy   # 8 s
time make cluster secret deploy test
```

Resultado: el clúster fue destruido en 8 s y reconstruido (crear clúster,
Secret, despliegue y prueba de las tres URL) en **92 s**, 100 s en total.
En la primera instalación en frío sobre esta máquina el despliegue tardó un
orden similar (la creación del clúster sola ocupó 25 s). Las imágenes quedan
en la caché de Docker del anfitrión entre destrucciones parciales, pero los
contenedores-nodo nuevos vuelven a descargarlas a través de containerd; aun
así, el entorno completo se levanta en menos de dos minutos.

![Las tres URL responden tras el despliegue](capturas/terminal-urls.png)

## Prueba extra: `make images`

El objetivo descarga las cuatro imágenes y las importa con
`k3d image import`. En esta combinación de versiones (Docker 29.1.3, k3d
v5.9.0) la importación falló de forma silenciada: con `--mode=direct` terminó
con error y, en el modo por defecto, cada nodo registró
`ctr: content digest sha256:... not found` aunque el comando salía con código
0; una imagen de prueba nueva (`nginx:1.29.0-alpine`) efectivamente **no**
apareció en los nodos tras importarla. El tar generado por `docker save` sí
se importa bien con `ctr -n k8s.io images import` dentro de cada nodo, así que
el objetivo verifica cada imagen en cada nodo (`ctr images ls`) e importa las
que falten con ese método. Verificación final: las cuatro imágenes presentes
en los tres nodos y `make test` en verde (96 s).
