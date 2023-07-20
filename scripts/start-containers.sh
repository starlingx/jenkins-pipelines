#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh

require_job_env BUILD_HOME
require_job_env REBUILD_BUILDER_IMAGES
require_job_env USE_DOCKER_CACHE

set -x
load_build_env

# Check whether we need to login to docker hub
dockerhub_login=
for spec in $DOCKER_REGISTRY_LOGIN_LIST ; do
    if [[ "$(parse_docker_registry "$spec" | awk '{print $1}')" == "docker.io" ]] ; then
        dockerhub_login="--dockerhub-login"
        break
    fi
done

# start containers
if $BUILDER_USE_DOCKER_CACHE ; then
    cache_opts="--cache"
fi
if $REBUILD_BUILDER_IMAGES ; then
    notice "rebuilding & starting containers"
    ./stx-init-env --rebuild $cache_opts $dockerhub_login
else
    notice "rebuilding containers"
    bash ./stx-init-env $cache_opts $dockerhub_login
fi

# wait for startup
notice "waiting for containers to startup ($BUILDER_POD_STARTUP_TIMEOUT seconds)"
let deadline="$(date '+%s')+$BUILDER_POD_STARTUP_TIMEOUT"
while [[ "$(stx control status | grep -i running | wc -l)" -lt 6 ]] ; do
    if [[ "$(date '+%s')" -ge $deadline ]] ; then
        die "pods didn't start up after $BUILDER_POD_STARTUP_TIMEOUT second(s)"
    fi
    sleep 10
done
stx control status

# Add ssh access key to signing server
if [ -f ~/.ssh/id_rsa ]; then
    notice "Registering signing server access key"
    stx control keys-add --key-type=signing-server --key=~/.ssh/id_rsa
else
    notice "Signing server access key not found"
fi

# finish setup
stx build prepare

# workaround for: https://bugs.launchpad.net/starlingx/+bug/1981094
stx shell -c 'sudo mkdir -p /var/cache/apt/archives/partial && sudo chmod +rx /var/cache/apt/archives/partial'
