# syntax=docker/dockerfile:1

ARG ALPINE_VERSION=3.24
ARG NGINX_VERSION=1.30.8

# Stage 1: build nginx + static healthcheck, assemble the root filesystem
FROM alpine:${ALPINE_VERSION} AS builder
ARG NGINX_VERSION

RUN apk add --no-cache \
    gcc libc-dev linux-headers make openssl-dev pcre2-dev zlib-dev

WORKDIR /src
ADD https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz nginx.tar.gz

# Build nginx and install it straight into /rootfs
RUN <<"EOF"
set -eux
tar -xzf nginx.tar.gz
cd "nginx-${NGINX_VERSION}"

./configure \
    --prefix=/etc/nginx \
    --sbin-path=/usr/sbin/nginx \
    --conf-path=/etc/nginx/nginx.conf \
    --error-log-path=/dev/stderr \
    --http-log-path=/dev/stdout \
    --pid-path=/tmp/nginx.pid \
    --lock-path=/tmp/nginx.lock \
    --http-client-body-temp-path=/tmp/client_temp \
    --http-proxy-temp-path=/tmp/proxy_temp \
    --with-cc-opt="-O2 -fPIE -fstack-protector-strong" \
    --with-ld-opt="-Wl,-z,relro,-z,now -pie" \
    --with-http_ssl_module \
    --with-http_v2_module \
    --with-http_realip_module \
    --with-http_gzip_static_module \
    --without-http_charset_module \
    --without-http_ssi_module \
    --without-http_userid_module \
    --without-http_auth_basic_module \
    --without-http_mirror_module \
    --without-http_autoindex_module \
    --without-http_split_clients_module \
    --without-http_referer_module \
    --without-http_fastcgi_module \
    --without-http_uwsgi_module \
    --without-http_scgi_module \
    --without-http_grpc_module \
    --without-http_memcached_module \
    --without-http_empty_gif_module \
    --without-http_browser_module \
    --without-http_geo_module \
    --without-http_upstream_hash_module \
    --without-http_upstream_ip_hash_module \
    --without-http_upstream_least_conn_module \
    --without-http_upstream_random_module \
    --without-http_upstream_zone_module

make -j"$(nproc)"
make install DESTDIR=/rootfs

# Keep only the binary; mime.types lives outside /etc/nginx so a
# bind-mounted /etc/nginx does not hide it
cd /rootfs
mkdir -p usr/share/nginx/html
mv etc/nginx/mime.types usr/share/nginx/
rm -rf etc/nginx
EOF

# Minimal static TCP healthcheck (loopback :443, then :80)
COPY <<"EOF" /src/healthcheck.c
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

static int port_open(unsigned short port) {
    struct sockaddr_in a = {
        .sin_family = AF_INET,
        .sin_port = htons(port),
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK),
    };
    int ok;
    int s = socket(AF_INET, SOCK_STREAM, 0);

    if (s < 0) return 0;
    ok = connect(s, (struct sockaddr *)&a, sizeof a) == 0;
    close(s);
    return ok;
}

int main(void) {
    return (port_open(443) || port_open(80)) ? 0 : 1;
}
EOF

# Fallback config; normally replaced by a bind-mounted /etc/nginx
COPY <<"EOF" /rootfs/etc/nginx/nginx.conf
user nginx;
worker_processes auto;
pid /tmp/nginx.pid;
events { worker_connections 1024; }
http {
    include /usr/share/nginx/mime.types;
    default_type application/octet-stream;
    server_tokens off;
    sendfile on;
    keepalive_timeout 65;
    gzip on;
    server {
        listen 80 default_server;
        location = /healthz { access_log off; return 200 "ok\n"; }
        location / { root /usr/share/nginx/html; index index.html; }
    }
}
EOF

COPY <<"EOF" /rootfs/usr/share/nginx/html/index.html
<!doctype html><h1>nginx is running</h1>
EOF

RUN <<"EOF"
set -eux
strip --strip-all /rootfs/usr/sbin/nginx
gcc -Os -static -s -o /rootfs/usr/sbin/healthcheck /src/healthcheck.c

install -d -m 1777 /rootfs/tmp
mkdir -p /rootfs/lib /rootfs/etc/ssl /rootfs/var/www
cp /etc/ssl/openssl.cnf /rootfs/etc/ssl/
cp /lib/ld-musl-*.so.1 /rootfs/lib/
LIBS=$(ldd /rootfs/usr/sbin/nginx | awk '/=> \// {print $3}' | sort -u)
cp $LIBS /rootfs/lib/

printf 'root:x:0:0:root:/root:/sbin/nologin\n' > /rootfs/etc/passwd
printf 'nginx:x:101:101::/tmp:/sbin/nologin\n' >> /rootfs/etc/passwd
printf 'root:x:0:\nnginx:x:101:\n' > /rootfs/etc/group
EOF

# Stage 2: final shell-less scratch image
FROM scratch
COPY --from=builder /rootfs/ /
EXPOSE 80 443 8443
STOPSIGNAL SIGQUIT
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD ["/usr/sbin/healthcheck"]
CMD ["/usr/sbin/nginx", "-g", "daemon off;"]