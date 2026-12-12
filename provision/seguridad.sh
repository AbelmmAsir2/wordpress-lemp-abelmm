#!/usr/bin/env bash
# =============================================================================
# seguridad.sh - Refuerza la instalación de WordPress, PHP y Nginx
# =============================================================================
set -euo pipefail
source /root/lemp.env
export DEBIAN_FRONTEND=noninteractive

WEB_ROOT="/var/www/wordpress"
PHP_VERSION="$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')"
wp() { sudo -u www-data -- /usr/local/bin/wp --path="$WEB_ROOT" "$@"; }

echo "==> [Seguridad] Panel de administración"
# Desaparecen el editor de temas y el de plugins
wp config set DISALLOW_FILE_EDIT true --raw

echo "==> [Seguridad] Versiones de Nginx, PHP y WordPress"
echo 'server_tokens off;' > /etc/nginx/conf.d/seguridad.conf
echo 'expose_php = Off' > "/etc/php/${PHP_VERSION}/fpm/conf.d/99-seguridad.ini"

# Plugin de uso obligatorio (mu-plugin): WordPress lo carga siempre y no se
# puede desactivar desde el panel.
install -d -o www-data -g www-data -m 755 "$WEB_ROOT/wp-content/mu-plugins"
cat > "$WEB_ROOT/wp-content/mu-plugins/refuerzo.php" <<'EOF'
<?php
/**
 * Plugin Name: Refuerzo de seguridad
 * Description: Oculta la versión de WordPress y evita la enumeración de usuarios.
 * Author: Abel Martín Marchena
 */
defined( 'ABSPATH' ) || exit;

// 1. Versión de WordPress: fuera de la cabecera HTML y de los canales RSS.
remove_action( 'wp_head', 'wp_generator' );
add_filter( 'the_generator', '__return_empty_string' );

// 2. Los estilos y scripts llevan "?ver=<versión de WordPress>". Se cambia por
//    un resumen: no revela la versión y sigue renovando la caché al actualizar.
function refuerzo_ocultar_version( $src ) {
	$version = get_bloginfo( 'version' );
	if ( $src && strpos( $src, 'ver=' . $version ) !== false ) {
		$src = add_query_arg( 'ver', substr( wp_hash( $version ), 0, 8 ), $src );
	}
	return $src;
}
add_filter( 'style_loader_src', 'refuerzo_ocultar_version', 9999 );
add_filter( 'script_loader_src', 'refuerzo_ocultar_version', 9999 );

// 3. Enumeración de usuarios, solo para visitantes sin sesión iniciada: los
//    editores necesitan la API REST de usuarios dentro del panel.
add_filter( 'rest_endpoints', function ( $rutas ) {
	if ( ! is_user_logged_in() ) {
		foreach ( array_keys( $rutas ) as $ruta ) {
			if ( strpos( $ruta, '/wp/v2/users' ) === 0 ) {
				unset( $rutas[ $ruta ] );
			}
		}
	}
	return $rutas;
} );
add_action( 'parse_request', function () {
	// /?author=1 redirige a /author/<usuario>/ y así revela el nombre
	if ( ! is_admin() && ! empty( $_GET['author'] ) ) {
		wp_die( 'Acceso no permitido.', 'Prohibido', array( 'response' => 403 ) );
	}
} );
add_filter( 'wp_sitemaps_add_provider', function ( $proveedor, $nombre ) {
	return 'users' === $nombre ? false : $proveedor;
}, 10, 2 );
add_filter( 'oembed_response_data', function ( $datos ) {
	unset( $datos['author_name'], $datos['author_url'] );
	return $datos;
} );

// 4. XML-RPC no se usa: tampoco se anuncia.
add_filter( 'xmlrpc_enabled', '__return_false' );
remove_action( 'wp_head', 'rsd_link' );
add_filter( 'wp_headers', function ( $cabeceras ) {
	unset( $cabeceras['X-Pingback'] );
	return $cabeceras;
} );
EOF

