#!/usr/bin/env bash
#
# Chequeo de salud de servidores por SSH.
#
# Se conecta a cada servidor de la lista, recolecta disco, memoria, carga,
# tiempo encendido y estado de los contenedores Docker, y marca cada punto
# como OK, ADVERTENCIA o CRITICO segun umbrales configurables.
#
# Uso:
#   ./chequeo.sh                            # sin argumentos: pregunta paso a paso
#   ./chequeo.sh --servidor ana@192.0.2.10 --puerto 22
#   ./chequeo.sh --config servidores.conf
#   ./chequeo.sh --local                    # revisa esta misma maquina, sin SSH
#
# Codigos de salida:
#   0  todo OK o solo advertencias
#   1  algun punto CRITICO o algun servidor que no respondio
#   2  error de uso (argumentos o archivo de configuracion)

# --- Modo estricto ------------------------------------------------------------
# -u: error si se usa una variable que no existe (evita errores de tipeo).
# -o pipefail: un pipeline falla si falla cualquiera de sus comandos.
# (No usamos -e a proposito: queremos seguir con el siguiente servidor si uno falla.)
set -uo pipefail

# --- Umbrales -----------------------------------------------------------------
# La sintaxis ${VAR:-valor} usa la variable de entorno si existe, o el valor
# por defecto si no. Asi se pueden cambiar sin editar el script:
#   DISCO_CRITICO=95 ./chequeo.sh --local
DISCO_ADVERTENCIA=${DISCO_ADVERTENCIA:-75}
DISCO_CRITICO=${DISCO_CRITICO:-85}
MEMORIA_ADVERTENCIA=${MEMORIA_ADVERTENCIA:-80}
MEMORIA_CRITICO=${MEMORIA_CRITICO:-90}
# Carga por nucleo: 1.0 significa que la CPU esta ocupada al 100%.
CARGA_ADVERTENCIA=${CARGA_ADVERTENCIA:-0.8}
CARGA_CRITICA=${CARGA_CRITICA:-1.5}
TIMEOUT_SSH=${TIMEOUT_SSH:-5}

# Formatos aceptados. El destino no puede empezar con "-", para que ssh nunca
# lo confunda con una de sus opciones.
PATRON_DESTINO='^[A-Za-z0-9_][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9.:-]*$'
PATRON_PUERTO='^[0-9]{1,5}$'

# --- Colores (solo si la salida es una terminal) ------------------------------
# [[ -t 1 ]] es verdadero cuando la salida estandar es una terminal. Si se
# redirige a un archivo, no se agregan codigos de color que lo ensuciarian.
if [[ -t 1 ]]; then
  VERDE=$'\e[32m'; AMARILLO=$'\e[33m'; ROJO=$'\e[31m'; NEGRITA=$'\e[1m'; NORMAL=$'\e[0m'
else
  VERDE=""; AMARILLO=""; ROJO=""; NEGRITA=""; NORMAL=""
fi

# --- Script que se ejecuta en el servidor -------------------------------------
# Todo esto se envia por SSH y corre en la maquina remota. Imprime lineas
# CLAVE=VALOR, faciles de leer de vuelta. Las comillas en 'FIN' evitan que
# las variables se expandan aqui: se expanden alla, en el servidor.
read -r -d '' RECOLECTOR <<'FIN'
echo "HOST=$(hostname)"
echo "UPTIME=$(uptime -p 2>/dev/null || uptime)"
echo "NUCLEOS=$(nproc)"
echo "CARGA=$(cut -d' ' -f1 /proc/loadavg)"
# Memoria usada en %: (total - disponible) / total.
awk '/MemTotal/ {t=$2} /MemAvailable/ {d=$2} END {printf "MEMORIA=%d\n", (t-d)*100/t}' /proc/meminfo
# Disco: una linea por particion real (se ignoran tmpfs y similares).
df -P -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null | awk 'NR>1 {gsub("%","",$5); print "DISCO=" $6 "|" $5}'
if command -v docker >/dev/null 2>&1; then
  docker ps -a --format 'DOCKER={{.Names}}|{{.State}}' 2>/dev/null || echo "DOCKER_ERROR=sin permisos para docker"
else
  echo "DOCKER_AUSENTE=1"
fi
FIN

# --- Funciones ----------------------------------------------------------------
uso() {
  cat <<EOF
Uso: $0 [--config ARCHIVO | --servidor USUARIO@HOST [--puerto N] | --local]

  (sin argumentos)  Pregunta paso a paso que revisar
  --servidor DEST   Revisa un solo servidor por SSH (usuario@host)
  --puerto N        Puerto SSH de --servidor (por defecto: 22)
  --config ARCHIVO  Lista de servidores (una linea: nombre usuario@host puerto)
  --local           Revisa esta maquina, sin SSH
  -h, --help        Muestra esta ayuda

Umbrales (variables de entorno): DISCO_ADVERTENCIA=$DISCO_ADVERTENCIA DISCO_CRITICO=$DISCO_CRITICO
  MEMORIA_ADVERTENCIA=$MEMORIA_ADVERTENCIA MEMORIA_CRITICO=$MEMORIA_CRITICO
  CARGA_ADVERTENCIA=$CARGA_ADVERTENCIA CARGA_CRITICA=$CARGA_CRITICA (por nucleo) TIMEOUT_SSH=$TIMEOUT_SSH
EOF
}

