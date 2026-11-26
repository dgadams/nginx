# nginx small build
This is a small image of nginx web server about 12MB disk usage.

## Image was an exercise in size reduction.  The image will run.
- I've successfully hosted static content.
- It works as a reverse proxy.
- If you provide certificates it will host https content.

### There are other projects such as nginx-micro that may be smaller.

## Notes:
 - Built on alpine for small footprint

## Usage:
I generally run this with a docker compose file:
```
name: nginx
services:
  rproxy:
    container_name: rproxy
    image: dgadams/nginx          # consider pinning: dgadams/nginx@sha256:<digest>
    pull_policy: always
    restart: unless-stopped
    network_mode: host
    read_only: true
    tmpfs:
      - /tmp:uid=101,gid=101,mode=1777,noexec,nosuid
    cap_drop: [ALL]
    cap_add:
      - CHOWN               # nginx chowns its temp dirs to the worker user
      - SETUID              # master drops workers to "nginx"
      - SETGID
      - NET_BIND_SERVICE    # ports 80/443
      - DAC_READ_SEARCH     # root can read keys/config owned by doug; remove if
                            # the files are readable by "other" or owned by uid 0
    security_opt:
      - no-new-privileges:true
    pids_limit: 200
    mem_limit: 256m
    logging:
      driver: json-file
      options:
        max-size: 10m
        max-file: "3"

#   volumes completely overwrites /etc/nginx.
#   be sure you have a good nginx.conf and mime.types in your nginx directory

    volumes:
      - /home/user/nginx:/etc/nginx:ro          # copy nginx configs
      - /home/user/.certs:/etc/certs:ro         # copy certificates 
      - /home/user/www:/var/www:ro              # static web content
      

```
