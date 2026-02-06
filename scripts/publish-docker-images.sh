#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh

require_job_env BUILD_HOME
require_job_env BUILD_STREAM
require_job_env TIMESTAMP

load_build_env

require_job_env OS_CODENAME
require_job_env OS_ARCH amd64

src_dir="$STX_BUILD_HOME/workspace/std/build-images"
dst_dir="$PUBLISH_DIR/outputs/docker-images"

if [[ ! -d "$src_dir" ]] ; then
    bail "$src_dir doesn't exist, exiting"
fi

mkdir -p "$dst_dir"
declare -a find_args
or=
OS_LABEL="${DOCKER_BASE_OS}-${OS_CODENAME}-${OS_ARCH}"
for os_label in $OS_LABEL distroless ; do
    find_args+=(
        $or
        "-name" "images-$os_label-$BUILD_STREAM-versioned.lst" -o
        "-name" "images-$os_label-$BUILD_STREAM-latest.lst"
    )
    or="-or"
done
if [[ ${#find_args[@]} -gt 0 ]] && [[ -d "$src_dir" ]] ; then
    notice "publishing $OS_LABEL $BUILD_STREAM docker image lists"
    for src in $(find "$src_dir" -maxdepth 1 -type f \( "${find_args[@]}" \) ) ; do
        if $DRY_RUN ; then
            info "$src => $dst_dir/"
        else
            cp -v "$src" "$dst_dir/"
        fi
    done
fi
