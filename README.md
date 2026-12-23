# Chequeo de salud de servidor por SSH

Revisa el estado de uno o más servidores Linux: disco, memoria, carga y contenedores Docker. Marca cada punto como OK, ADVERTENCIA o CRÍTICO. No modifica nada en el servidor.

## Qué necesitas descargar

Un solo archivo; no hace falta descargar el repositorio.

1. Abre [`chequeo.sh`](chequeo.sh) en GitHub.
2. Presiona el botón **Download raw file** (flecha hacia abajo), arriba a la derecha del código.

También necesitas:

- **Bash.** Linux ya lo incluye. En Windows, instala [Git para Windows](https://git-scm.com/downloads/win), que trae Git Bash, o usa WSL. Esta herramienta no usa Python.
- **Acceso con llave SSH** al servidor, y haberte conectado al menos una vez con `ssh usuario@host`.

## Cómo usarlo

1. Abre una terminal Bash en la carpeta donde guardaste el archivo.
2. Ejecuta `bash chequeo.sh`.
3. Elige qué revisar y completa el servidor y el puerto.

```
Usuario y direccion del servidor
  Ejemplo: ana@192.0.2.10
> ana@192.0.2.10

== ana@192.0.2.10 (ana@192.0.2.10)
  OK          Memoria usada 45%
  CRITICO     Disco / al 91%
```

---

## Desarrollo

Lo que sigue documenta cómo se construyó la herramienta. No hace falta para usarla.

**Estado:** nivel 1 terminado. Nivel 2 en curso.

### Problema

Revisar un servidor implica conectarse y ejecutar varios comandos a mano (disco, memoria, carga, servicios, contenedores) y es fácil olvidar alguno o no notar un problema a tiempo.

### Objetivo

Un script en Bash que se conecta a uno o más servidores por SSH, revisa su estado y entrega un resumen claro con alertas cuando algo supera un umbral.

### Nivel 1 (mínimo para considerarla terminada)

- [x] Lee la lista de servidores desde un archivo de configuración (host, usuario, puerto).
- [x] Usa **autenticación por llave SSH**, nunca contraseñas en el script.
- [x] Revisa: uso de disco por partición, memoria, carga de CPU y tiempo encendido (uptime).
- [x] Revisa el estado de los contenedores Docker (en ejecución, detenidos o reiniciándose).
- [x] Umbrales configurables (por ejemplo, disco sobre 85%) y marca cada punto como OK, ADVERTENCIA o CRÍTICO.
- [x] Si un servidor no responde, lo informa y continúa con el siguiente.
- [x] Código de salida distinto de cero si hay algún punto crítico (útil para automatizarlo después).

### Nivel 2 (extras)

- [ ] Revisión de servicios específicos (`systemctl is-active`) definidos en la configuración.
- [ ] Revisión de puertos abiertos esperados.
- [ ] Reporte en Markdown o HTML con fecha, guardado en una carpeta de historial.
- [ ] Ejecución periódica con `cron` y aviso por correo o notificación cuando hay un crítico.
- [x] Pasar `shellcheck` sin advertencias.

### Criterios de aceptación

- Funciona contra mi servidor personal y contra uno que no responde, sin quedarse colgado (timeout de conexión).
- No queda ninguna contraseña ni IP real en el repositorio (usar un archivo de ejemplo).
- El resumen se entiende de un vistazo.

### Uso avanzado

Con argumentos no hace preguntas, lo que sirve para automatizarlo con `cron`.

Requiere Bash (Linux, WSL o Git Bash) y acceso con llave SSH a los servidores.

```bash
cp servidores.ejemplo.conf servidores.conf     # editar con tus servidores
bash chequeo.sh --config servidores.conf
bash chequeo.sh --servidor ana@192.0.2.10 --puerto 22
bash chequeo.sh --local                        # revisa la máquina actual (Linux o WSL)
DISCO_CRITICO=95 bash chequeo.sh --local       # umbrales por variable de entorno
bash tests/test_chequeo.sh
```

### Qué practico

Scripting en Bash (funciones, argumentos, códigos de salida), SSH con llaves, comandos de administración Linux (`df`, `free`, `uptime`, `docker ps`), manejo de timeouts y buenas prácticas de seguridad.
