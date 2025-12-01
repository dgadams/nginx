#
# author:	D.G. Adams 2025-03-16
#
# Builds a muntzed down version of nginx.  Size 10.7MB
#
FROM debian:trixie-slim AS dga-build

RUN <<EOR
    apt-get -yq update && \
    apt-get -yq install nginx busybox adduser
    apt-get clean
    adduser --no-create-home --disabled-login --disabled-password nginx
EOR

COPY muntz.sh /muntz.sh
RUN <<EOR
	./muntz.sh
	busybox --install -s
	rm /muntz.sh
EOR
###############################

FROM scratch AS dga-install
COPY --from=dga-build / /
USER root
CMD ["nginx", "-g", "daemon off;", "-e", "stderr"]
