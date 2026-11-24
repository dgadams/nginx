# syntax=docker/dockerfile:1

ARG BASE_IMAGE=nginx:1.30.7-alpine3.24-slim
ARG NGINX_VERSION=1.30.8

# Stage 1: Build Nginx and stage minimal rootfs
FROM ${BASE_IMAGE} AS builder
ARG NGINX_VERSION

RUN <<EOF
set -eux
apk add --no-cache gcc libc-dev make openssl-dev pcre2-dev zlib-dev \
    linux-headers

URL=$(printf 'https://%s/%s/nginx-%s.tar.gz' \
    'nginx.org' 'download' "$NGINX_VERSION")
wget -O- "$URL" | tar -xz
cd "nginx-$NGINX_VERSION"

./configure \
    --prefix=/etc/nginx \
    --sbin-path=/usr/sbin/nginx \
    --conf-path=/etc/nginx/nginx.conf \
    --error-log-path=/dev/stderr \
    --http-log-path=/dev/stdout \
    --pid-path=/var/run/nginx.pid \
    --lock-path=/var/run/nginx.lock \
    --with-cc-opt="-O2" \
    --with-http_ssl_module \
    --with-http_v2_module \
    --with-http_realip_module \
    --with-http_gzip_static_module \
    --without-http_charset_module \
    --without-http_ssi_module \
    --without-http_userid_module \
    --without-http_access_module \
    --without-http_auth_basic_module \
    --without-http_mirror_module \
    --without-http_autoindex_module \
    --without-http_geo_module \
    --without-http_split_clients_module \
    --without-http_referer_module \
    --without-http_fastcgi_module \
    --without-http_uwsgi_module \
    --without-http_scgi_module \
    --without-http_grpc_module \
    --without-http_memcached_module \
    --without-http_empty_gif_module \
    --without-http_browser_module \
    --without-mail_pop3_module \
    --without-mail_imap_module \
    --without-mail_smtp_module \
    --without-stream_geo_module \
    --without-stream_map_module \
    --without-stream_split_clients_module \
    --without-stream_return_module \
    --without-stream_upstream_hash_module \
    --without-stream_upstream_least_conn_module \
    --without-stream_upstream_random_module \
    --without-stream_upstream_zone_module

make -j"$(getconf _NPROCESSORS_ONLN)"
make install
strip --strip-all /usr/sbin/nginx
EOF

RUN <<EOF
set -eux
mkdir -p /rootfs/lib /rootfs/tmp /rootfs/var/cache/nginx /rootfs/var/run \
    /rootfs/etc/nginx/certs /rootfs/etc/nginx/conf.d \
    /rootfs/usr/share/nginx/html
chmod 1777 /rootfs/tmp

for applet in $(/bin/busybox --list-full); do
    mkdir -p "/rootfs/$(dirname "$applet")"
    ln -sf /bin/busybox "/rootfs/$applet"
done

cp /bin/busybox /rootfs/bin/busybox
cp /usr/sbin/nginx /rootfs/usr/sbin/nginx
cp /etc/nginx/mime.types /rootfs/etc/nginx/mime.types
cp /lib/ld-musl-*.so.1 /rootfs/lib/
cp $(ldd /usr/sbin/nginx /bin/busybox | awk '/=> \// {print $3}' \
    | sort -u) /rootfs/lib/

printf '127.0.0.1 localhost\n' > /rootfs/etc/hosts
printf 'root:x:0:0:root:/root:/bin/sh\nnginx:x:101:101::/var/cache/nginx:/sbin/nologin\n' \
    > /rootfs/etc/passwd
printf 'root:x:0:\nnginx:x:101:\n' > /rootfs/etc/group

cat <<'NGINX' > /rootfs/etc/nginx/nginx.conf
user nginx;
worker_processes auto;
pid /var/run/nginx.pid;
events { worker_connections 1024; }
http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    sendfile on;
    keepalive_timeout 65;
    gzip on;
    include /etc/nginx/conf.d/*.conf;
    server {
        listen 80 default_server;
        location = /healthz { access_log off; return 200 "ok\n"; }
        location / { root /usr/share/nginx/html; index index.html; }
    }
}
NGINX

printf '<!doctype html><h1>nginx is running</h1>\n' \
    > /rootfs/usr/share/nginx/html/index.html
EOF

# Stage 2: Final minimal image
FROM scratch
COPY --from=builder /rootfs /
EXPOSE 80 443
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD ["/bin/sh", "-c", "nc -z 127.0.0.1 80 || nc -z 127.0.0.1 443"]
CMD ["/usr/sbin/nginx", "-g", "daemon off;"]
