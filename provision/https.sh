#!/usr/bin/env bash
# =============================================================================
# https.sh - Certificado autofirmado, HTTP/2 y redirección de HTTP a HTTPS
# =============================================================================
set -euo pipefail
source /root/lemp.env

WEB_ROOT="/var/www/wordpress"
CERT="/etc/ssl/certs/wordpress-localhost.crt"
KEY="/etc/ssl/private/wordpress-localhost.key"
URL="https://localhost:${HTTPS_PORT}"
wp() { sudo -u www-data -- /usr/local/bin/wp --path="$WEB_ROOT" "$@"; }

echo "==> [HTTPS] Certificado autofirmado"
# Solo se genera si no existe o si caduca en menos de 30 días. Los navegadores
# ignoran el CN: lo que comprueban es el nombre alternativo (SAN).
if ! openssl x509 -in "$CERT" -noout -checkend 2592000 >/dev/null 2>&1; then
  openssl req -x509 -newkey rsa:2048 -sha256 -days 365 -nodes \
    -keyout "$KEY" -out "$CERT" \
    -subj "/C=ES/ST=Badajoz/L=Merida/O=IES Albarregas/OU=ASIR - Abel Martin/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "keyUsage=critical,digitalSignature,keyEncipherment" \
    -addext "extendedKeyUsage=serverAuth"
fi
chmod 600 "$KEY"

echo "==> [HTTPS] Sitio de Nginx"
cat > /etc/nginx/sites-available/wordpress <<EOF
# HTTP: solo redirige. El puerto va escrito porque el navegador está en el
# anfitrión, donde el 443 de esta máquina es el ${HTTPS_PORT}.
server {
    listen 80 default_server;
    server_name _;
    return 301 ${URL}\$request_uri;
}

# HTTPS con HTTP/2
server {
    listen 443 ssl http2 default_server;
    # WordPress se hace peticiones a sí mismo (por ejemplo, en el diagnóstico de
    # salud del sitio) usando su dirección pública. Como dentro de la máquina no
    # existe el mapeo de puertos, Nginx escucha también en ${HTTPS_PORT}, solo en local.
    listen 127.0.0.1:${HTTPS_PORT} ssl http2;
    server_name localhost;

    ssl_certificate     ${CERT};
    ssl_certificate_key ${KEY};
    ssl_protocols       TLSv1.2 TLSv1.3;
    ssl_session_cache   shared:SSL:10m;

    include snippets/wordpress.conf;
}
EOF
nginx -t
systemctl reload nginx

echo "==> [HTTPS] WordPress sobre HTTPS"
wp option update home "$URL"
wp option update siteurl "$URL"
# Cambia las direcciones HTTP ya guardadas en la base de datos (enlaces e
# imágenes) para que no haya contenido mixto. La columna guid no se toca nunca.
wp search-replace "http://localhost:${HTTP_PORT}" "$URL" --all-tables --skip-columns=guid --report-changed-only
# El inicio de sesión y el panel de administración, siempre por HTTPS
wp config set FORCE_SSL_ADMIN true --raw
wp cache flush
wp rewrite flush
chmod 640 "$WEB_ROOT/wp-config.php"
echo "==> [HTTPS] Sitio disponible en $URL"
