# horde-docker

Horde 6 groupware on Debian trixie with PHP 8.4. The image runs Apache, PHP-FPM, cron and imapproxy under s6. It installs these Horde apps from Packagist: horde, imp, ingo, kronolith, turba, nag, mnemo and content. ActiveSync support is included.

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
	ErrorLog /proc/self/fd/2
	CustomLog /proc/self/fd/1 combined
	SetEnvIfNoCase ^Authorization$ "(.+)" HTTP_AUTHORIZATION=$1
	ProxyPassMatch "^/Microsoft-Server-ActiveSync$" "fcgi://localhost:9001/usr/share/horde/web/horde/rpc.php" timeout=4000
	ProxyPassMatch "(?i)^/autodiscover/autodiscover\.xml$" "fcgi://localhost:9001/usr/share/horde/web/horde/rpc.php" timeout=4000
	<Directory /usr/share/horde/web>
		AllowOverride Limit FileInfo AuthConfig
		Require all granted
	</Directory>
	<FilesMatch "\.php$">
		SetHandler "proxy:unix:/run/php/www-fpm.sock|fcgi://localhost"
	</FilesMatch>
</VirtualHost>
```

The two `ProxyPassMatch` lines send ActiveSync and autodiscover requests to the `activesync` PHP-FPM pool. An ActiveSync Ping can stay open for 2700 seconds, Horde's default heartbeat limit, but the image sets Apache's `Timeout` to 300 seconds. `timeout=4000` raises the limit for these requests. `SetEnvIfNoCase` passes the `Authorization` header to PHP-FPM, because `ProxyPassMatch` requests skip the `.htaccess` that normally does it, and ActiveSync logins need that header.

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

- `MYSQL_PORT_3306_TCP_ADDR` and `MYSQL_PORT_3306_TCP_PORT` go into `conf.php` as the SQL host and port. When the address is set, the container also connects to that server as root with the password in `MYSQL_ENV_MYSQL_ROOT_PASSWORD`. If `DB_NAME` does not exist there, it creates it and runs `horde-db-migrate`.
- `MYSQL_ENV_MYSQL_ROOT_PASSWORD` sets the SQL user to root with this password, and writes `DB_NAME` and `DB_DRIVER` into `conf.php`.
- `DB_PROTOCOL` goes to the mysql client as `--protocol`.

## Services

s6 supervises apache2, php-fpm, cron and imapproxy. imapproxy starts only when `/etc/horde/imapproxy.conf` exists.

Cron runs `horde-crond` and then `horde-alarms` as www-data every five minutes. At each start the container writes `/etc/cron.d/horde` with a random minute offset of 0 to 4 and a random delay of up to 59 seconds, so pods started together do not run the jobs at the same moment. horde-alarms sends the alarm emails that are due. horde-crond does nothing by default. Horde 6 ships it with an empty task list, so it prints "Nothing to schedule; exiting." and exits.

Apache, PHP-FPM, the startup scripts and the two Horde jobs log to the container's stdout and stderr, and nothing in the image writes a log file. Cron's own messages, imapproxy and Horde's default log driver go only to syslog. The image runs no syslog daemon, so those messages are lost.

A Prometheus exporter for Apache and PHP-FPM listens on port 9117. It reads Apache's status from `http://localhost/server-status`. The image ships `sites-available/localhost.conf` for that, but does not enable it.

PHP-FPM has two pools. `www` listens on `/run/php/www-fpm.sock`. `activesync` listens on TCP port 9001, accepts connections only from 127.0.0.1 and ::1, and lets a request run for 4000 seconds, for ActiveSync's long-held connections.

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

After copying Horde from `pear-cache`, the build applies every `patches/*.patch` to it with `patch -p1 --fuzz=0`. A patch that no longer applies to a newer Horde release stops the build. `hide-connected-accounts.patch` shows the Connected Accounts menu entry only when `$conf['oauth_login']['enabled']` is set. `autodiscover-full-response.patch` adds the [MS-OXDSCLI] user, account and IMAP/POP3/SMTP elements that Horde's Outlook autodiscover response left out, and sends errors in the ErrorCode form that spec defines. It adds no config keys, and an Outlook request gets error 601 when `$conf['activesync']['outlookdiscovery']` is off or names no mail host.

The build applies every `patches/pear/*.patch` the same way to the PEAR directory, right after it copies the PEAR packages there. These patches port PEAR Date 1.4.7 and Date_Holidays 0.21.8, which have no PHP 8 releases, to PHP 8.4.

The `DEBPROXY` build argument sends apt through debproxy. When it is set, every stage that runs apt replaces the base image's Debian sources with `http://debproxy.patrickdk.com/$DEBPROXY/debian`. The Makefile passes `DEBPROXY=live` to every build, `make harvest` included. `make DEBPROXY=` uses Debian's own servers, and so does a plain `docker build`.

## Changes from the Horde 5 image

- Debian trixie with PHP 8.4 replaces Ubuntu with PHP 7.4.
- The document root moved from `/usr/share/horde` to `/usr/share/horde/web`, and Horde moved from `/` to `/horde/`.
- gollem, passwd and SyncML are gone.
- The imap and geoip PHP extensions are gone. Horde 6 does not use imap, and it reads GeoIP.dat with its own code.
- horde_lz4 does not build on PHP 8. Horde uses lzf instead.
- Text_Figlet, XML_SVG and File_Find have no PHP 8 versions, so the figlet form field and the SVG image driver do not work. Date_Holidays has no PHP 8 version either. The image patches it and PEAR Date for PHP 8.4, and Kronolith's holiday calendars still work.
