# PHP Hello World

A simple PHP HTTP server for testing lyngpacks.

## Build

### Standard Build (Linux)

```bash
docker run --rm \
  -v "$(pwd):/workspace/source:ro" \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v ~/.docker/config.json:/root/.docker/config.json:ro \
  -e OUTPUT_IMAGE=php-hello-world:local \
  lyngbak/lyngpacks:local
```

### Standard Build (Mac)

```bash
docker run --rm \
  -v "$(pwd):/workspace/source:ro" \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -e OUTPUT_IMAGE=php-hello-world:local \
  -e ARCH=arm64 \
  lyngbak/lyngpacks:local
```

> **Note:** PHP uses FrankenPHP which does not support DHI (Docker Hardened Images).

## Run

```bash
docker run -p 5000:5000 php-hello-world:local
```

Visit http://localhost:5000
