#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh

load_build_env

declare_job_env EXTRA_EXPORT_DIR_CMD

WORKSPACE_EXPORT_DIR="$WORKSPACE_ROOT/export"

# create the export dir
if ! $DRY_RUN && [[ -d "$WORKSPACE_EXPORT_DIR" ]] ; then
    rm -rfv --one-file-system "$WORKSPACE_EXPORT_DIR"
fi
mkdir -p "$WORKSPACE_EXPORT_DIR"

# if a custom export command is given, run it
if [[ -n "$EXTRA_EXPORT_DIR_CMD" ]] ; then

    cmd="\
        cd \$MY_WORKSPACE/export && {
            $EXTRA_EXPORT_DIR_CMD
        }
    "

    stx_docker_cmd $DRY_RUN_ARG "$cmd"

fi

# print it
notice "export dir content follows"
ls -alR "$WORKSPACE_EXPORT_DIR"