# Clasifica un valor entero contra dos umbrales. Imprime OK, ADVERTENCIA o CRITICO.
clasificar() {
  local valor=$1 advertencia=$2 critico=$3
  if (( valor >= critico )); then echo "CRITICO"
  elif (( valor >= advertencia )); then echo "ADVERTENCIA"
  else echo "OK"; fi
}

# Bash solo compara enteros, asi que la carga (decimal) se compara con awk.
clasificar_carga() {
  local carga=$1 nucleos=$2
  awk -v c="$carga" -v n="$nucleos" -v a="$CARGA_ADVERTENCIA" -v k="$CARGA_CRITICA" \
    'BEGIN { r = c / n; if (r >= k) print "CRITICO"; else if (r >= a) print "ADVERTENCIA"; else print "OK" }'
}

# Imprime una linea con color segun el estado.
linea() {
  local estado=$1 texto=$2 color=$VERDE
  [[ $estado == "ADVERTENCIA" ]] && color=$AMARILLO
  [[ $estado == "CRITICO" ]] && color=$ROJO
  printf "  %s%-11s%s %s\n" "$color" "$estado" "$NORMAL" "$texto"
}

# Lee las lineas CLAVE=VALOR (por la entrada estandar), muestra el reporte
# y devuelve 1 si hubo algun CRITICO. Separar "recolectar" de "evaluar"
# permite probar esta funcion con datos falsos, sin ningun servidor.
evaluar() {
  local hay_critico=0 nucleos=1 carga="" clave valor estado
  while IFS='=' read -r clave valor; do
    case $clave in
      HOST)     printf "  Host:        %s\n" "$valor" ;;
      UPTIME)   printf "  Encendido:   %s\n" "$valor" ;;
      NUCLEOS)  nucleos=$valor ;;
      CARGA)    carga=$valor ;;
      MEMORIA)
        estado=$(clasificar "$valor" "$MEMORIA_ADVERTENCIA" "$MEMORIA_CRITICO")
        linea "$estado" "Memoria usada ${valor}%"
        [[ $estado == "CRITICO" ]] && hay_critico=1 ;;
      DISCO)
        local punto=${valor%%|*} uso=${valor##*|}   # separa "/home|42" en "/home" y "42"
        estado=$(clasificar "$uso" "$DISCO_ADVERTENCIA" "$DISCO_CRITICO")
        linea "$estado" "Disco ${punto} al ${uso}%"
        [[ $estado == "CRITICO" ]] && hay_critico=1 ;;
      DOCKER)
        local nombre=${valor%%|*} estado_docker=${valor##*|}
        case $estado_docker in
          running)    estado="OK" ;;
          restarting) estado="CRITICO"; hay_critico=1 ;;
          *)          estado="ADVERTENCIA" ;;
        esac
        linea "$estado" "Contenedor ${nombre} (${estado_docker})" ;;
      DOCKER_ERROR)   linea "ADVERTENCIA" "Docker: $valor" ;;
      DOCKER_AUSENTE) printf "  Docker:      no instalado\n" ;;
    esac
  done
  if [[ -n $carga ]]; then
    estado=$(clasificar_carga "$carga" "$nucleos")
    linea "$estado" "Carga ${carga} con ${nucleos} nucleo(s)"
    [[ $estado == "CRITICO" ]] && hay_critico=1
  fi
  return $hay_critico
}

# Revisa un servidor por SSH. BatchMode=yes hace que falle en vez de pedir
# contrasena: este script solo funciona con llaves SSH, a proposito.
chequear_remoto() {
  local nombre=$1 destino=$2 puerto=$3 datos
  printf "\n%s== %s (%s)%s\n" "$NEGRITA" "$nombre" "$destino" "$NORMAL"
  if ! datos=$(ssh -o BatchMode=yes -o ConnectTimeout="$TIMEOUT_SSH" -p "$puerto" \
                   "$destino" 'bash -s' <<<"$RECOLECTOR" 2>/dev/null); then
    linea "CRITICO" "No responde por SSH (timeout ${TIMEOUT_SSH}s o llave no autorizada)"
    return 1
  fi
  evaluar <<<"$datos"
}

chequear_local() {
  printf "\n%s== local%s\n" "$NEGRITA" "$NORMAL"
  evaluar < <(bash -c "$RECOLECTOR")
}

