ARG DEBPROXY
ARG BASE_IMAGE=debian:trixie-slim
ARG PHP_VERSION=8.4


FROM $BASE_IMAGE AS pecl
ARG PHP_VERSION
ARG TARGETPLATFORM TARGETOS TARGETARCH TARGETVARIANT DEBPROXY

RUN \
 --mount=type=cache,id=apt-cache-$TARGETARCH$TARGETVARIANT,sharing=locked,target=/var/cache/apt \
 --mount=type=cache,id=apt-lib-$TARGETARCH$TARGETVARIANT,sharing=locked,target=/var/lib/apt \
 --mount=type=bind,source="pear-cache",target=/pear-cache \
 set -e \
 && export LC_ALL=C \
 && export DEBIAN_FRONTEND=noninteractive \
 && . /etc/os-release \
 && if [ -n "$DEBPROXY" ]; then \
      rm -f /etc/apt/sources.list /etc/apt/sources.list.d/* \
      && /usr/lib/apt/apt-helper download-file "http://debproxy.patrickdk.com/keys/debproxy.asc" "/usr/share/keyrings/debproxy.asc" \
      && printf 'Types: deb\nURIs: http://debproxy.patrickdk.com/'${DEBPROXY}'/debian\nSuites: '${VERSION_CODENAME}'\n\
Components: main\nSigned-By: /usr/share/keyrings/debproxy.asc\n\
' > /etc/apt/sources.list.d/debproxy.sources; \
    fi \
 && apt-get update \
 && apt-get install -y --no-install-recommends php${PHP_VERSION}-dev gcc make libc6-dev \
 && mkdir -p /build /out \
 && for t in /pear-cache/pecl/*.tgz; do tar xzf "$t" -C /build; done \
 && for d in /build/*/; do \
      cd "$d" && phpize && ./configure && make && cp -a modules/*.so /out/ || exit 1; \
    done \
 && ls -la /out


FROM $BASE_IMAGE
ARG PHP_VERSION
ARG TARGETPLATFORM TARGETOS TARGETARCH TARGETVARIANT DEBPROXY
ENV HOME=/root


RUN \
 --mount=type=cache,id=apt-cache-$TARGETARCH$TARGETVARIANT,sharing=locked,target=/var/cache/apt \
 --mount=type=cache,id=apt-lib-$TARGETARCH$TARGETVARIANT,sharing=locked,target=/var/lib/apt \
 set -e \
 && export LC_ALL=C \
 && export DEBIAN_FRONTEND=noninteractive \
 && export INITRD=no \
 && printf 'path-exclude=/usr/share/man/*\n\
path-exclude=/usr/share/locale/*/LC_MESSAGES/*.mo\n\
path-exclude=/usr/share/doc/*\n\
path-include=/usr/share/doc/*/copyright\n\
' > /etc/dpkg/dpkg.cfg.d/excludes \
 && . /etc/os-release \
 && if [ -n "$DEBPROXY" ]; then \
      rm -f /etc/apt/sources.list /etc/apt/sources.list.d/* \
      && /usr/lib/apt/apt-helper download-file "http://debproxy.patrickdk.com/keys/debproxy.asc" "/usr/share/keyrings/debproxy.asc" \
      && printf 'Types: deb\nURIs: http://debproxy.patrickdk.com/'${DEBPROXY}'/debian\nSuites: '${VERSION_CODENAME}'\n\
Components: main\nSigned-By: /usr/share/keyrings/debproxy.asc\n\
' > /etc/apt/sources.list.d/debproxy.sources; \
    fi \
 && /usr/lib/apt/apt-helper download-file "http://patrickdk.com/debian/key.asc" "/usr/share/keyrings/patrickdk-repo.asc" \
 && printf 'Types: deb\nURIs: http://patrickdk.com/debian\nSuites: '${VERSION_CODENAME}'\n\
