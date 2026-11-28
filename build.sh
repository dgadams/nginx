#!/usr/bin/env bash
#
# Build the nginx image for linux/amd64 and linux/arm64 with buildx.
#
# Usage:
#   ./build.sh                 build both architectures and push
#   ./build.sh --load arm64    build one architecture into the local daemon
#   ./build.sh --no-push       build both, keep result in build cache only
#   ./build.sh --binfmt        install QEMU emulators first (one-time)
#
# Environment overrides:
#   IMAGE     image name        (default: dgadams/nginx)
#   TAG       image tag         (default: latest)
#   BUILDER   buildx builder    (default: multiarch)
#   DOCKERFILE                  (default: Dockerfile)

set -euo pipefail

IMAGE="${IMAGE:-dgadams/nginx}"
BUILDER="${BUILDER:-multiarch}"
DOCKERFILE="${DOCKERFILE:-Dockerfile}"
PLATFORMS="linux/amd64,linux/arm64"

TAG="${TAG:-latest}"

ACTION="--push"
INSTALL_BINFMT=0

while [ $# -gt 0 ]; do
    case "$1" in
        --push)    ACTION="--push" ;;
        --no-push) ACTION="" ;;
        --binfmt)  INSTALL_BINFMT=1 ;;
        --load)
            # --load only supports a single platform.
            [ $# -ge 2 ] || { echo "--load needs amd64 or arm64" >&2; exit 1; }
            case "$2" in
                amd64|arm64) PLATFORMS="linux/$2" ;;
                *) echo "Unsupported arch: $2" >&2; exit 1 ;;
            esac
            ACTION="--load"
            shift
            ;;
        -h|--help)
            sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
    shift
done

# Install QEMU emulators so the non-native architecture can be built.
if [ "${INSTALL_BINFMT}" -eq 1 ]; then
    docker run --privileged --rm tonistiivi/binfmt --install all
fi

# Create the multi-platform builder once; reuse it afterwards.
if ! docker buildx inspect "${BUILDER}" >/dev/null 2>&1; then
    docker buildx create --name "${BUILDER}" --driver docker-container
fi
docker buildx inspect "${BUILDER}" --bootstrap >/dev/null

echo "Building ${IMAGE}:${TAG} for ${PLATFORMS}"

# ${ACTION} is intentionally unquoted so an empty value adds no argument.
# shellcheck disable=SC2086
docker buildx build \
    --builder "${BUILDER}" \
    --platform "${PLATFORMS}" \
    --file "${DOCKERFILE}" \
    --tag "${IMAGE}:${TAG}" \
    ${ACTION} \
    .