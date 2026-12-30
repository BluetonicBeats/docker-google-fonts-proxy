# Based on: https://gist.github.com/hermanbanken/96f0ff298c162a522ddbba44cad31081

FROM nginx:1.31.11-alpine-slim AS builder

# For latest build deps, see https://github.com/nginxinc/docker-nginx/blob/master/mainline/alpine/Dockerfile
RUN apk add --no-cache --virtual .build-deps \
      alpine-sdk \
      bash \
      findutils \
      gcc \
      gd-dev \
      geoip-dev \
      gnupg \
      libc-dev \
      libedit-dev \
      libxslt-dev \
      linux-headers \
      make \
      openssl-dev \
      pcre2-dev \
      perl-dev \
      zlib-dev

# nginx.org publishes PGP signatures rather than SHA256 files. Verify the
# tarball so Dependabot nginx bumps keep working without a hardcoded checksum.
# Pin the substitutions module to the last master commit: tagged v0.6.4 does
# not compile against nginx PCRE2.
RUN mkdir -p /usr/src \
    && wget https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz -O nginx.tar.gz \
    && wget https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz.asc -O nginx.tar.gz.asc \
    && wget https://github.com/yaoweibin/ngx_http_substitutions_filter_module/archive/e12e965ac1837ca709709f9a26f572a54d83430e.tar.gz -O nginx_substitutions_filter.tar.gz \
    && export GNUPGHOME="$(mktemp -d)" \
    && for key in nginx_signing.key arut.key pluknet.key sb.key thresh.key; do \
         wget -O "/tmp/${key}" "https://nginx.org/keys/${key}"; \
         gpg --batch --import "/tmp/${key}"; \
       done \
    && gpg --batch --verify nginx.tar.gz.asc nginx.tar.gz \
    && tar -zxC /usr/src -f nginx.tar.gz \
    && tar -zxC /usr/src -f nginx_substitutions_filter.tar.gz \
    && rm -rf nginx.tar.gz nginx.tar.gz.asc nginx_substitutions_filter.tar.gz "$GNUPGHOME" \
    && cd /usr/src/nginx-$NGINX_VERSION \
    && bash -c 'set -eux && eval ./configure $(nginx -V 2>&1 | sed -n -e "s/^.*configure arguments: //p") --add-dynamic-module=/usr/src/ngx_http_substitutions_filter_module-e12e965ac1837ca709709f9a26f572a54d83430e' \
    && make \
    && make install

FROM nginx:1.31.11-alpine

# Pull Alpine security updates that landed after the nginx image was published.
# Keep the packaged nginx version in lockstep with the substitutions module ABI.
RUN apk upgrade --no-cache \
    && nginx -v 2>&1 | grep -q "nginx/1.31.11"

COPY --from=builder /usr/lib/nginx/modules/ngx_http_subs_filter_module.so /usr/lib/nginx/modules/ngx_http_subs_filter_module.so

COPY ./conf/nginx.conf.template /etc/nginx/nginx.conf.template
COPY ./docker-entrypoint.sh /
RUN chmod a+x /docker-entrypoint.sh \
    && chown -R nginx:nginx /etc/nginx /var/cache/nginx /var/log/nginx \
    && apk add --no-cache libcap-utils \
    && setcap 'cap_net_bind_service=+ep' /usr/sbin/nginx \
    && apk del libcap-utils

USER nginx

ENTRYPOINT ["/docker-entrypoint.sh"]

EXPOSE 80
STOPSIGNAL SIGTERM

CMD ["nginx", "-g", "daemon off;"]
