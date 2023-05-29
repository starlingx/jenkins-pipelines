#!/bin/bash

set -e

CONTEXT_DIR="$(dirname "$0")"
IMAGE="$(source "$CONTEXT_DIR/../../scripts/lib/job_utils.sh" && echo "$COREUTILS_DOCKER_IMG")"

docker build -t "$IMAGE" "$CONTEXT_DIR"
