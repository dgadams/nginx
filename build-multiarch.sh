#!/usr/bin/env bash
set -euo pipefail

# Configuration (override via environment variables or arguments)
IMAGE_NAME="${1:-<registry>/<namespace>/<image>}"
IMAGE_TAG="${2:-latest}"
BUILDER_NAME="multiarch"
PLATFORMS="linux/amd64,linux/arm64"

if [[ "$IMAGE_NAME" == "<registry>/<namespace>/<image>" ]]; then
    echo "Usage: $0 <registry/namespace/image> [tag]"
    echo "Example: $0 ghcr.io/myuser/minimal-nginx 1.30.8"
    exit 1
fi

# 1. Create the multi-arch builder if it doesn't already exist
if ! docker buildx inspect "$BUILDER_NAME" >/dev/null 2>&1; then
    echo "Creating multi-arch builder: $BUILDER_NAME..."
    docker buildx create --name "$BUILDER_NAME" --driver docker-container --use
else
    echo "Using existing builder: $BUILDER_NAME..."
    docker buildx use "$BUILDER_NAME"
fi

# 2. Bootstrap the builder instance
docker buildx inspect --bootstrap

# 3. Build and push both AMD64 and ARM64 images
echo "Building and pushing ${IMAGE_NAME}:${IMAGE_TAG} for ${PLATFORMS}..."
docker buildx build \
    --platform "$PLATFORMS" \
    -t "${IMAGE_NAME}:${IMAGE_TAG}" \
    --push \
    .

echo "Done! Multi-arch manifest pushed to ${IMAGE_NAME}:${IMAGE_TAG}"
