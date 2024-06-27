#!/bin/bash

#
# Copyright (c) 2024 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e

source $(dirname "$0")/lib/job_utils.sh

load_build_env

#Create Packages Directory.
mkdir -p "${PUBLISH_DIR}/logs/packages/"

# Function to copy .build and .log files from a list of directories to a target directory
copy_log_buildinfo() {
    #Change to export directory.
    package_type="$1"
    if [ ! -d "${BUILD_OUTPUT_HOME}/workspace/$package_type" ];then
         echo "Unable to find workspace, Copying *.build *.logs has failed ..."
         exit 1
    fi
    #Change to workspace directory
    cd "${BUILD_OUTPUT_HOME}/workspace/$package_type"
    # Loop through each directory to find and copy the .buildinfo and .log files
    for directory in $(find  -mindepth 1 -maxdepth 1 -type d); do
        target_directory="${PUBLISH_DIR}/logs/packages/$package_type/$directory"
        if [ ! -d "${target_directory}" ]; then
           mkdir -p "${target_directory}"
        fi
        find "$directory" -mindepth 1 -maxdepth 1 -type f \( -name '*.log' -o -name '*.build' \) -exec cp -a -t "$target_directory" {} +
    done
}

copy_log_buildinfo "std/"
copy_log_buildinfo "rt/"

