#
# author:	D.G. Adams
#
# 2025-12-01    moved to trixie
#
# Builds a muntzed down version of nginx.

FROM debian:trixie-slim AS nginx-build
#FROM debian:bookworm-slim AS nginx-build

SHELL ["/bin/bash", "-c"]
RUN <<EOR
    apt-get -yq update
    apt-get -yq install nginx busybox

    useradd -r nginx
    shopt -s extglob    #bash extension to allow rm !(exclude_file|...)

#   Now remove unneeded files and directories
    cd /usr/lib/x86_64-linux-gnu
    rm -rf !(libc.*|ld-linux*|libcrypt*|libpcre2*|libssl.*|libz*|libresolv.*)

    rm -rf /var/log/apt
    cd /etc         && rm -rf !(nginx|passwd|group|gshadow|shadow)
    cd /var         && rm -rf !(lib|log|www)
    cd /var/lib     && rm -rf !(nginx)
    cd /usr         && rm -rf !(bin|lib*|sbin|share)
    cd /usr/lib     && rm -rf !(x86_64-linux-gnu|nginx)
    cd /usr/share   && rm -rf !(libgcrypt20|nginx)
    cd /usr/sbin    && rm !(nginx)
    cd /usr/bin     && rm !(busybox|bash)

    busybox --install -s
EOR
SHELL ["/bin/sh", "-c"]
RUN rm /bin/bash

###############################

FROM scratch
COPY --from=nginx-build / /
CMD ["nginx", "-g", "daemon off;", "-e", "stderr"]