# --- Modo interactivo ---------------------------------------------------------
# Muestra que se pide y un ejemplo, y repite hasta que la respuesta calce con
# la expresion regular. Deja el resultado en la variable global RESPUESTA.
# Devuelve 1 si se cierra la entrada (Ctrl+D).
preguntar() {
  local etiqueta=$1 ejemplo=$2 patron=$3 defecto=${4:-}
  printf "\n%s\n  Ejemplo: %s\n" "$etiqueta" "$ejemplo"
  [[ -n $defecto ]] && printf "  Enter = %s\n" "$defecto"
  while true; do
    printf "> "
    IFS= read -r RESPUESTA || return 1
    RESPUESTA=${RESPUESTA:-$defecto}
    [[ $RESPUESTA =~ $patron ]] && return 0
    echo "  Respuesta no valida. Intenta de nuevo."
  done
}

# Hace las preguntas y llama a main con los argumentos equivalentes.
modo_interactivo() {
  local destino
  echo "CHEQUEO DE SERVIDORES"
  echo "Revisa disco, memoria, carga y contenedores Docker. No modifica nada."
  printf "\n  1. Un servidor por SSH\n  2. Varios servidores, desde un archivo\n  3. Esta misma maquina (Linux o WSL)\n"
  preguntar "Numero de lo que quieres revisar" "1" '^[123]$' || return 2
  case $RESPUESTA in
    1)
      echo
      echo "Necesitas entrar con llave SSH y haberte conectado al menos una vez con 'ssh usuario@host'."
      preguntar "Usuario y direccion del servidor" "ana@192.0.2.10" "$PATRON_DESTINO" || return 2
      destino=$RESPUESTA
      preguntar "Puerto SSH" "2222" "$PATRON_PUERTO" "22" || return 2
      main --servidor "$destino" --puerto "$RESPUESTA" ;;
    2)
      printf "\nEl archivo lleva un servidor por linea: nombre usuario@host puerto\n"
      echo "  mi-vps  ana@192.0.2.10  22"
      while true; do
        preguntar "Archivo con la lista de servidores" "servidores.conf" '.' || return 2
        [[ -f $RESPUESTA ]] && break
        echo "  No existe el archivo '$RESPUESTA'."
      done
      main --config "$RESPUESTA" ;;
    3) main --local ;;
  esac
}

main() {
  local config="" local_mode=0 servidor="" puerto_servidor=22
  while (( $# > 0 )); do
    case $1 in
      # Dos "shift" separados: "shift 2" no avanza si falta el valor y el
      # while no terminaria nunca.
      --config)   config=${2:-}; shift; shift ;;
      --servidor) servidor=${2:-}; shift; shift
                  [[ $servidor =~ $PATRON_DESTINO ]] || { echo "Error: --servidor debe ser usuario@host" >&2; return 2; } ;;
      --puerto)   puerto_servidor=${2:-}; shift; shift
                  [[ $puerto_servidor =~ $PATRON_PUERTO ]] || { echo "Error: --puerto debe ser un numero" >&2; return 2; } ;;
      --local)  local_mode=1; shift ;;
      -h|--help) uso; return 0 ;;
      *) echo "Argumento desconocido: $1" >&2; uso >&2; return 2 ;;
    esac
  done

  printf "%sChequeo de servidores - %s%s\n" "$NEGRITA" "$(date '+%Y-%m-%d %H:%M')" "$NORMAL"
  local resultado=0

  if (( local_mode )); then
    chequear_local || resultado=1
  elif [[ -n $servidor ]]; then
    chequear_remoto "$servidor" "$servidor" "$puerto_servidor" </dev/null || resultado=1
  elif [[ -n $config ]]; then
    [[ -f $config ]] || { echo "Error: no existe el archivo '$config'" >&2; return 2; }
    local nombre destino puerto
    # Lee el archivo linea por linea, ignorando comentarios (#) y lineas vacias.
    # "|| [[ -n $nombre ]]" procesa tambien la ultima linea si no termina en salto.
    while read -r nombre destino puerto || [[ -n ${nombre:-} ]]; do
      [[ -z ${nombre:-} || $nombre == \#* ]] && continue
      chequear_remoto "$nombre" "$destino" "${puerto:-22}" </dev/null || resultado=1
    done < "$config"
  else
    uso >&2
    return 2
  fi

  echo
  if (( resultado == 0 )); then echo "${VERDE}Sin problemas criticos.${NORMAL}"
  else echo "${ROJO}Hay puntos criticos: revisa el detalle.${NORMAL}"; fi
  return $resultado
}

# Igual que el "if __name__ == '__main__'" de Python: main solo corre si el
# archivo se ejecuta directamente, no cuando las pruebas lo cargan con 'source'.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  # [[ -t 0 ]]: solo pregunta si hay una persona en la terminal. En cron, sin
  # argumentos, muestra la ayuda y termina en vez de quedarse esperando.
  if (( $# == 0 )) && [[ -t 0 ]]; then
    modo_interactivo; codigo=$?
    # Sin esta pausa, la ventana abierta con doble clic se cerraria de golpe.
    printf "\nPresiona Enter para cerrar..."; read -r _
    exit "$codigo"
  fi
  main "$@"
  exit $?
fi
