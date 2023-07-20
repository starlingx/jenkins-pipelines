#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
SCRIPTS_DIR="$(dirname "$0")"
source "$SCRIPTS_DIR/lib/job_utils.sh"
load_build_config
declare_job_env DOCKER_REGISTRY_LOGIN_LIST

for spec in $DOCKER_REGISTRY_LOGIN_LIST ; do
    if [[ "$(parse_docker_registry "$spec" | awk '{print $1}')" == "docker.io" ]] ; then
        info "logging in to Docker Hub DOCKER_CONFIG=$DOCKER_CONFIG"
        docker login </dev/null
        break
    fi
done

