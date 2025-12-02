#!/bin/bash
# This script uses a feature of bash - extglob which allows rm !(exception_list) to
# selectively remove any file in the current image layer except those listed.
# Used for muntzing libraries and files down to the minimal set needed to run the application.

shopt -s extglob

#   Remove everything in /usr/lib but x86...
	cd /usr/lib
	rm -rf !(x86_64-linux-gnu|nginx)

# 	remove all libraries except ...
	cd /usr/lib/x86_64-linux-gnu
	EXC="!(libc.*|ld-linux*"					    # basic c library
    EXC+="|libresolv.*"                             # needed for busybox
    EXC+="|libcrypt*|libpcre2*|libssl.*|libz*"      # needed for nginx
    EXC+=")"
    rm -rf $EXC

#   Nuke anything not needed in the container
    cd /var && rm -rf !(lib|log|www)
    cd /var/lib && rm -rf !(nginx)
    rm -rf /var/log/apt
    cd /usr && rm -rf !(bin|lib*|sbin|share)
    cd /usr/share && rm -rf !(libgcrypt20|nginx)
    cd /etc && rm -rf !(nginx|passwd|group|gshadow|shadow)

# 	And last remove everything from sbin and bin except busybox & nginx.
	cd /usr/sbin && rm !(nginx)
	cd /usr/bin  && rm !(busybox|rm)

