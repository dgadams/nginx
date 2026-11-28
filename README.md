# nginx small build
This is a very small image of nginx.
 - Compressed: 1.6MB, Disk Usage: 3.3MB
 - Two platforms are include:
   - linux/arm64 
       - tested on mac
       - Not yet tested on raspberry pi
   - linux/amd64 
       - tested on intel and amd machines
       - tested on virtual machines

This was an engineering exercise to see how small I could make nginx while still hosting https static pages and some reverse proxies.

Nothing fancy is in these images.  Just basic static web pages and reverse proxies. If more capability is needed I suggest nginx:alpine-slim
 - Project at: [github] (https://github.com/dgadams/nginx)

## Usage docker compose:
 - A basic page is provided if no nginx volume is mounted
 - Certificate files are optional
 - Network is set for IPv6 (Optional).  If not used delete the  network sections and [::] port assignments
 - May need to remove the entrypoint if nginx:alpine-slim image is used.
```
# example.yml

name: nginx
services:
  nginx:
    pull_policy: always
    image: dgadams/nginx-micro
#    image: nginx:alpine-slim
    container_name: nginx

    restart: unless-stopped
    read_only: true
    entrypoint: ["nginx", "-g", "daemon off;"]

    ports:
      - 0.0.0.0:80:80
      - 0.0.0.0:443:443
      - 0.0.0.0:8443:8443
      - "[::]:80:80"
      - "[::]:443:443"
      - "[::]:8443:8443"

    networks:
      - default
      
    tmpfs:
      - /tmp:uid=101,gid=101,mode=1777,noexec,nosuid,size=32m
      - /var/cache/nginx:uid=101,gid=101,mode=1777,noexec,nosuid,size=64m

    cap_drop: [ALL]
    cap_add:
      - CHOWN               # nginx chowns its temp dirs to the worker user
      - SETUID              # master drops workers to "nginx"
      - SETGID
      - NET_BIND_SERVICE    # ports 80/443
      - DAC_READ_SEARCH     # root can read keys/config
    security_opt:
      - no-new-privileges:true
    pids_limit: 200
    mem_limit: 256m
    logging:
      driver: json-file
      options:
        max-size: 10m
        max-file: "3"

#   mounted volumes
#     - nginx holds nginx config files
#     - also holds www static content directory
#     - certificate files if https content is hosted
    volumes:
      - /home/doug/nginx:/etc/nginx:ro  
      - /home/doug/.certs:/etc/certs:ro 
              
networks:       # enable ipv6 use your own subnet
  default:
    enable_ipv6: true
    ipam:
      config:
        - subnet: fd00:dada:1960:ffff::/64   

```
