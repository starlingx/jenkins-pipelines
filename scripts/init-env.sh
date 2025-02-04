#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
SCRIPTS_DIR="$(dirname "$0")"
source "$SCRIPTS_DIR/lib/job_utils.sh"

require_job_env BUILD_HOME

info "SHELL=$SHELL"
info "BUILD_HOME=$BUILD_HOME"
info "ps"
ps -o user,group,pid,comm,etime
info "id"
id
info "ls -al /"
ls -al /
info "ls -al /localdisk"
ls -al /localdisk
info "ls -al /localdisk/designer"
ls -al /localdisk/designer
info "ls -al /localdisk/designer/jenkins"
ls -al /localdisk/designer/jenkins
info "ls -al $BUILD_HOME"
ls -al $BUILD_HOME

if [[ -d "$BUILD_HOME" ]] ; then
    info "creating $BUILD_HOME"
    mkdir -p "$BUILD_HOME"
fi

if [[ ! -f "$BUILD_HOME/build.conf" ]] ; then
    info "$BUILD_HOME/build.conf: file not found"
    info "creating $BUILD_HOME/build.conf.example"
    cp "$TEMPLATES_DIR/build.conf.example.in" "$BUILD_HOME/build.conf.example"
    info "Please use the example file as the starting point"
    exit 1
fi

load_build_config

set -x

for dir in "$BUILD_OUTPUT_ROOT" ; do
    if [[ ! -d "$dir" ]] ; then
        info "creating $dir"
        mkdir -p "$dir"
    fi
done

# Install source_me.sh to $BUILD_HOME
info "creating $BUILD_HOME/source_me.sh"
cp "$TEMPLATES_DIR/source_me.sh.in" "$BUILD_HOME/source_me.sh"
cp "$TEMPLATES_DIR/build.conf.example.in" "$BUILD_HOME/build.conf.example"

# Delete old jenkins job list
if [[ -d "$BUILD_HOME/jenkins" ]] ; then
    rm -f "$BUILD_HOME/jenkins/builds.txt"
else
    mkdir "$BUILD_HOME/jenkins"
fi

# Create dirs & symlinks
mkdir -p "$BUILD_HOME/$REPO_ROOT_SUBDIR" \
         "$BUILD_HOME/$WORKSPACE_ROOT_SUBDIR" \
         "$BUILD_HOME/aptly" \
         "$BUILD_HOME/mirrors" \
         "$BUILD_HOME/docker"

ln -sfn "$REPO_ROOT_SUBDIR" "$BUILD_HOME/repo"
ln -sfn "$WORKSPACE_ROOT_SUBDIR" "$BUILD_HOME/workspace"
