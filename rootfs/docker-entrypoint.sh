#! /bin/sh
#
# Docker entrypoint script to change UID/GID of Debian/Ubuntu Apache
#
set -eu

[ "${DEBUG:-}" = 'yes' ] && set -x

if [ ! -z "${IPS:-}" ]; then
  for i in $IPS; do
    ip addr add $i/32 dev lo
  done
fi

[ -n "${APACHE_GID:-}" ] && {
  groupmod --gid $APACHE_GID www-data
}

[ -n "${APACHE_UID:-}" ] && {
  usermod --uid $APACHE_UID www-data
}

if [ -x /usr/local/bin/exporter ]; then
  /usr/local/bin/exporter --phpfpm.scrape-uri "unix:///run/php/www-fpm.sock;/status" --phpfpm.scrape-uri "tcp://localhost:9001/status" &
fi

echo hash tls files
TLS_CERT="${TLS_CERT:-/etc/tls}"
TLS_HASH="${TLS_HASH:-/tmp/tls.hash}"
# cron hands its jobs a bare environment, so write the resolved paths into
# the cron.daily script right after its shebang. Only the unquoted lines
# written here are deleted first, which keeps this idempotent across
# restarts and leaves the script's own quoted defaults for a hand run.
CERT_CRON="${CERT_CRON:-/etc/cron.daily/cert_update}"
if [ -f "$CERT_CRON" ]; then
  /bin/sed -i -e '/^TLS_CERT=[^"]/d' -e '/^TLS_HASH=[^"]/d' "$CERT_CRON"
  /bin/sed -i -e "1a TLS_CERT=${TLS_CERT}\nTLS_HASH=${TLS_HASH}" "$CERT_CRON"
  if [ -e "${TLS_CERT}" ]; then
    # Build the snapshot beside the real file and rename it into place. A plain
    # redirect truncates the snapshot before mtree runs, and an empty snapshot
    # matches any directory, so every later check would pass and a renewal would
    # never reload apache again.
    if mtree -c -L -K size -K time -p "${TLS_CERT}" > "${TLS_HASH}.new"; then
      chmod go-rwx "${TLS_HASH}.new"
      mv -f "${TLS_HASH}.new" "${TLS_HASH}"
    else
      echo "warning: cannot snapshot ${TLS_CERT}, cert_update will retry" >&2
      rm -f "${TLS_HASH}.new"
    fi
  fi
else
  echo "warning: $CERT_CRON missing, the certificate check is not scheduled" >&2
fi

HORDE_CRON=/etc/cron.d/horde
printf '%s-59/5 * * * * root sleep %s; flock -n -o /run/horde-cron.lock setpriv --reuid=www-data --regid=www-data --init-groups sh -c '\''horde-crond; sleep 2; horde-alarms'\'' >/proc/1/fd/1 2>/proc/1/fd/2\n' \
  "$(shuf -i 0-4 -n 1)" "$(shuf -i 0-59 -n 1)" > "$HORDE_CRON"
chmod 0644 "$HORDE_CRON"

exec "$@"
