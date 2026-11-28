# syntax=docker/dockerfile:1

# ==============================================================================
# Multi-Architecture Build Instructions (AMD64 + ARM64)
#
# 1. Create and bootstrap a multi-platform builder (one-time setup):
#    docker buildx create --name multiarch --driver docker-container --use
#    docker buildx inspect --bootstrap
#
# 2. Build and push both architectures to a container registry:
#    docker buildx build --platform linux/amd64,linux/arm64 \
#      -t <registry>/<namespace>/<image>:<tag> --push .
#
# 3. Optional: Build and load a single architecture into local Docker daemon:
#    docker buildx build --platform linux/arm64 -t <image>:<tag> --load .
# ==============================================================================

ARG ALPINE_VERSION=3.24
ARG NGINX_VERSION=1.30.8
ARG OPENSSL_VERSION=3.5.0

# Stage 1: build minimal static OpenSSL + static nginx + static healthcheck
FROM alpine:${ALPINE_VERSION} AS builder
ARG TARGETARCH
ARG NGINX_VERSION
ARG OPENSSL_VERSION

RUN apk add --no-cache \
    gcc libc-dev linux-headers make perl upx \
    pcre2-dev pcre2-static \
    zlib-dev zlib-static

WORKDIR /src

# Download sources (split URLs to prevent editor/paste path stripping)
RUN <<"EOF"
set -eux
PROTO="https://"
GH_HOST="github.com"
GH_PATH="/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz"
NGX_HOST="nginx.org"
NGX_PATH="/download/nginx-${NGINX_VERSION}.tar.gz"

wget -O openssl.tar.gz "${PROTO}${GH_HOST}${GH_PATH}"
wget -O nginx.tar.gz "${PROTO}${NGX_HOST}${NGX_PATH}"
tar -xzf openssl.tar.gz
tar -xzf nginx.tar.gz
EOF

# Build minimal static OpenSSL (TLS 1.2 & 1.3 only, no legacy/deprecated bloat)
RUN <<"EOF"
set -eux
cd "/src/openssl-${OPENSSL_VERSION}"

case "${TARGETARCH:-amd64}" in
    amd64) OPENSSL_TARGET="linux-x86_64" ;;
    arm64) OPENSSL_TARGET="linux-aarch64" ;;
    *) echo "Unsupported TARGETARCH: ${TARGETARCH}" && exit 1 ;;
esac

./Configure "${OPENSSL_TARGET}" \
    --prefix=/opt/openssl \
    --openssldir=/etc/ssl \
    no-shared \
    no-module \
    no-apps \
    no-docs \
    no-tests \
    no-deprecated \
    no-legacy \
    no-err \
    no-filenames \
    no-ssl3 \
    no-tls1 \
    no-tls1_1 \
    no-weak-ssl-ciphers \
    no-aria \
    no-bf \
    no-blake2 \
    no-camellia \
    no-cast \
    no-cmac \
    no-cms \
    no-comp \
    no-ct \
    no-des \
    no-dh \
    no-dsa \
    no-gost \
    no-idea \
    no-md2 \
    no-md4 \
    no-mdc2 \
    no-ocb \
    no-rc2 \
    no-rc4 \
    no-rc5 \
    no-rmd160 \
    no-scrypt \
    no-seed \
    no-siphash \
    no-siv \
    no-sm2 \
    no-sm3 \
    no-sm4 \
    no-srp \
    no-ts \
    no-whirlpool \
    -Os -ffunction-sections -fdata-sections

make -j"$(nproc)"
make install_sw
EOF

# Build static NGINX linked against the trimmed OpenSSL
RUN <<"EOF"
set -eux
cd "/src/nginx-${NGINX_VERSION}"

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
    --with-cc-opt="-Os -fno-pie -ffunction-sections -fdata-sections -fstack-protector-strong -I/opt/openssl/include" \
    --with-ld-opt="-static -no-pie -Wl,--gc-sections,-z,relro,-z,now -L/opt/openssl/lib64 -L/opt/openssl/lib" \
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

# Wipe default /etc/nginx configs (provided at runtime via bind-mount)
rm -rf /rootfs/etc/nginx
mkdir -p /rootfs/usr/share/nginx/html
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

# Fallback config; replaced at runtime by bind-mounted /etc/nginx
COPY <<"EOF" /rootfs/etc/nginx/nginx.conf
user nginx;
worker_processes auto;
pid /tmp/nginx.pid;
events { worker_connections 1024; }
http {
    types { text/html html; }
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
gcc -Os -static -fno-pie -no-pie -s -o /rootfs/usr/sbin/healthcheck /src/healthcheck.c

strip --strip-all /rootfs/usr/sbin/nginx /rootfs/usr/sbin/healthcheck
upx --best --lzma /rootfs/usr/sbin/nginx /rootfs/usr/sbin/healthcheck

install -d -m 1777 /rootfs/tmp
mkdir -p /rootfs/var/www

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