echo "==> [Seguridad] Nombres públicos de los usuarios"
# Por defecto, la dirección /author/<nombre>/ contiene el usuario con el que se
# inicia sesión. Se sustituye por "autor-<ID>", que no sirve para entrar.
alias_publico() {  # <usuario> <nombre visible>
  wp user update "$1" --user_nicename="autor-$(wp user get "$1" --field=ID)" \
    --display_name="$2" --nickname="$2" --skip-email
}
alias_publico "$WP_ADMIN_USER"       "$WP_ADMIN_NAME"
alias_publico "$WP_EDITOR_USER"      "$WP_EDITOR_NAME"
alias_publico "$WP_AUTHOR_USER"      "$WP_AUTHOR_NAME"
alias_publico "$WP_CONTRIBUTOR_USER" "$WP_CONTRIBUTOR_NAME"

echo "==> [Seguridad] Ficheros y extensiones innecesarios"
# ${WEB_ROOT:?} detiene el script si la variable estuviera vacía, para que rm
# no pueda actuar nunca sobre la raíz del sistema.
rm -f "${WEB_ROOT:?}"/{readme.html,license.txt,licencia.txt,wp-config-sample.php}
# Cada plugin o tema sin usar es código que podría tener fallos. Se conserva el
# tema oficial como reserva por si fallara el activo.
TEMA_RESERVA="$(wp eval 'echo WP_DEFAULT_THEME;')"
for tema in $(wp theme list --status=inactive --field=name); do
  [[ "$tema" == "$TEMA_RESERVA" ]] || wp theme delete "$tema"
done
for plugin in $(wp plugin list --status=inactive --field=name); do
  wp plugin delete "$plugin"
done

echo "==> [Seguridad] Límite de intentos de inicio de sesión"
LIMITE="limit-login-attempts-reloaded"
wp plugin is-installed "$LIMITE" || wp plugin install "$LIMITE"
wp plugin is-active "$LIMITE" || wp plugin activate "$LIMITE"
wp language plugin install "$LIMITE" "$WP_LOCALE" || true
wp language plugin update --all || true
wp option update limit_login_allowed_retries 4       # intentos permitidos
wp option update limit_login_lockout_duration 1200   # bloqueo de 20 minutos (en segundos)

echo "==> [Seguridad] Tareas programadas"
# wp-cron.php deja de ser público: las tareas las lanza el cron del sistema.
wp config set DISABLE_WP_CRON true --raw
apt-get install -y -q cron
cat > /etc/cron.d/wordpress <<EOF
*/5 * * * * www-data /usr/local/bin/wp --path=${WEB_ROOT} cron event run --due-now --quiet >/dev/null 2>&1
EOF

echo "==> [Seguridad] Reglas de Nginx"
cat > /etc/nginx/wordpress.d/seguridad.conf <<'EOF'
# Cabeceras de seguridad
add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;

# Ficheros que revelan versiones. Se bloquean además de borrarse porque
# WordPress los vuelve a crear al actualizarse.
location ~* ^/(readme\.html|license\.txt|licencia\.txt|wp-config-sample\.php)$ { return 404; }
location ~* ^/wp-content/.*/(readme|changelog|license)\.(txt|md|html)$ { return 404; }

# Puntos de entrada que no se usan desde fuera
location = /xmlrpc.php           { return 403; }
location = /wp-cron.php          { return 403; }
location = /wp-admin/install.php { return 403; }

# Nunca se ejecuta PHP dentro de la carpeta de subidas
location ~* ^/wp-content/uploads/.*\.php$ { return 403; }
EOF

# Los plugins recién instalados pueden traer otros permisos: se repasan
chown -R www-data:www-data "$WEB_ROOT"
find "$WEB_ROOT" -type d -exec chmod 755 {} +
find "$WEB_ROOT" -type f ! -name wp-config.php -exec chmod 644 {} +
chmod 640 "$WEB_ROOT/wp-config.php"

nginx -t
systemctl restart "php${PHP_VERSION}-fpm"
systemctl restart nginx
echo "==> [Seguridad] Refuerzo aplicado"
echo "==> Web:   https://localhost:${HTTPS_PORT}"
echo "==> Panel: https://localhost:${HTTPS_PORT}/wp-admin (credenciales en el fichero .env)"
