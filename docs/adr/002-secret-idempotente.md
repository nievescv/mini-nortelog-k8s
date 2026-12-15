# ADR 002: crear el Secret con el namespace ya existente (`make secret` idempotente)

- Estado: aceptado
- Fecha: 15/12/2026
- Proyecto: mini-nortelog-k8s

## Contexto

El objetivo `make secret` creaba el Secret de PostgreSQL con
`kubectl create secret` antes de que existiera el namespace `mini-nortelog`
en un clúster recién creado: el namespace lo aportaba el despliegue
posterior (`kubectl apply -k k8s/`), así que la cadena
`make cluster secret deploy test` fallaba con
`namespaces "mini-nortelog" not found` (incidencia I-01 del informe). El
mismo fallo se reprodujo en el primer despliegue de GitHub Actions, porque
el step de CI repetía el `kubectl create secret` a mano sin pasar por el
`Makefile`.

## Decisión

El objetivo `secret` del `Makefile` crea primero el namespace en modo
`--dry-run=client` aplicado (`kubectl apply`), que es idempotente si el
namespace ya existe, y después crea o actualiza el Secret desde `.env`. La
pipeline reutiliza ese mismo objetivo (`make secret`) en lugar de duplicar
la lógica en el workflow, de modo que local y CI comparten exactamente el
mismo camino de creación del Secret.

## Consecuencias

### Ventajas

- La cadena completa funciona desde un clúster vacío, sin reordenar los
  objetivos que el enunciado fija (`cluster secret deploy test`).
- El objetivo es repetible: ejecutarlo dos veces actualiza el Secret en
  lugar de fallar, y el `namespace.yaml` versionado sigue aplicando sin
  conflicto en el despliegue.
- Una única fuente de verdad para el Secret: si cambia cómo se crea, se
  cambia en el `Makefile` y CI lo hereda.

### Limitaciones

- La CI pasa a depender de que el ejecutor tenga GNU Make (las imágenes
  `ubuntu-latest` de GitHub Actions lo incluyen, verificado); si se
  ejecutara en un contenedor mínimo sin Make habría que volver al
  `kubectl` explícito conservando la creación previa del namespace.
- El namespace creado por `make secret` no lleva las etiquetas del
  `namespace.yaml` versionado hasta el despliegue posterior; no afecta al
  funcionamiento porque el Secret solo necesita que el namespace exista.
