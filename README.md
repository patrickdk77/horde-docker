# horde-docker

Horde 6 groupware on Debian trixie with PHP 8.4. The image runs Apache, PHP-FPM, cron and imapproxy under s6. It installs these Horde apps from Packagist: horde, imp, ingo, kronolith, turba, nag, mnemo, content and timeobjects. ActiveSync support is included.

Apache, mod_zstd and tzdata-icu come from the Debian repository at http://patrickdk.com/debian. The other system packages are stock Debian.

## Running

The image does not enable a Horde site on its own. Put your Apache vhost and your Horde config in one directory and mount it read-only at `/etc/.horde`:

```
config/
  apache2/horde.conf
  horde/conf.php
  imp/backends.local.php
```

```
docker run -d --name horde \
  -v /path/to/config:/etc/.horde:ro \
  -p 80:80 -p 443:443 \
  docker.patrickdk.com/horde-docker
```

At every start the container copies `/etc/.horde` into `/etc/horde`, and copies the files in `/etc/.horde/apache2` into Apache's `sites-enabled`. Horde reads its config from `/etc/horde/<app>/`. Mounting `/etc/horde` directly also works, but it hides the registry snippets the image ships in `/etc/horde/horde/registry.d`, which tell Horde where each app lives.

`/etc/.horde` can be a Kubernetes ConfigMap. Its keys cannot contain a slash, so give each file a flat key and map it back to its path with `items`, for example key `horde_conf.php` to path `horde/conf.php`. The startup copy follows the symlinks that Kubernetes puts in a ConfigMap volume.

A vhost that works with this image:

```
<VirtualHost *:80>
	DocumentRoot /usr/share/horde/web
	RedirectMatch ^/$ /horde/
	DirectoryIndex index.php
	Alias /Microsoft-Server-ActiveSync /usr/share/horde/web/horde/rpc.php
	<Directory /usr/share/horde/web>
		AllowOverride Limit FileInfo AuthConfig
		Require all granted
	</Directory>
	<FilesMatch "\.php$">
		SetHandler "proxy:unix:/run/php/www-fpm.sock|fcgi://localhost"
	</FilesMatch>
</VirtualHost>
```

Autodiscover works the same way. Add an `Alias` for each autodiscover path pointing at `rpc.php`.

Horde 6 refuses to start until `$conf['secret_key']` is set in `horde/conf.php`.

If `/etc/horde/horde/conf.php` does not exist, the container creates it from `conf.php.dist` with these SQL settings: user horde, password horde, database horde, through the socket `/var/run/mysqld/mysqld.sock`.

IMP's PGP and S/MIME settings need `/usr/bin/gpg` and `/usr/bin/openssl`.

## Layout

- `/usr/share/horde` is the Composer project. The code lives in `vendor/`.
- `/usr/share/horde/web` is the document root. Each app has its own path: `/horde/`, `/imp/`, `/ingo/`, `/kronolith/`, `/turba/`, `/nag/`, `/mnemo/`.
- `/usr/share/horde/web/horde/rpc.php` handles ActiveSync, autodiscover and Horde's other RPC endpoints.
- `/etc/horde/<app>/` holds the config. `/usr/share/horde/var/config` links to it.
- `/var/cache/horde/static` is Horde's cache for generated JavaScript and CSS. www-data owns it.
- The Horde command line tools, such as `horde-db-migrate`, `horde-crond` and `hordectl`, are on the PATH.
- `/etc/horde/clean-activesync.php` prints a delete command for every ActiveSync device that has not synced since June 2022. Run it from `/etc/horde`. `php clean-activesync.php delete <device id> <user>` removes that device's sync state.

## Environment variables

| Variable | Effect |
|---|---|
| `DEBUG` | `yes` traces the startup scripts. |
| `IPS` | Space-separated addresses to add to `lo` as /32. |
| `APACHE_UID`, `APACHE_GID` | New uid and gid for www-data. |
| `TLS_CERT` | Directory with the TLS certificate files. Default `/etc/tls`. A daily cron job reloads Apache when the files change. |
| `TLS_HASH` | Where the snapshot of `TLS_CERT` is kept. Default `/tmp/tls.hash`. |

The startup script also reads the variables that the old `docker run --link` feature set for a MySQL container. None of them have defaults.

- `MYSQL_PORT_3306_TCP_ADDR` and `MYSQL_PORT_3306_TCP_PORT` go into `conf.php` as the SQL host and port.
- `MYSQL_ENV_MYSQL_ROOT_PASSWORD` sets the SQL user to root with this password, and writes `DB_NAME` and `DB_DRIVER` into `conf.php`. When the address is set too, the container creates `DB_NAME` if it is missing and runs `horde-db-migrate`.
- `DB_PROTOCOL` goes to the mysql client as `--protocol`.

## Services

s6 supervises apache2, php-fpm, cron and imapproxy. imapproxy starts only when `/etc/horde/imapproxy.conf` exists. The container also runs `horde-crond` and `horde-alarms` about every five minutes.

A Prometheus exporter for Apache and PHP-FPM listens on port 9117. It reads Apache's status from `http://localhost/server-status`. The image ships `sites-available/localhost.conf` for that, but does not enable it.

PHP-FPM has two pools. `www` listens on `/run/php/www-fpm.sock`. `activesync` listens on TCP port 9001 and lets a request run for 4000 seconds, for ActiveSync's long-held connections.

OPcache does not check file timestamps. After you change a PHP config file, restart PHP-FPM:

```
s6-svc -r /etc/service/php-fpm
```

Horde gzips its pages itself while `$conf['compress_pages']` is true, and then Apache cannot use zstd or brotli. Set it to false and Apache picks zstd, brotli or gzip from the client's Accept-Encoding.

## Building

The build reads Horde, the PEAR packages and the PECL source from `pear-cache/`. It downloads nothing but Debian packages. Fill `pear-cache` first:

```
make harvest
```

`Dockerfile.harvest` installs the apps listed in `horde/composer.json` with Composer, installs the PEAR packages, fetches the LZF extension source and writes it all to `pear-cache`. It reuses what is already there, so later runs download only new versions.

Then build. `make` runs a multi-arch buildx build and pushes it to the registry in `deploy.env`. For a local build:

```
docker build .
```

The `DEBPROXY` build argument sends apt through debproxy. When it is set, every stage that runs apt replaces the base image's Debian sources with `http://debproxy.patrickdk.com/$DEBPROXY/debian`. The Makefile passes `DEBPROXY=live` to every build, `make harvest` included. `make DEBPROXY=` uses Debian's own servers, and so does a plain `docker build`.

## Changes from the Horde 5 image

- Debian trixie with PHP 8.4 replaces Ubuntu with PHP 7.4.
- The document root moved from `/usr/share/horde` to `/usr/share/horde/web`, and Horde moved from `/` to `/horde/`.
- gollem, passwd and SyncML are gone.
- The imap and geoip PHP extensions are gone. Horde 6 does not use imap, and it reads GeoIP.dat with its own code.
- horde_lz4 does not build on PHP 8. Horde uses lzf instead.
- Date_Holidays, Text_Figlet, XML_SVG and File_Find have no PHP 8 versions. Kronolith has no holiday calendars, and the figlet form field and the SVG image driver do not work.
