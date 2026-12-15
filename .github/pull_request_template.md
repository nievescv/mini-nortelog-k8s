## Qué cambia

<!-- Describe el cambio en una o dos frases: qué se modifica y por qué. -->

## Tipo de cambio

- [ ] `feat:` funcionalidad nueva
- [ ] `fix:` corrección
- [ ] `docs:` documentación
- [ ] `chore:` mantenimiento, CI o estructura

## Comprobaciones antes de fusionar

- [ ] La pipeline está en verde (validar + desplegar en k3d).
- [ ] Sin secretos en el diff: ni `.env`, ni kubeconfig, ni tokens.
- [ ] Las imágenes llevan versión fijada (nunca `latest`) y los
      contenedores nuevos tienen requests y limits.
- [ ] Si cambia un comportamiento verificable, `docs/pruebas.md`
      está actualizado con la evidencia.
- [ ] El mensaje de commit sigue Conventional Commits.
