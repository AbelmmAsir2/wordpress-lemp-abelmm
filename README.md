# Tienda Abel Martín: WordPress sobre una pila LEMP con Vagrant

- **Autor:** Abel Martín Marchena
- **Curso:** 2.º ASIR, IES Albarregas
- **Repositorio:** <https://github.com/AbelmmAsir2/wordpress-lemp-abelmm>

![Portada del sitio](capturas/01-portada.png)

## Índice

1. [Introducción](#1-introducción)
2. [Infraestructura](#2-infraestructura)
3. [Puesta en marcha](#3-puesta-en-marcha)
4. [Explicación paso a paso](#4-explicación-paso-a-paso)
   - [4.1. Variables: el fichero .env](#41-variables-el-fichero-env)
   - [4.2. Vagrantfile](#42-vagrantfile)
   - [4.3. Pila LEMP: provision/lemp.sh](#43-pila-lemp-provisionlempsh)
   - [4.4. WordPress: provision/wordpress.sh](#44-wordpress-provisionwordpresssh)
   - [4.5. HTTPS: provision/https.sh](#45-https-provisionhttpssh)
   - [4.6. Refuerzo: provision/seguridad.sh](#46-refuerzo-provisionseguridadsh)
   - [4.7. Auditoría: provision/auditoria.sh](#47-auditoría-provisionauditoriash)
5. [Comprobaciones](#5-comprobaciones)
6. [Informe de auditoría con WPScan](#6-informe-de-auditoría-con-wpscan)
7. [Problemas encontrados y soluciones](#7-problemas-encontrados-y-soluciones)
8. [Bibliografía](#8-bibliografía)

---

## 1. Introducción

En esta práctica he montado «Tienda Abel Martín», la web de una tienda de informática hecha con WordPress. Funciona en una sola máquina virtual con una pila LEMP: Linux, Nginx, MariaDB y PHP-FPM. Todo es automático: solo hay que clonar el repositorio y ejecutar `vagrant up`.

Además de instalar WordPress, el despliegue:

- pone la web en HTTPS y HTTP/2 con un certificado autofirmado;
- mejora la seguridad de WordPress, PHP y Nginx;
- analiza la web con WPScan antes y después de esas mejoras, para ver la diferencia.

## 2. Infraestructura

```text
  ANFITRIÓN                              MÁQUINA VIRTUAL lempAbelMartin (Debian 12)
 ┌────────────────────────┐             ┌───────────────────────────────────────────
 │ http://localhost:8080  │──────────── │ :80   Nginx ── 301 ──▶ https://...:8443  |
 │                        │             │                                           │
 │ https://localhost:8443 │──────────── │ :443  Nginx (TLS + HTTP/2)                │
 └────────────────────────┘             │          │ socket Unix                    │
                                        │          ▼                                │
                                        │       PHP-FPM 8.2 ── WordPress            │
                                        │          │ socket local                   │
                                        │          ▼                                │
                                        │       MariaDB (127.0.0.1:3306)            │
                                        └───────────────────────────────────────────┘
```

| Elemento | Valor |
|---|---|
| Box | `debian/bookworm64` |
| Proveedor | VirtualBox |
| Nombre y hostname | `lempAbelMartin` |
| Recursos | 2 CPU y 2048 MB de memoria |
| Puertos | 8080 → 80 (HTTP) y 8443 → 443 (HTTPS) |

Versiones instaladas el 12 de diciembre de 2026:

| Componente | Versión |
|---|---|
| Nginx | 1.22.1 |
| PHP-FPM | 8.2.36 |
| MariaDB | 10.11.19 |
| WordPress | 7.2 |
| WP-CLI | 3.0.1 |
| WPScan | 3.8.28 |

Estructura del repositorio:

```text
wordpress-lemp-abelmm/
├── Vagrantfile              Definición de la máquina
├── .env.example             Plantilla de variables, sin contraseñas reales
├── provision/
│   ├── lemp.sh              Nginx, PHP-FPM y MariaDB
│   ├── wordpress.sh         WordPress con WP-CLI
│   ├── https.sh             Certificado, HTTP/2 y redirección
│   ├── seguridad.sh         Refuerzo de la instalación
│   └── auditoria.sh         Auditoría con WPScan
├── auditoria/               Informes de WPScan, antes y después
├── capturas/                Imágenes de este documento
└── recursos/                Imagen de más de 2 MB para probar la subida
```

## 3. Puesta en marcha

Hace falta tener VirtualBox, Vagrant, conexión a Internet y los puertos 8080 y 8443 libres.

```bash
git clone https://github.com/AbelmmAsir2/wordpress-lemp-abelmm.git
cd wordpress-lemp-abelmm
vagrant up
```

Tarda unos siete minutos, sin contar la descarga de la box. Al terminar:

- la web está en <https://localhost:8443>, y <http://localhost:8080> redirige a ella;
- el panel de administración está en <https://localhost:8443/wp-admin>;
- los usuarios y sus contraseñas están en el fichero `.env`, que se crea automáticamente.

El navegador muestra un aviso porque el certificado es autofirmado. Es normal: hay que pulsar *Configuración avanzada* y continuar.

| Orden | Para qué sirve |
|---|---|
| `vagrant status` | Consultar el estado de la máquina |
| `vagrant ssh` | Entrar en la máquina |
| `vagrant provision` | Repetir la configuración sin perder el contenido |
| `vagrant destroy` | Eliminar la máquina |

## 4. Explicación paso a paso

Vagrant ejecuta los scripts en este orden:

```text
lemp.sh → wordpress.sh → https.sh → auditoria.sh antes → seguridad.sh → auditoria.sh despues
```

Los scripts de instalación empiezan con `set -euo pipefail`, que los detiene si hay un error. Se pueden ejecutar varias veces, porque antes de crear algo comprueban si ya existe.

### 4.1. Variables: el fichero .env

Los usuarios, sus nombres visibles, las contraseñas, el título del sitio y los puertos están en un solo fichero, `.env`. No se sube al repositorio porque está en `.gitignore`. En su lugar se sube `.env.example`, donde todas las contraseñas son `CAMBIAME`.

El problema es que al clonar no hay `.env`, y `vagrant up` tiene que funcionar sin hacer nada a mano. Por eso el Vagrantfile lo crea solo, con una contraseña aleatoria distinta para cada usuario:

```ruby
unless File.exist?(ENV_FILE)
  contenido = File.read(ENV_EXAMPLE, encoding: "UTF-8")
                  .gsub('"CAMBIAME"') { "\"#{SecureRandom.alphanumeric(20)}\"" }
  File.binwrite(ENV_FILE, contenido)
end
```

Para usar otros valores, se copia `.env.example` como `.env` y se edita antes del primer `vagrant up`.

### 4.2. Vagrantfile

Define la máquina, los puertos y el orden de los scripts. Lo más importante es:

- **Puertos solo locales.** Con `host_ip: "127.0.0.1"`, la web solo se puede abrir desde el propio equipo.
- **Sin carpeta compartida.** Vagrant copia los scripts por SSH, así que no hacen falta las *Guest Additions* ni `rsync`.
- **Variables protegidas.** El `.env` se copia en la máquina como `/root/lemp.env` con permisos 600, para que solo lo lea `root`.

### 4.3. Pila LEMP: provision/lemp.sh

**Paquetes.** Se instalan Nginx, MariaDB, PHP-FPM y las extensiones de PHP que usa WordPress: `mysql`, `curl`, `gd`, `imagick`, `intl`, `mbstring`, `xml` y `zip`.

**PHP.** Se pueden subir ficheros de hasta 64 MB. `post_max_size` es un poco mayor porque incluye el fichero y el resto del formulario:

```ini
upload_max_filesize = 64M
post_max_size = 72M
memory_limit = 256M
```

Nginx tiene su propio límite, `client_max_body_size`, que también se pone en 72 MB. Si no, rechazaría los ficheros grandes con un error 413.

**MariaDB.** Solo acepta conexiones locales, y el usuario de WordPress solo tiene permisos en su base de datos:

```sql
CREATE DATABASE IF NOT EXISTS `wordpress` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'wp_usuario'@'localhost' IDENTIFIED BY '...';
GRANT ALL PRIVILEGES ON `wordpress`.* TO 'wp_usuario'@'localhost';
```

**Nginx.** Las reglas de WordPress están en `snippets/wordpress.conf`. La más importante hace que funcionen los enlaces permanentes: si la dirección no es un fichero, se encarga `index.php`.

```nginx
location / {
    try_files $uri $uri/ /index.php?$args;
}
```

Los ficheros PHP los procesa PHP-FPM, conectado por un socket Unix.

### 4.4. WordPress: provision/wordpress.sh

1. **WP-CLI.** Se descarga, se comprueba con su suma SHA-512 y se instala en `/usr/local/bin/wp`. Se ejecuta siempre como `www-data`, nunca como `root`.
2. **Instalación.** `wp core download`, `wp config create` y `wp core install` hacen lo mismo que el asistente del navegador. Si el administrador se llama `admin`, el script se para.
3. **Idioma y ajustes.** Se instala el español, se pone la zona horaria `Europe/Madrid` y los enlaces usan el nombre de la entrada (`/%postname%/`).
4. **Tema.** Se instala y activa Astra en lugar del tema por defecto.
5. **Plugins.** Simple History guarda la actividad del sitio y Easy Table of Contents crea el índice de las entradas. Después, el refuerzo añade Limit Login Attempts Reloaded.
6. **Usuarios.** Se crean los cuatro de la tabla siguiente.
7. **Contenido.** Se publican una página («Sobre la tienda») y dos entradas.
8. **Permisos.** Todo pertenece a `www-data`, con 755 en las carpetas, 644 en los ficheros y 640 en `wp-config.php`, que contiene la contraseña de la base de datos.

| Usuario | Rol | Qué puede hacer |
|---|---|---|
| `abel_martin` | Administrador | Gestionar todo el sitio |
| `laura_tienda` | Editor | Publicar y editar las entradas de cualquiera |
| `diego_taller` | Autor | Publicar y editar solo sus entradas |
| `marta_practicas` | Colaborador | Escribir entradas, pero no publicarlas |

![Usuarios del sitio](capturas/05-usuarios.png)

Las entradas usan el plugin de índice de contenidos:

![Entrada con índice de contenidos](capturas/02-entrada.png)

### 4.5. HTTPS: provision/https.sh

**Certificado.** Se crea con OpenSSL. Hay que incluir el nombre alternativo (SAN), porque los navegadores actuales miran ese campo y no el CN:

```bash
openssl req -x509 -newkey rsa:2048 -sha256 -days 365 -nodes \
  -keyout "$KEY" -out "$CERT" \
  -subj "/C=ES/ST=Badajoz/L=Merida/O=IES Albarregas/OU=ASIR - Abel Martin/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" ...
```

**Redirección.** El servidor del puerto 80 solo redirige:

```nginx
return 301 https://localhost:8443$request_uri;
```

La redirección normal, `https://$host$request_uri`, no sirve aquí porque llevaría al puerto 443 de mi equipo. El navegador está fuera de la máquina virtual y tiene que usar el 8443.

**HTTP/2.** Se activa con el parámetro `http2` de la directiva `listen`:

```nginx
listen 443 ssl http2 default_server;
listen 127.0.0.1:8443 ssl http2;
```

La segunda línea hace falta porque WordPress y WPScan usan la dirección `https://localhost:8443` desde dentro de la máquina. Ahí no hay mapeo de puertos, así que Nginx también escucha en el 8443, pero solo en local.

**WordPress.** Se cambian las opciones `home` y `siteurl`, se reemplazan con `wp search-replace` las direcciones HTTP de la base de datos y se activa `FORCE_SSL_ADMIN`. Así no hay contenido mixto.

![Ajustes generales con las direcciones HTTPS](capturas/04-ajustes.png)

### 4.6. Refuerzo: provision/seguridad.sh

| Medida | Cómo se aplica |
|---|---|
| Prohibir la edición de temas y plugins | `DISALLOW_FILE_EDIT` en `wp-config.php` |
| Ocultar la versión de Nginx y de PHP | `server_tokens off` y `expose_php = Off` |
| Ocultar la versión de WordPress | Plugin de uso obligatorio `refuerzo.php` |
| Eliminar ficheros informativos | Se borran `readme.html`, `license.txt`, `licencia.txt` y `wp-config-sample.php`, y Nginx responde 404 |
| Limitar los inicios de sesión | Limit Login Attempts Reloaded: 4 intentos y 20 minutos de bloqueo |
| Evitar la enumeración de usuarios | API REST, mapa del sitio y `?author=N` cerrados para visitantes; alias públicos (`autor-1`, `autor-2`...) distintos del usuario real |
| Bloquear XML-RPC | Nginx responde 403 |
| Cerrar `wp-cron.php` | Nginx responde 403; las tareas las lanza cada 5 minutos el cron del sistema |
| Reducir código sin usar | Se eliminan los plugins inactivos y los temas antiguos |
| Impedir PHP en la carpeta de subidas | Nginx responde 403 |
| Cabeceras de seguridad | `X-Content-Type-Options`, `X-Frame-Options` y `Referrer-Policy` |

Por qué lo he hecho así:

- **Borrar y también bloquear.** WordPress vuelve a crear `readme.html` y `license.txt` al actualizarse, así que no basta con borrarlos.
- **Plugin en lugar de fail2ban.** Por la red NAT de VirtualBox, todas las visitas llegan con la misma dirección. Un bloqueo de fail2ban dejaría a todos sin web; el plugin solo bloquea el inicio de sesión.
- **Sin HSTS.** Obligaría al navegador a usar HTTPS en todo `localhost` y fallarían otros proyectos locales que usen HTTP. En un servidor real sí habría que activarlo.
- **Un tema de reserva.** Se deja el tema oficial más reciente por si falla Astra.

### 4.7. Auditoría: provision/auditoria.sh

Instala WPScan como gema de Ruby y guarda el resultado en `/var/log/wpscan/`. Recibe un parámetro, `antes` o `despues`:

```bash
wpscan --url https://localhost:8443/ --disable-tls-checks --no-banner --clear-cache \
       --enumerate p,t,cb,dbe,u1-10 --plugins-detection mixed \
       --format cli-no-colour --output "$INFORME"
```

Busca plugins (`p`), temas (`t`), copias de la configuración (`cb`), copias de la base de datos (`dbe`) y los diez primeros usuarios (`u1-10`). Si la auditoría falla, sale un aviso y el despliegue sigue.

## 5. Comprobaciones

### Servicios y puertos

```console
$ systemctl is-active nginx php8.2-fpm mariadb
active
active
active

$ ss -tln
State  Recv-Q Send-Q Local Address:Port Peer Address:Port
LISTEN 0      511        127.0.0.1:8443      0.0.0.0:*
LISTEN 0      80         127.0.0.1:3306      0.0.0.0:*
LISTEN 0      511          0.0.0.0:443       0.0.0.0:*
LISTEN 0      511          0.0.0.0:80        0.0.0.0:*
LISTEN 0      128          0.0.0.0:22        0.0.0.0:*
LISTEN 0      128             [::]:22           [::]:*
```

MariaDB (puerto 3306) solo escucha en `127.0.0.1`.

### Redirección, HTTP/2 y certificado

```console
$ curl -sI http://localhost/sobre-la-tienda/
HTTP/1.1 301 Moved Permanently
Server: nginx
Location: https://localhost:8443/sobre-la-tienda/

$ curl -skI https://localhost:8443 | head -2
HTTP/2 200
server: nginx

$ sudo openssl x509 -in /etc/ssl/certs/wordpress-localhost.crt -noout -subject -dates -ext subjectAltName
subject=C = ES, ST = Badajoz, L = Merida, O = IES Albarregas, OU = ASIR - Abel Martin, CN = localhost
notBefore=Dec 12 12:30:31 2026 GMT
notAfter=Dec 12 12:30:31 2027 GMT
X509v3 Subject Alternative Name:
    DNS:localhost, IP Address:127.0.0.1
```

En Chrome, la página y todos sus recursos cargan con `h2`. Tampoco hay ninguna petición por HTTP en la portada ni en el panel.

### Permisos

```console
$ stat -c "%a %U:%G %n" . wp-content index.php wp-config.php
755 www-data:www-data .
755 www-data:www-data wp-content
644 www-data:www-data index.php
640 www-data:www-data wp-config.php
```

### Plugins

```console
$ sudo -u www-data wp plugin list --fields=name,status,version
name                            status     version
easy-table-of-contents          active     2.0.91
limit-login-attempts-reloaded   active     3.4.13
simple-history                  active     5.38.0
refuerzo                        must-use
```

![Plugins instalados](capturas/06-plugins.png)

### El colaborador no puede publicar

En lugar de *Publicar*, le sale *Enviar para revisión*:

![Editor del colaborador](capturas/09-colaborador.png)

La entrada se queda pendiente hasta que la apruebe un editor o un administrador:

![Entrada pendiente de revisión](capturas/11-pendiente-revision.png)

### El editor de ficheros no aparece

En el menú *Apariencia* ya no está el *Editor de archivos de temas*. Si se escribe su dirección a mano, WordPress da un error 403.

![Menú Apariencia sin el editor de ficheros](capturas/07-editor-oculto.png)

### readme.html no está disponible

Además, el error ya no muestra la versión de Nginx:

![Error 404 al pedir readme.html](capturas/08-readme-404.png)

### Límite de intentos de inicio de sesión

Al cuarto intento fallido, el acceso se bloquea durante 20 minutos:

![Acceso bloqueado](capturas/12-bloqueo-intentos.png)

Para quitar el bloqueo antes de tiempo:

```bash
vagrant ssh -c "sudo -u www-data wp --path=/var/www/wordpress option delete limit_login_lockouts"
```

### Subida de una imagen de más de 2 MB

He subido `recursos/imagen-prueba.jpg`. Con el límite por defecto de PHP, que es de 2 MB, no se habría podido.

![Imagen de más de 2 MB subida](capturas/10-subida-imagen.png)

## 6. Informe de auditoría con WPScan

**Qué se ha analizado.** La web `https://localhost:8443`, con WPScan 3.8.28, desde la propia máquina y el 12 de diciembre de 2026. El primer análisis se hace justo después de instalar WordPress y el segundo, después del refuerzo. Los informes completos son:

- [`auditoria/wpscan-antes.txt`](auditoria/wpscan-antes.txt)
- [`auditoria/wpscan-despues.txt`](auditoria/wpscan-despues.txt)

| Hallazgo | Riesgo | Medida aplicada | Resultado después |
|---|---|---|---|
| Versión de Nginx visible (`nginx/1.22.1`) | Bajo: permite buscar fallos conocidos de esa versión | `server_tokens off` | Corregido: solo aparece `nginx` |
| Versión de WordPress visible (7.2) en el canal RSS | Medio: facilita elegir un ataque concreto | Se elimina de la cabecera, del RSS y de los enlaces a estilos y scripts | Corregido: «The WordPress version could not be detected» |
| `readme.html` accesible | Bajo: confirma que el sitio usa WordPress | Se borra y Nginx responde 404 | Corregido: no se detecta |
| XML-RPC activado | Alto: permite probar muchas contraseñas en una sola petición y participar en ataques de denegación de servicio | Nginx responde 403 | Corregido: no se detecta |
| `wp-cron.php` accesible desde fuera | Medio: se puede llamar repetidamente para agotar recursos | Nginx responde 403 y se usa el cron del sistema | Corregido: no se detecta |
| Cuatro usuarios enumerados, incluido el administrador (`abel_martin`) | Alto: el atacante ya tiene la mitad de las credenciales | Se cierran la API REST, el mapa del sitio y `?author=N`, y se usan alias públicos | Casi corregido: solo se ven los alias `autor-2` y `autor-3` y un nombre visible, que no sirven para iniciar sesión |
| Akismet instalado sin usar | Bajo: código innecesario | Se elimina | Corregido: no se detecta |
| Tres temas sin usar (Twenty Twenty-Three, Twenty Twenty-Four y Twenty Twenty-Five) | Bajo: código innecesario | Se eliminan | Corregido: no se detectan |
| Versión de los plugins visible en sus `readme.txt` | Bajo: permite buscar fallos de esa versión | Nginx responde 404 a esos ficheros | Parcial: se oculta la de Simple History; la de Easy Table of Contents aún se deduce de sus enlaces |
| Tema Astra y su versión identificados | Bajo: el nombre y la versión están en `style.css`, que es público | Mantener el tema actualizado | Se mantiene: riesgo aceptado |
| `robots.txt` accesible | Informativo: es un fichero público por diseño | Ninguna | Se mantiene |
| Carpeta `mu-plugins` detectada | Informativo: aparece por el plugin de refuerzo | Ninguna: no revela su contenido | Nuevo: riesgo aceptado |

En ninguno de los dos análisis aparecieron copias de `wp-config.php` ni de la base de datos.

WPScan no comprueba todas las medidas. Estas dos las he probado aparte, como se ve en el apartado 5:

| Riesgo | Medida aplicada | Comprobación |
|---|---|---|
| Alto: con una cuenta de administrador robada se podría ejecutar código desde el editor de ficheros | `DISALLOW_FILE_EDIT` | El menú no aparece y la dirección devuelve 403 |
| Alto: adivinar contraseñas probando muchas seguidas | Límite de 4 intentos | Bloqueo de 20 minutos al cuarto fallo |

**Limitaciones.** No he usado clave de la API de WPScan, así que no se ha consultado su lista de vulnerabilidades. Por tanto, los informes no aseguran que los plugins no tengan fallos conocidos. WPScan sí indica que WordPress y el tema estaban actualizados. Para añadir esa consulta basta con poner una clave gratuita en `WPSCAN_API_TOKEN`, en el `.env`, antes de desplegar.

**Conclusión.** Se han corregido todos los hallazgos de riesgo medio y alto. Los que quedan son informativos o de riesgo bajo. Ocultar las versiones ayuda, pero lo más importante sigue siendo tener todo actualizado.

## 7. Problemas encontrados y soluciones

**1. WordPress no se descargaba en español.** `wp core download --locale=es_ES` daba el error «The requested locale (es_ES) was not found». La versión 7.2 había salido cuatro días antes y todavía no tenía edición en español, aunque sí la traducción. *Solución:* instalar la edición internacional y añadir después el idioma con `wp language core install`.

**2. El segundo análisis no mostraba los cambios.** WPScan seguía viendo `readme.html` aunque ya estaba borrado, porque usaba las respuestas guardadas del primer análisis. *Solución:* añadir la opción `--clear-cache`.

**3. Una orden funcionaba a mano, pero no con `vagrant up`.** `wp option patch`, que traduce el título del índice, lee la entrada estándar, y Vagrant la está usando durante el despliegue. *Solución:* usar la función del propio plugin con `wp eval`.

**4. Al clonar no hay `.env`.** No se puede subir, pero hace falta para desplegar. *Solución:* el Vagrantfile lo crea con contraseñas aleatorias, como se explica en el apartado 4.1.

**5. El icono de la web daba un error 404.** WordPress crea `/favicon.ico` cuando no existe, pero la regla de Nginx para ficheros estáticos respondía antes. *Solución:* quitar `.ico` de esa regla.

**6. *Salud del sitio* muestra un aviso de *loopback*.** WordPress hace esa prueba llamando a `wp-cron.php`, que está bloqueado a propósito. *Solución:* no hay que corregir nada, porque las tareas programadas las ejecuta el cron del sistema.

## 8. Bibliografía

**Material indicado en el enunciado (IES Albarregas)**

- [Pila LEMP](https://informatica.iesalbarregas.com/mod/resource/view.php?id=14437)
- [Vagrant](https://informatica.iesalbarregas.com/mod/resource/view.php?id=13493)

**Software y recursos utilizados**

- [WP-CLI: ejecutable y suma de verificación](https://github.com/wp-cli/builds)
- [Tema Astra](https://wordpress.org/themes/astra/)
- [Plugin Limit Login Attempts Reloaded](https://wordpress.org/plugins/limit-login-attempts-reloaded/)
- [WPScan](https://github.com/wpscanteam/wpscan)

**Uso de inteligencia artificial**

- Gemini, 11 de diciembre de 2026: resolución de errores mencionados, creación de diagrama visual de la infraestrucura para el readme
