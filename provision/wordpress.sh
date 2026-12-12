#!/usr/bin/env bash
# =============================================================================
# wordpress.sh - Instala y configura WordPress con WP-CLI, sin asistente web
# =============================================================================
set -euo pipefail
source /root/lemp.env

WEB_ROOT="/var/www/wordpress"
# WP-CLI se ejecuta como www-data (el usuario de PHP-FPM), nunca como root.
wp() { sudo -u www-data -- /usr/local/bin/wp --path="$WEB_ROOT" "$@"; }

# El enunciado prohíbe que el administrador se llame admin: se comprueba.
if [[ "${WP_ADMIN_USER,,}" == "admin" ]]; then
  echo "ERROR: WP_ADMIN_USER no puede ser 'admin'. Cámbialo en el fichero .env" >&2
  exit 1
fi

echo "==> [WordPress] Instalando WP-CLI"
if [[ ! -x /usr/local/bin/wp ]]; then
  URL_CLI="https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar"
  curl -fsSL --retry 3 -o /tmp/wp-cli.phar "$URL_CLI"
  # Se verifica la suma SHA-512 oficial antes de instalar nada
  echo "$(curl -fsSL --retry 3 "${URL_CLI}.sha512")  /tmp/wp-cli.phar" | sha512sum -c -
  install -m 755 /tmp/wp-cli.phar /usr/local/bin/wp
  rm -f /tmp/wp-cli.phar
fi
# Carpeta de caché de WP-CLI y carpeta de la web, propiedad de www-data
install -d -o www-data -g www-data /var/www/.wp-cli "$WEB_ROOT"

if ! wp core is-installed 2>/dev/null; then
  echo "==> [WordPress] Descargando e instalando WordPress"
  # Se descarga la edición internacional y el idioma se añade después: cuando
  # sale una versión nueva, la edición en español puede tardar en publicarse y
  # "wp core download --locale=es_ES" fallaría.
  [[ -f "$WEB_ROOT/wp-load.php" ]] || wp core download

  # wp-config.php, con claves y sales únicas generadas por WP-CLI
  wp config create --force --dbhost=localhost --dbcharset=utf8mb4 \
    --dbname="$DB_NAME" --dbuser="$DB_USER" --dbpass="$DB_PASSWORD"

  # Esto sustituye al asistente del navegador. De momento se usa HTTP: https.sh
  # cambia después la dirección del sitio.
  wp core install --url="http://localhost:${HTTP_PORT}" --title="$WP_TITLE" \
    --admin_user="$WP_ADMIN_USER" --admin_password="$WP_ADMIN_PASSWORD" \
    --admin_email="$WP_ADMIN_EMAIL" --skip-email
  # Contenido de ejemplo de WordPress, que no se necesita
  wp post delete 1 2 3 --force || true
fi

echo "==> [WordPress] Idioma"
wp language core is-installed "$WP_LOCALE" || wp language core install "$WP_LOCALE"
wp site switch-language "$WP_LOCALE"
# La categoría inicial se creó antes de cambiar el idioma
wp term update category 1 --name="Sin categoría" --slug="sin-categoria"

echo "==> [WordPress] Ajustes generales"
wp config set DB_PASSWORD "$DB_PASSWORD" --quiet
wp option update blogname "$WP_TITLE"
wp option update blogdescription "$WP_TAGLINE"
wp option update timezone_string "$WP_TIMEZONE"
wp option update date_format 'j \d\e F \d\e Y'
# Enlaces permanentes con el nombre de la entrada
wp rewrite structure '/%postname%/'

echo "==> [WordPress] Tema y plugins"
wp theme is-installed "$WP_THEME" || wp theme install "$WP_THEME"
wp theme is-active "$WP_THEME" || wp theme activate "$WP_THEME"
for plugin in $WP_PLUGINS; do
  wp plugin is-installed "$plugin" || wp plugin install "$plugin"
  wp plugin is-active "$plugin" || wp plugin activate "$plugin"
done
# Traducciones al español. Que falte alguna no debe detener el despliegue.
wp language theme install --all "$WP_LOCALE" || true
wp language plugin install --all "$WP_LOCALE" || true

echo "==> [WordPress] Usuarios"
# crear_usuario <usuario> <contraseña> <correo> <rol> <nombre visible>
crear_usuario() {
  wp user get "$1" --field=ID >/dev/null 2>&1 ||
    wp user create "$1" "$3" --user_pass="$2" --role="$4" --display_name="$5"
}
crear_usuario "$WP_EDITOR_USER"      "$WP_EDITOR_PASSWORD"      "$WP_EDITOR_EMAIL"      editor      "$WP_EDITOR_NAME"
crear_usuario "$WP_AUTHOR_USER"      "$WP_AUTHOR_PASSWORD"      "$WP_AUTHOR_EMAIL"      author      "$WP_AUTHOR_NAME"
crear_usuario "$WP_CONTRIBUTOR_USER" "$WP_CONTRIBUTOR_PASSWORD" "$WP_CONTRIBUTOR_EMAIL" contributor "$WP_CONTRIBUTOR_NAME"

