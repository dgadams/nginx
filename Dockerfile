#
# author:	D.G. Adams
#
# 2025-12-01    moved to trixie
#
# Builds a muntzed down version of nginx.

FROM debian:trixie-slim AS nginx-build
#FROM debian:bookworm-slim AS nginx-build
COPY muntz.sh /muntz.sh
RUN <<EOR
    apt-get -yq update
    apt-get -yq install nginx
    apt-get -yq install busybox

    useradd -r nginx
    ./muntz.sh
    rm /muntz.sh /bin/rm
    busybox --install -s
EOR
###############################

FROM scratch
COPY --from=nginx-build / /
CMD ["nginx", "-g", "daemon off;", "-e", "stderr"]
