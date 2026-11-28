# syntax=docker/dockerfile:1

# =============================================================================
# Minimal nginx: static, source-built, shell-less scratch image
#
# What this produces:
#   * nginx built from source and linked statically (musl) against a trimmed,
#     static OpenSSL, so the final image needs no libc, shell or package
#     manager
#   * a fallback config only; the real /etc/nginx is expected to be
#     bind-mounted
#
# Runtime notes:
#   * No CA bundle is included. Mount one if you use proxy_ssl_verify or
#     ssl_trusted_certificate.
#   * Nginx starts as root and drops to the "nginx" user per its config.
#   * pid, lock and temp files live in /tmp, so the root filesystem can be
#     read-only as long as /tmp is writable (tmpfs).
#
# Multi-architecture build (AMD64 + ARM64):
#
# 1. One-time: create and bootstrap a multi-platform builder
#      docker buildx create --name multiarch --driver docker-container --use
#      docker buildx inspect --bootstrap
#
# 2. Build both architectures and push to a registry
#      docker buildx build --platform linux/amd64,linux/arm64 \
#        -t <registry>/<namespace>/<image>:<tag> --push .
#
# 3. Optional: build one architecture into the local Docker daemon
#      docker buildx build --platform linux/arm64 -t <image>:<tag> --load .
# =============================================================================

# Pinned versions. Override with --build-arg, e.g. --build-arg NGINX_VERSION=x.
ARG ALPINE_VERSION=3.24
ARG NGINX_VERSION=1.30.8
ARG OPENSSL_VERSION=3.5.9


# =============================================================================
# Stage 1: build static OpenSSL and static nginx
#
# Everything is installed under /rootfs, which becomes the whole final image.
# =============================================================================
FROM alpine:${ALPINE_VERSION} AS builder
ARG NGINX_VERSION
ARG OPENSSL_VERSION

# Toolchain: compiler, libc headers, kernel headers (nginx), make, perl
#            (OpenSSL's Configure) and upx (binary compression).
# Libraries: PCRE2 and zlib, with the -static variants so they link statically.
RUN apk add --no-cache \
    gcc libc-dev linux-headers make perl upx \
    pcre2-dev pcre2-static \
    zlib-dev zlib-static

WORKDIR /src


# -- Download sources ---------------------------------------------------------
# URLs are split into host and path to keep editors/paste from mangling them.
# Tarballs are not checksum-verified (pinning was dropped for now).
RUN <<"EOF"
set -eux
PROTO="https://"

GH_HOST="github.com"
GH_PATH="/openssl/openssl/releases/download"
GH_PATH="${GH_PATH}/openssl-${OPENSSL_VERSION}"
GH_PATH="${GH_PATH}/openssl-${OPENSSL_VERSION}.tar.gz"

NGX_HOST="nginx.org"
NGX_PATH="/download/nginx-${NGINX_VERSION}.tar.gz"

wget -O openssl.tar.gz "${PROTO}${GH_HOST}${GH_PATH}"
wget -O nginx.tar.gz "${PROTO}${NGX_HOST}${NGX_PATH}"
tar -xzf openssl.tar.gz
tar -xzf nginx.tar.gz
EOF


# -- Build static OpenSSL -----------------------------------------------------
# Only the libraries are installed (install_sw); no apps, docs or tests.
#
# Configure options, in order:
#   1. Layout: static libs only, no loadable modules, no apps/docs/tests.
#   2. Legacy/deprecated code: deprecated APIs and the legacy provider.
#   3. Protocols: TLS 1.2 and 1.3 only (SSLv3, TLS 1.0 and 1.1 removed).
#   4. Algorithms nginx never needs, disabled to shrink the binary.
#      Note: no-dh removes DHE cipher suites (ECDHE is unaffected), so
#      ssl_dhparam cannot be used. Remove no-dh if you need it.
#   5. Compiler flags: optimize for size and allow the linker to drop
#      unused functions and data (paired with --gc-sections below).
RUN <<"EOF"
set -eux
cd "/src/openssl-${OPENSSL_VERSION}"

