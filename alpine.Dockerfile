#
# author:	D.G. Adams 2025-12-04

FROM alpine:latest AS dga-build

RUN <<EOR
    apk add --update --no-cache nginx bash
    bash <<END_BASH
        shopt -s extglob        # bash extension to allow rf !(...)
        useradd -r nginx

#       Remove files/directories except those needed for nginx
        cd /usr         && rm -rf !(bin|sbin|lib)
        cd /usr/lib     && rm -rf !(libcrypt*|libpcre2-8.*|libssl*|libz*)
        cd /usr/sbin    && rm -rf !(nginx)
        cd /usr/bin     && rm -rf *
        cd /var         && rm -rf !(log|lib)
        cd /lib         && rm -rf !(libc*|ld-musl*)
        cd /etc         && rm -rf !(group|passwd|shadow|nginx)
        cd /sbin        && rm -rf !(nginx)
        cd /bin         && rm -rf *
#       cd /bin         && rm -rf !(busybox)
END_BASH

#    /bin/busybox --install -s
EOR
############################################

FROM scratch
COPY --from=dga-build / /
CMD ["nginx", "-g", "daemon off;", "-e", "stderr"]