Components: main\nSigned-By: /usr/share/keyrings/patrickdk-repo.asc\n\
' > /etc/apt/sources.list.d/patrickdk-repo.sources \
 && apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates cron iproute2 less locales procps s6 tzdata tzdata-icu \
        apache2 default-mysql-client gnupg openssl \
	patch fonts-ipafont fonts-open-sans fonts-arphic-ukai fonts-arphic-uming fonts-nanum fonts-freefont-ttf fonts-freefont-otf \
	wget libapache2-mod-xsendfile libapache2-mod-zstd ssl-cert imapproxy fonts-liberation \
        aspell-en aspell-de aspell-cs aspell-ca aspell-br aspell-bg aspell-ar aspell-da aspell-el aspell-eo \
        aspell-es aspell-et aspell-eu aspell-fr aspell-ga aspell-he aspell-hi aspell-hr aspell-hu aspell-hy \
        aspell-is aspell-it aspell-lt aspell-lv aspell-nl aspell-no aspell-pl aspell-pt aspell-pt-br aspell-pt-pt \
        aspell-ro aspell-ru aspell-sk aspell-sl aspell-sv aspell-ta aspell-uk aspell-uz aspell mtree-netbsd \
        php${PHP_VERSION}-fpm php${PHP_VERSION}-cli php${PHP_VERSION}-cgi php-pear php${PHP_VERSION}-common \
        php${PHP_VERSION}-curl php${PHP_VERSION}-gd php${PHP_VERSION}-intl php${PHP_VERSION}-bcmath \
        php${PHP_VERSION}-mysql php${PHP_VERSION}-pspell php${PHP_VERSION}-opcache php${PHP_VERSION}-gnupg \
        php${PHP_VERSION}-tidy php${PHP_VERSION}-xmlrpc php${PHP_VERSION}-xml php${PHP_VERSION}-memcache \
        php${PHP_VERSION}-mbstring php${PHP_VERSION}-soap php${PHP_VERSION}-http php${PHP_VERSION}-bz2 \
        php${PHP_VERSION}-imagick php${PHP_VERSION}-igbinary php${PHP_VERSION}-mcrypt php${PHP_VERSION}-zip \
        php${PHP_VERSION}-msgpack php${PHP_VERSION}-readline \
 && sed -i -e 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen \
 && locale-gen \
 && sed -i -e 's/^\(session\s\+required\s\+pam_loginuid.so\)/#\1/' /etc/pam.d/cron \
 && chmod g-s /usr/sbin/unix_chkpwd \
