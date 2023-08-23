#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh

load_build_env

echo "BUILD_OUTPUT_HOME_URL=$BUILD_OUTPUT_HOME_URL"
echo "PUBLISH_URL=$PUBLISH_URL"
echo "BUILD_REMOTE_CLI=$BUILD_REMOTE_CLI"