# Map the build machine's architecture to OpenSSL's target name.
case "$(uname -m)" in
    x86_64)  OPENSSL_TARGET="linux-x86_64" ;;
    aarch64) OPENSSL_TARGET="linux-aarch64" ;;
    *) echo "Unsupported arch: $(uname -m)" && exit 1 ;;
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


# -- Build static nginx against that OpenSSL ----------------------------------
# Compiler/linker flags are assembled in variables to stay readable:
#   CC_OPT: size-optimized, non-PIE (required for a fully static link),
#           stack protector, per-function sections, and the OpenSSL headers.
#   LD_OPT: fully static, drop unused sections, full RELRO (relro + now),
#           and the OpenSSL library paths (lib64 on some targets, lib on
#           others).
#
# Paths point at /tmp for everything written at runtime, so the root
# filesystem can be read-only. Logs go to stdout/stderr for Docker.
#
# Modules kept: ssl, http/2, realip, gzip_static (plus nginx's defaults,
# including the proxy module). Everything else that is optional is disabled.
# geo is disabled because the configs use allow/deny instead of geo blocks.
RUN <<"EOF"
set -eux
cd "/src/nginx-${NGINX_VERSION}"

CC_OPT="-Os -fno-pie -fstack-protector-strong"
CC_OPT="${CC_OPT} -ffunction-sections -fdata-sections"
CC_OPT="${CC_OPT} -I/opt/openssl/include"

LD_OPT="-static -no-pie"
LD_OPT="${LD_OPT} -Wl,--gc-sections,-z,relro,-z,now"
LD_OPT="${LD_OPT} -L/opt/openssl/lib64 -L/opt/openssl/lib"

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
    --with-cc-opt="${CC_OPT}" \
    --with-ld-opt="${LD_OPT}" \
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

# Remove the stock configs and html; the real /etc/nginx is bind-mounted at
# runtime, and a minimal fallback is added below.
rm -rf /rootfs/etc/nginx
mkdir -p /rootfs/usr/share/nginx/html
EOF


# -- Fallback config and page (replaced when /etc/nginx is bind-mounted) ------
# Lets the image run on its own: serves a static page on :80 and /healthz.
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


# -- Shrink nginx, create the minimal filesystem ------------------------------
# The binary is stripped and then UPX-compressed. UPX trades a little startup
# time for a smaller image; drop the upx line if that matters more.
# The final "nginx -V" is a smoke test: it fails the build if the compressed
# binary will not run, and records the configure flags in the build log.
RUN <<"EOF"
set -eux

strip --strip-all /rootfs/usr/sbin/nginx
upx --best --lzma /rootfs/usr/sbin/nginx

# World-writable sticky /tmp for pid, lock and temp files.
install -d -m 1777 /rootfs/tmp

# Empty mount point for optional static content.
mkdir -p /rootfs/var/www

# Minimal user database: root, plus the unprivileged user nginx drops to.
printf 'root:x:0:0:root:/root:/sbin/nologin\n' > /rootfs/etc/passwd
printf 'nginx:x:101:101::/tmp:/sbin/nologin\n' >> /rootfs/etc/passwd
printf 'root:x:0:\nnginx:x:101:\n' > /rootfs/etc/group

/rootfs/usr/sbin/nginx -V
EOF


# =============================================================================
# Stage 2: final shell-less scratch image
# =============================================================================
FROM scratch
ARG NGINX_VERSION

LABEL org.opencontainers.image.title="nginx (static, scratch)" \
      org.opencontainers.image.description="Source-built static nginx" \
      org.opencontainers.image.version="${NGINX_VERSION}"

COPY --from=builder /rootfs/ /

EXPOSE 80 443 8443

# SIGQUIT makes nginx finish in-flight requests before exiting.
STOPSIGNAL SIGQUIT

CMD ["/usr/sbin/nginx", "-g", "daemon off;"]