\
 && a2enmod proxy_fcgi setenvif actions rewrite socache_shmcb xsendfile ssl headers http2 brotli zstd \
 && a2disconf charset localized-error-pages serve-cgi-bin other-vhosts-access-log security \
 && rm /etc/apache2/mods-enabled/deflate.conf /etc/apache2/mods-enabled/zstd.conf \
 && a2dissite 000-default \
 && sed -i -e 's|^ErrorLog .*|ErrorLog /proc/self/fd/2|' /etc/apache2/apache2.conf \
 && sed -i -e 's|^error_log = .*|error_log = /proc/self/fd/2|' /etc/php/${PHP_VERSION}/fpm/php-fpm.conf \
 && echo "Removing SUID/GUID programs" \
 && find / -mount -perm /2000 -type f -gid 42 -ls -delete \
 && find / -mount -perm /4000 -type f -ls -delete \
 && apt-get clean \
 && apt-get autoremove -y --purge \
 && rm -f /etc/cron.weekly/fstrim /etc/cron.daily/dpkg /etc/cron.daily/passwd /etc/cron.daily/apt-compat /etc/cron.daily/apt \
 && rm -f /var/lib/apt/lists/*.lz4 /var/lib/apt/lists/*.gz \
 && rm -rf /var/cache/apt/archives/* /var/lib/apt/lists/* \
 && rm -f /var/cache/apt/pkgcache.bin /var/cache/apt/srcpkgcache.bin \
 && rm -rf /tmp/* /var/tmp/* /usr/share/GeoIP/* \
 && rm -f /var/log/apache2/*.log /var/log/dpkg.log /var/log/alternatives.log /var/log/apt/*

ENV LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8

RUN \
 --mount=type=bind,source="extras",target=/extras \
 --mount=type=bind,source="pear-cache",target=/pear-cache \
 --mount=type=bind,from=pecl,source=/out,target=/pecl \
 --mount=type=bind,source="patches",target=/patches \
 set -e \
 && export LC_ALL=C \
 && arch=$(uname -m) \
 && cp -a /extras/exporter_$arch /usr/local/bin/exporter \
 && extdir=$(php -r 'echo ini_get("extension_dir");') \
 && for so in /pecl/*.so; do \
      ext=$(basename "$so" .so) \
      && cp -a "$so" "$extdir/" \
      && printf '; priority=20\nextension=%s.so\n' "$ext" > /etc/php/${PHP_VERSION}/mods-available/$ext.ini \
      && phpenmod -v ${PHP_VERSION} "$ext" || exit 1; \
    done \
 && cp -a /pear-cache/tree/pear/. "$(pear config-get php_dir)/" \
 && for p in /patches/pear/*.patch; do \
      [ -e "$p" ] || continue; \
      echo "Applying $p" && patch -d "$(pear config-get php_dir)" -p1 --forward --fuzz=0 --no-backup-if-mismatch < "$p" || exit 1; \
    done \
 && cp -a /pear-cache/tree/horde /usr/share/horde \
 && for p in /patches/*.patch; do \
      [ -e "$p" ] || continue; \
      echo "Applying $p" && patch -d /usr/share/horde -p1 --forward --fuzz=0 --no-backup-if-mismatch < "$p" || exit 1; \
    done \
 && for b in content- horde- hordectl imp- ingo- kronolith- mnemo- nag- turba-; do \
      for f in /usr/share/horde/vendor/bin/$b*; do if [ -e "$f" ]; then ln -s "$f" /usr/bin/; fi; done; \
    done \
 && ls -la /usr/share/horde/ /usr/share/horde/web/ \
 && mv /usr/share/horde/var/config /etc/horde \
 && ln -s /etc/horde /usr/share/horde/var/config \
 && mkdir /var/cache/horde \
 && mv /usr/share/horde/web/static /var/cache/horde/static \
 && chown -R www-data:www-data /var/cache/horde/static \
 && ln -s /var/cache/horde/static /usr/share/horde/web/static \
 && echo "Removing SUID/GUID programs" \
 && find / -mount -perm /2000 -type f -gid 42 -ls -delete \
 && find / -mount -perm /4000 -type f -ls -delete \
 && rm -rf /tmp/* /var/tmp/* /usr/share/GeoIP/*

COPY rootfs/ /

RUN set -e \
 && sed -i -e 's|/usr/sbin/php-fpm |/usr/sbin/php-fpm'${PHP_VERSION}' |' -e 's|/etc/php/|/etc/php/'${PHP_VERSION}'/|' /etc/.service/php-fpm/run \
 && chmod +x /etc/my_init.d/horde-init.sh /sbin/my_init \
 && mkdir -p /etc/service \
 && mv /etc/.service/* /etc/service/ \
 && rm -rf /etc/.service \
 && chmod +x /etc/service/*/* \
 && a2dissite horde \
 && printf 'include_path = ".:/usr/share/php"\n\
\n\
;optimize php\n\
opcache.enable=1\n\
opcache.memory_consumption=192\n\
opcache.max_accelerated_files=20051\n\
opcache.max_wasted_percentage=10\n\
opcache.validate_timestamps=0\n\
opcache.interned_strings_buffer=32\n\
opcache.fast_shutdown=1\n' > /etc/php/${PHP_VERSION}/mods-available/zzz-defaults.ini \
 && ln -s /etc/php/${PHP_VERSION}/mods-available/zzz-defaults.ini /etc/php/${PHP_VERSION}/fpm/conf.d/99-zzz.ini \
 && ln -s /etc/php/${PHP_VERSION}/mods-available/zzz-defaults.ini /etc/php/${PHP_VERSION}/cgi/conf.d/99-zzz.ini \
 && ln -s /etc/php/${PHP_VERSION}/mods-available/zzz-defaults.ini /etc/php/${PHP_VERSION}/cli/conf.d/99-zzz.ini \
 && sed -ri -e 's/#?SSLCipherSuite.HIGH.*/SSLCipherSuite ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384:DHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES128-SHA256:ECDHE-RSA-AES128-SHA256:ECDHE-ECDSA-AES128-SHA:ECDHE-RSA-AES128-SHA:ECDHE-ECDSA-AES256-SHA384:ECDHE-RSA-AES256-SHA384:ECDHE-ECDSA-AES256-SHA:ECDHE-RSA-AES256-SHA:DHE-RSA-AES128-SHA256:DHE-RSA-AES256-SHA256:AES128-GCM-SHA256:AES256-GCM-SHA384:AES128-SHA256:AES256-SHA256:AES128-SHA:AES256-SHA/' \
        -e 's/#?SSLHonorCipherOrder .*/SSLHonorCipherOrder on/' /etc/apache2/mods-available/ssl.conf \
 && chmod +x /docker-entrypoint.sh

EXPOSE 80
EXPOSE 443

ENTRYPOINT ["/docker-entrypoint.sh"]
CMD ["/sbin/my_init"]
