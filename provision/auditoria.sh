#!/usr/bin/env bash
# =============================================================================
# auditoria.sh <antes|despues> - Audita el sitio con WPScan y guarda el informe
#
# Se ejecuta dos veces durante el despliegue: antes y después de seguridad.sh.
# Un fallo de la auditoría (por ejemplo, sin conexión a Internet) se avisa, pero
# no detiene el despliegue: la web debe quedar funcionando.
# =============================================================================
set -uo pipefail
source /root/lemp.env
export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8

FASE="${1:?Uso: auditoria.sh antes|despues}"
DESTINO="/var/log/wpscan"
INFORME="$DESTINO/wpscan-${FASE}.txt"
mkdir -p "$DESTINO"

# El informe previo solo tiene sentido antes del refuerzo: si ya existe (al
# repetir vagrant provision), se conserva.
if [[ "$FASE" == "antes" && -s "$INFORME" ]]; then
  echo "==> [WPScan] Ya existe el informe previo al refuerzo: se conserva"
  exit 0
fi

if ! command -v wpscan >/dev/null; then
  echo "==> [WPScan] Instalando (tarda unos minutos: compila algunas dependencias)"
  if ! { apt-get install -y -q ruby ruby-dev build-essential libcurl4-openssl-dev \
           libxml2-dev libxslt1-dev zlib1g-dev pkg-config libffi-dev libyaml-dev &&
         gem install wpscan --no-document; }; then
    echo "AVISO: no se ha podido instalar WPScan; se continúa sin auditoría" >&2
    exit 0
  fi
fi
wpscan --update --no-banner || echo "AVISO: no se ha podido actualizar la base de datos de WPScan" >&2

echo "==> [WPScan] Auditoría: $FASE del refuerzo"
# --disable-tls-checks: el certificado es autofirmado
# --clear-cache: sin esto, la segunda auditoría reutilizaría las respuestas que
#              WPScan guardó en la primera y parecería que nada ha cambiado
# --enumerate: p  = plugins más populares     t   = temas más populares
#              cb = copias de wp-config.php   dbe = volcados de la base de datos
#              u1-10 = usuarios con identificador del 1 al 10
opciones=(--url "https://localhost:${HTTPS_PORT}/" --disable-tls-checks --no-banner --clear-cache
          --enumerate p,t,cb,dbe,u1-10 --plugins-detection mixed
          --format cli-no-colour --output "$INFORME")
[[ -z "${WPSCAN_API_TOKEN:-}" ]] || opciones+=(--api-token "$WPSCAN_API_TOKEN")

wpscan "${opciones[@]}"
codigo=$?
# Códigos de WPScan: 0 = correcto; 5 = correcto y con vulnerabilidades encontradas
if [[ $codigo -ne 0 && $codigo -ne 5 ]]; then
  echo "AVISO: WPScan ha terminado con el código $codigo. Revisa $INFORME" >&2
fi
chmod 644 "$INFORME" 2>/dev/null
echo "==> [WPScan] Informe guardado en $INFORME"
exit 0
