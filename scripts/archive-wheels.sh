#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh

require_job_env BUILD_STREAM

load_build_env

require_job_env OS_ID
require_job_env OS_CODENAME

#VERBOSE_ARG="--verbose"

mkdir -p "$BUILD_OUTPUT_HOME"

src_dir="$BUILD_HOME/workspace/std/build-wheels-$OS_ID-$OS_CODENAME-$BUILD_STREAM"
if [ ! -d $src_dir ]; then
    src_dir="$BUILD_HOME/workspace/std/build-wheels-$OS_ID-$BUILD_STREAM"
fi
dst_dir="$BUILD_OUTPUT_HOME/workspace/std/"
if [[ -d "$src_dir" ]] ; then
    mkdir -p "$dst_dir"
    safe_copy_dir $DRY_RUN_ARG $VERBOSE_ARG "$src_dir" "$dst_dir"
fi
