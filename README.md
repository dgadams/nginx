# nginx small build
This is a small image of nginx web server.

There are other projects such as nginx-micro that 
create a statically linked image that are very
much smaller.  Check them out for really small footprint.

## Notes:
- Built on an debian-slim linux.
    - Many unneeded libraries and files are removed to shrink the footprint.
- Build this with "docker buildx build -t nginx ."

- alpine image is about 9.5 MB and has the same functionality.

## Usage:
I generally run this with a docker compose file:
```
name: nginx
services:
  nginx:
    container_name: web-server
    image: dgadams/nginx
#   image: dgadams/nginx:alpine
    restart: unless-stopped
    ports:
      - 80:80
      - 443:443
    volumes:
      - /home/doug/www/nginx.conf:/etc/nginx/nginx.conf
      - /home/doug/www/html:/var/www/html
      - /home/doug/.certs:/etc/nginx/certs
#    networks:
#      - cf-tunnel

#networks:
#  cf-tunnel:
#    external: true
```