if wp plugin is-active easy-table-of-contents; then
  # Título del índice en español, con la función del propio plugin. No se usa
  # "wp option patch" porque lee el valor de la entrada estándar, que durante el
  # aprovisionamiento ocupa Vagrant, y falla.
  wp eval 'ezTOC_Option::set( "heading_text", "Índice" );'
  # Se da por cerrado el aviso del plugin para suscribirse a su boletín
  for usuario in $(wp user list --field=ID); do
    wp user meta update "$usuario" dismissed_wp_pointers eztoc_subscribe_pointer
  done
fi

echo "==> [WordPress] Contenido"
# crear_contenido <page|post> <slug> <título> <autor>
# El contenido HTML llega por la entrada estándar.
crear_contenido() {
  local html existe
  html="$(cat)"
  existe="$(wp post list --post_type="$1" --name="$2" --post_status=any --format=count)"
  if [[ "$existe" -eq 0 ]]; then
    wp post create --post_type="$1" --post_name="$2" --post_title="$3" \
      --post_author="$(wp user get "$4" --field=ID)" \
      --post_status=publish --post_content="$html"
  fi
}

crear_contenido page sobre-la-tienda "Sobre la tienda" "$WP_ADMIN_USER" <<'EOF'
<!-- wp:paragraph -->
<p>Tienda Abel Martín es el escaparate de una tienda de informática: componentes, equipos a medida y reparaciones.</p>
<!-- /wp:paragraph -->
<!-- wp:paragraph -->
<p>Es un proyecto de 2.º de ASIR del IES Albarregas. Funciona sobre Debian 12 con Nginx, PHP-FPM y MariaDB, y se despliega por completo con un único <code>vagrant up</code>.</p>
<!-- /wp:paragraph -->
EOF

crear_contenido post como-elegir-un-ssd "Cómo elegir un SSD para tu equipo" "$WP_EDITOR_USER" <<'EOF'
<!-- wp:paragraph -->
<p>Cambiar un disco mecánico por un SSD es una de las mejoras que más se notan en un ordenador antiguo. Antes de comprar, conviene mirar tres cosas.</p>
<!-- /wp:paragraph -->
<!-- wp:shortcode -->
[ez-toc]
<!-- /wp:shortcode -->
<!-- wp:heading -->
<h2 class="wp-block-heading">La conexión</h2>
<!-- /wp:heading -->
<!-- wp:paragraph -->
<p>Los SSD SATA de 2,5 pulgadas sirven para casi cualquier equipo. Los NVMe en formato M.2 son mucho más rápidos, pero la placa base tiene que admitirlos.</p>
<!-- /wp:paragraph -->
<!-- wp:heading -->
<h2 class="wp-block-heading">La capacidad</h2>
<!-- /wp:heading -->
<!-- wp:paragraph -->
<p>Con 500 GB hay espacio para el sistema y los programas. Si guardas juegos o vídeos, es mejor partir de 1 TB.</p>
<!-- /wp:paragraph -->
<!-- wp:heading -->
<h2 class="wp-block-heading">La resistencia</h2>
<!-- /wp:heading -->
<!-- wp:paragraph -->
<p>El fabricante la indica en TBW, los terabytes que se pueden escribir durante la garantía. Cuanto mayor sea la cifra, mejor.</p>
<!-- /wp:paragraph -->
EOF

crear_contenido post alargar-la-vida-del-portatil "Tres consejos para alargar la vida de tu portátil" "$WP_AUTHOR_USER" <<'EOF'
<!-- wp:paragraph -->
<p>Muchos de los portátiles que llegan a un taller tienen problemas que se podrían haber evitado con un poco de mantenimiento.</p>
<!-- /wp:paragraph -->
<!-- wp:shortcode -->
[ez-toc]
<!-- /wp:shortcode -->
<!-- wp:heading -->
<h2 class="wp-block-heading">Vigila la temperatura</h2>
<!-- /wp:heading -->
<!-- wp:paragraph -->
<p>No lo uses sobre la cama ni sobre el sofá: tapan las rejillas de ventilación. Limpia el polvo una vez al año.</p>
<!-- /wp:paragraph -->
<!-- wp:heading -->
<h2 class="wp-block-heading">Cuida la batería</h2>
<!-- /wp:heading -->
<!-- wp:paragraph -->
<p>Si lo tienes siempre enchufado, limita la carga al 80 % cuando el fabricante ofrezca esa opción.</p>
<!-- /wp:paragraph -->
<!-- wp:heading -->
<h2 class="wp-block-heading">Haz copias de seguridad</h2>
<!-- /wp:heading -->
<!-- wp:paragraph -->
<p>Los discos fallan sin avisar. Guarda una copia de tus ficheros en otro disco o en la nube.</p>
<!-- /wp:paragraph -->
EOF

echo "==> [WordPress] Propietario y permisos"
chown -R www-data:www-data "$WEB_ROOT"
find "$WEB_ROOT" -type d -exec chmod 755 {} +                          # carpetas
find "$WEB_ROOT" -type f ! -name wp-config.php -exec chmod 644 {} +    # ficheros
chmod 640 "$WEB_ROOT/wp-config.php"    # contiene la contraseña de la base de datos
echo "==> [WordPress] WordPress instalado"
