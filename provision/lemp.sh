#!/usr/bin/env bash
# =============================================================================
# lemp.sh - Instala y configura la pila LEMP: Nginx, MariaDB y PHP-FPM
# =============================================================================
# -e: se detiene ante cualquier error; -u: falla si se usa una variable sin
# definir; pipefail: un fallo en una tubería cuenta como error.
set -euo pipefail
source /root/lemp.env
export DEBIAN_FRONTEND=noninteractive

WEB_ROOT="/var/www/wordpress"

echo "==> [LEMP] Instalando paquetes"
apt-get update -q
# Extensiones de PHP que necesita o recomienda WordPress:
#   mysql (base de datos), curl (peticiones externas), gd e imagick (imágenes),
#   intl y mbstring (idiomas y UTF-8), xml (RSS y editor) y zip (actualizaciones)
apt-get install -y -q nginx mariadb-server \
  php-fpm php-cli php-mysql php-curl php-gd php-imagick php-intl php-mbstring php-xml php-zip \
  curl ca-certificates openssl unzip less

# Versión de PHP instalada (8.2 en Debian 12), para no escribirla a mano
PHP_VERSION="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"

echo "==> [LEMP] Configurando PHP-FPM"
# post_max_size debe ser algo mayor que upload_max_filesize, porque la petición
# incluye el fichero y, además, el resto de campos del formulario.
cat > "/etc/php/${PHP_VERSION}/fpm/conf.d/99-wordpress.ini" <<EOF
upload_max_filesize = ${UPLOAD_MB}M
post_max_size = $((UPLOAD_MB + 8))M
memory_limit = 256M
max_execution_time = 120
date.timezone = ${WP_TIMEZONE}
EOF

echo "==> [LEMP] Configurando MariaDB"
# MariaDB solo escucha en la interfaz local: no es accesible desde fuera.
cat > /etc/mysql/mariadb.conf.d/99-solo-local.cnf <<'EOF'
[mysqld]
bind-address = 127.0.0.1
EOF
systemctl enable -q mariadb
systemctl restart mariadb

# Base de datos y usuario con permisos SOLO sobre ella. El usuario es
# @localhost, así que tampoco podría entrar desde otra máquina.
# En Debian, root entra en MariaDB por el socket local, sin contraseña.
mariadb <<EOF
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
ALTER USER '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
EOF

echo "==> [LEMP] Configurando Nginx"
mkdir -p "$WEB_ROOT" /etc/nginx/wordpress.d

# Reglas comunes de WordPress. Se guardan aparte para reutilizarlas tal cual en
# el servidor HTTPS que crea https.sh.
cat > /etc/nginx/snippets/wordpress.conf <<EOF
root ${WEB_ROOT};
index index.php;
charset utf-8;

# Tamaño máximo de una petición: tiene que admitir lo mismo que PHP
client_max_body_size $((UPLOAD_MB + 8))M;

# Reglas adicionales (las añade seguridad.sh)
include /etc/nginx/wordpress.d/*.conf;

# Enlaces permanentes: lo que no sea un fichero real lo resuelve WordPress
location / {
    try_files \$uri \$uri/ /index.php?\$args;
}

# Los ficheros PHP se envían a PHP-FPM por un socket local
location ~ \.php\$ {
    try_files \$uri =404;
    include fastcgi.conf;
    fastcgi_index index.php;
    fastcgi_pass unix:/run/php/php${PHP_VERSION}-fpm.sock;
    fastcgi_read_timeout 120s;
}

# Nunca se sirven ficheros ocultos (.git, .htaccess, .env...)
location ~ /\. {
    deny all;
}

# Caché en el navegador para los ficheros estáticos. No se incluye .ico porque
# WordPress genera /favicon.ico cuando no existe como fichero.
location ~* \.(css|js|png|jpe?g|gif|webp|svg|woff2?)\$ {
    try_files \$uri =404;
    expires 7d;
    access_log off;
}
EOF

# Sitio provisional por HTTP: https.sh lo sustituye por el definitivo.
cat > /etc/nginx/sites-available/wordpress <<'EOF'
server {
    listen 80 default_server;
    server_name localhost;
    include snippets/wordpress.conf;
}
EOF
ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
rm -f /etc/nginx/sites-enabled/default

nginx -t
systemctl enable -q nginx "php${PHP_VERSION}-fpm"
systemctl restart "php${PHP_VERSION}-fpm" nginx
echo "==> [LEMP] Pila LEMP lista"
