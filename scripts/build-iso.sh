#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh

require_job_env BUILD_HOME
require_job_env BUILD_ISO

load_build_env

$BUILD_ISO || bail "BUILD_ISO=false, bailing out"

if [[ -n "$SIGNING_SERVER" ]] ; then
    notice "preparing secureboot signatures"
    stx_docker_cmd $DRY_RUN_ARG "SIGNING_SERVER=${SIGNING_USER:-signing}@${SIGNING_SERVER} PATH=\$MY_REPO/build-tools:\$PATH sign-secure-boot_debian"
fi

notice "building STD ISO"
stx_docker_cmd $DRY_RUN_ARG "build-image"
