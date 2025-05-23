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
declare_job_env DOCKER_LOGIN_ATTEMPTS 3

for spec in $DOCKER_REGISTRY_LOGIN_LIST ; do
    if [[ "$(parse_docker_registry "$spec" | awk '{print $1}')" == "docker.io" ]] ; then
        info "logging in to Docker Hub DOCKER_CONFIG=$DOCKER_CONFIG"
        if ! docker login </dev/null ; then
            #docker logout || true
            login_ok=0
            attempt=2
            while true ; do
                info "logging in to Docker Hub DOCKER_CONFIG=$DOCKER_CONFIG [attempt $attempt]"
                if docker login </dev/null ; then
                    login_ok=1
                    break
                fi
                #docker logout || true
                let attempt++
                if [[ $attempt -gt $DOCKER_LOGIN_ATTEMPTS ]] ; then
                    break
                fi
                sleep 10
            done
            if [[ $login_ok -ne 1 ]] ; then
                die "failed to login to Docker Hub"
                exit 1
            fi
        fi # if ! docker login
        break
    fi
done

