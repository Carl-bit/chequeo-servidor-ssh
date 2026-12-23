#!/usr/bin/env bash
# Pruebas del chequeo. Ejecutar con: bash tests/test_chequeo.sh
#
# Se carga el script con 'source' (sin ejecutar main) y se prueba la
# funcion evaluar() con datos falsos, sin necesitar ningun servidor.

cd "$(dirname "$0")/.." || exit 1
# shellcheck source=chequeo.sh
source ./chequeo.sh

pasadas=0; fallidas=0
comprobar() {   # comprobar "descripcion" condicion...
  local descripcion=$1; shift
  if "$@"; then pasadas=$((pasadas + 1)); echo "ok    $descripcion"
  else fallidas=$((fallidas + 1)); echo "FALLA $descripcion"; fi
}
contiene() { [[ $1 == *"$2"* ]]; }

salida=$(evaluar < ejemplos/datos_criticos.txt); codigo=$?
comprobar "datos criticos devuelven codigo 1"     test "$codigo" -eq 1
comprobar "disco al 91% es CRITICO"               contiene "$salida" "CRITICO     Disco / al 91%"
comprobar "disco al 40% es OK"                    contiene "$salida" "OK          Disco /home al 40%"
comprobar "memoria al 93% es CRITICO"             contiene "$salida" "CRITICO     Memoria usada 93%"
comprobar "contenedor reiniciandose es CRITICO"   contiene "$salida" "CRITICO     Contenedor api"
comprobar "contenedor detenido es ADVERTENCIA"    contiene "$salida" "ADVERTENCIA Contenedor viejo"
comprobar "carga 7.2 con 4 nucleos es CRITICO"    contiene "$salida" "CRITICO     Carga 7.20"

salida=$(evaluar < ejemplos/datos_sanos.txt); codigo=$?
comprobar "datos sanos devuelven codigo 0"        test "$codigo" -eq 0
comprobar "datos sanos no tienen CRITICO"         test "${salida/CRITICO/}" == "$salida"

comprobar "umbral 80 / 90: valor 85 es ADVERTENCIA" test "$(clasificar 85 80 90)" == "ADVERTENCIA"
comprobar "umbral exacto cuenta como CRITICO"     test "$(clasificar 90 80 90)" == "CRITICO"

DISCO_CRITICO=95
salida=$(evaluar < ejemplos/datos_criticos.txt)
comprobar "umbral configurable: 91% ya no es CRITICO con DISCO_CRITICO=95" contiene "$salida" "ADVERTENCIA Disco / al 91%"
# shellcheck disable=SC2034  # DISCO_CRITICO se lee dentro de evaluar()
DISCO_CRITICO=85

bash ./chequeo.sh --local > /dev/null; codigo=$?
comprobar "--local funciona en esta maquina (codigo 0 o 1)" test "$codigo" -le 1

bash ./chequeo.sh --config no_existe.conf > /dev/null 2>&1; codigo=$?
comprobar "archivo de configuracion inexistente devuelve 2" test "$codigo" -eq 2

timeout 5 bash ./chequeo.sh --config > /dev/null 2>&1; codigo=$?
comprobar "--config sin valor termina con codigo 2" test "$codigo" -eq 2

timeout 5 bash ./chequeo.sh < /dev/null > /dev/null 2>&1; codigo=$?
comprobar "sin argumentos ni terminal no pregunta (codigo 2)" test "$codigo" -eq 2

bash ./chequeo.sh --servidor '-oProxyCommand=x@host' > /dev/null 2>&1; codigo=$?
comprobar "destino que parece opcion de ssh se rechaza" test "$codigo" -eq 2

salida=$(printf '9\n1\nmalo\nnadie@127.0.0.1\n1\n' | TIMEOUT_SSH=2 modo_interactivo 2>&1); codigo=$?
comprobar "modo interactivo repite y revisa el servidor" contiene "$salida" "== nadie@127.0.0.1"
comprobar "modo interactivo devuelve 1 si no responde" test "$codigo" -eq 1

printf 'caido  nadie@127.0.0.1  1\n' > /tmp/caido.conf
TIMEOUT_SSH=2 bash ./chequeo.sh --config /tmp/caido.conf > /dev/null 2>&1; codigo=$?
comprobar "servidor que no responde devuelve 1 sin quedarse colgado" test "$codigo" -eq 1

echo; echo "$pasadas pasadas, $fallidas fallidas"
(( fallidas == 0 ))
