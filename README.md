# nginx small build
This is a small 10.7MB image of nginx web server.
## Notes:
- Built on an debian-slim linux.
    - Many unneeded libraries and files are removed to shrink the footprint.
- Build this with "docker buildx build -t nginx ."
- Pulls the nginx runtime from debian apt sources.
- Only 1MB smaller than nginx:alpine-slim

## Usage:
I generally run this with a docker compose file:
```
name: nginx
services:
  nginx:
    container_name: web-server
    image: dgadams/nginx
#   image: nginx:alpine-slim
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