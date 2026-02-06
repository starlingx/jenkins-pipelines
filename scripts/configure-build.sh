#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -x
set -e
source $(dirname "$0")/lib/job_utils.sh

load_build_env

require_job_env OS_ID
require_job_env OS_CODENAME

# Convert $TIMESTAMP to a string similar to
#   2022-09-09 14:29:05 +0000
# Accepts timestamps similar to:
#   2022-09-08_18-00-07
#   20220909T034458Z
normalize_timestamp() {
    local str="$1"
    local norm
                                    #      $1:yr       $2:mon      $3:day    $4         $5:hr       $6:min      $7:sec       $8:TZ
    str="$(echo "$str" | sed -r 's/^\s*([0-9]{4})-?([0-9]{2})-?([0-9]{2})([T_-]|\s+)([0-9]{2})-?([0-9]{2})-?([0-9]{2})\s*([zZ]|([+-][0-9]{4}))?.*$/\1-\2-\3T\5:\6:\7\8/')"
    str="$(echo "$str" | sed -r 's/([0-9])[zZ]$/\1+0000/')"
    if ! echo "$str" | grep -q -E '[+-][0-9]{4}$' ; then
        local tz_offset
        tz_offset="$(date --date="$str" '+%z')" || return 1
        str+="$tz_offset"
    fi
    date="$(date --date="$str" --utc +'%Y-%m-%d %H:%M:%S +0000')" || return 1
    echo "$date"
}

build_date="$(normalize_timestamp "$TIMESTAMP")" || exit 1


######################################################
# BUILD file
######################################################

build_info_file="$WORKSPACE_ROOT/BUILD"
release_info_file="${REPO_ROOT}/${RELEASE_INFO_FILE}"

if [[ -n "$SW_VERSION" ]] ; then
    sw_version="$SW_VERSION"
elif [[ -n "$release_info_file" ]] ; then
    sw_version=$(grep "PLATFORM_RELEASE=" "$release_info_file" | cut -d = -f 2 | tr -d '"')
    [[ -n "$sw_version" ]] || die "unable to determine SW_VERSION"
else
    die "unable to determine SW_VERSION"
fi

cat >"$build_info_file" <<_END
SW_VERSION="$sw_version"
BUILD_TARGET="Host Installer"
BUILD_TYPE="Formal"
BUILD_ID="$TIMESTAMP"
SRC_BUILD_ID="$BUILD_NUMBER"

JOB="$MASTER_JOB_NAME"
BUILD_BY="$USER"
BUILD_NUMBER="$MASTER_BUILD_NUMBER"
BUILD_HOST="$HOSTNAME"
BUILD_DATE="$build_date"
_END

notice "$build_info_file"
cat "$build_info_file"

######################################################
# stx.conf
######################################################

cd "$BUILD_HOME/repo/stx-tools"
rm -f stx.conf

# The following line breaks concurrent builds of trixie
# as down stream code will default to bullseye.  
# Why did we ever unset these variables in the first place?
# unset DEBIAN_DISTRIBUTION DEBIAN_SNAPSHOT DEBIAN_SECURITY_SNAPSHOT

source ./import-stx
stx config --add builder.myuname "$USER"
stx config --add builder.uid "$USER_ID"

if [[ -n "$OS_ID" ]] ; then
    stx config --add builder.os_id "$OS_ID"
fi
if [[ -n "$OS_CODENAME" ]] ; then
    stx config --add builder.os_codename "$OS_CODENAME"
fi
if [[ -n "$DEBIAN_DISTRIBUTION" ]] ; then
    stx config --add project.debian_distribution "$DEBIAN_DISTRIBUTION"
fi
if [[ -n "$OS_ARCH" ]] ; then
    stx config --add builder.os_arch "$OS_ARCH"
fi
if [[ -n "$BUILD_STREAM" ]] ; then
    stx config --add builder.build_stream "$BUILD_STREAM"
fi
if [[ -n "$IMAGE_PREFIX" ]] ; then
    stx config --add builder.image_prefix "$IMAGE_PREFIX"
fi
if [[ -n "$IMAGE_SUFFIX" ]] ; then
    stx config --add builder.image_suffix "$IMAGE_SUFFIX"
fi
if [[ -n "$PLATFORM_REGISTRY" ]] ; then
    stx config --add builder.platform_registry "$PLATFORM_REGISTRY"
fi
if [[ -n "$OS_VERSION" ]] ; then
    stx config --add project.debian_version "$OS_VERSION"
fi

# Embedded in ~/localrc of the build container
stx config --add project.gituser "$USER_NAME"
stx config --add project.gitemail $USER_EMAIL

# This will be included in the name of your build container and the basename for $MY_REPO_ROOT_DIR
stx config --add project.name "$PROJECT"
stx config --add project.proxy false

# debian distro & urls
if [[ -n "$DEBIAN_SNAPSHOT_TIMESTAMP" ]] ; then
    stx config --add project.debian_snapshot_timestamp "$DEBIAN_SNAPSHOT_TIMESTAMP"
fi
if [[ -n "$DEBIAN_SNAPSHOT_BASE" ]] ; then
    stx config --add project.debian_snapshot_base "$DEBIAN_SNAPSHOT_BASE"
fi
if [[ -n "$DEBIAN_SECURITY_SNAPSHOT_BASE" ]] ; then
    stx config --add project.debian_security_snapshot_base "$DEBIAN_SECURITY_SNAPSHOT_BASE"
fi
if [[ -n "$OS_MIRROR_URL" ]] ; then
    stx config --add repomgr.os_mirror_url "$OS_MIRROR_URL"
fi
if [[ -n "$OS_MIRROR_DIST_PATH" ]] ; then
    stx config --add repomgr.os_mirror_dist_path "$OS_MIRROR_DIST_PATH"
fi
if [[ -n "$LAT_MIRROR_URL" ]] ; then
    stx config --add repomgr.lat_mirror_url "$LAT_MIRROR_URL"
fi
if [[ -n "$LAT_MIRROR_LAT_PATH" ]] ; then
    stx config --add repomgr.lat_mirror_lat_path "$LAT_MIRROR_LAT_PATH"
fi

notice "$PWD/stx.conf"
cat stx.conf

######################################################
# Docker Base Image Discovery
######################################################

# Discover latest base Docker image if DOCKER_IMAGE_BASE uses 'latest' tag
# DOCKER_IMAGE_BASE is loaded into environment by load_build_env (from build.conf)
if [[ -n "$DOCKER_IMAGE_BASE" ]] ; then
    notice "Discovering base Docker image: $DOCKER_IMAGE_BASE"
    if python3 "$SCRIPTS_DIR/helpers/discover-base-build.py" "$DOCKER_IMAGE_BASE" ; then
        info "Base image discovery completed successfully"
    else
        warn "Base image discovery failed or skipped"
    fi
else
    # Clean up stale metadata when DOCKER_IMAGE_BASE is not set
    rm -f "$BUILD_HOME/DOCKER_IMAGE_BASE_INFO"
fi
