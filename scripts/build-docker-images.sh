#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh
source $(dirname "$0")/lib/retries.sh

require_job_env BUILD_HOME
require_job_env DRY_RUN
require_job_env USE_DOCKER_CACHE
require_job_env BUILD_DOCKER_BASE_IMAGE
require_job_env BUILD_STREAM stable
require_job_env PUSH_DOCKER_IMAGES
declare_job_env DOCKER_IMAGE_LIST
declare_job_env DOCKER_IMAGE_BASE

load_build_env

require_job_env OS_ID
require_job_env OS_CODENAME
require_job_env OS_ARCH amd64
require_job_env DOCKER_BASE_OS
require_job_env DOCKER_OS_LIST
declare_job_env DOCKER_BASE_OS_LEGACY

# Backward compatibility for folks with old configs.
# Remove, or convert to bail/die after sufficient time has passed.
if [[ -z "$BUILD_BRANCH_FOR_IMAGE_TAG" ]] ; then
    BUILD_BRANCH_FOR_IMAGE_TAG="${BUILD_BRANCH/#r\//rc-}"
    BUILD_BRANCH_FOR_IMAGE_TAG="${BUILD_BRANCH_FOR_IMAGE_TAG/#f\//f-}"
fi

if [[ -z "$BASE_IMAGE_TAG_PREFIX" ]] ; then
    BASE_IMAGE_TAG_PREFIX="$BUILD_BRANCH_FOR_IMAGE_TAG"
fi

HOST_WORKSPACE="$BUILD_HOME/workspace"

wheels_dir="std/build-wheels-$OS_ID-$OS_CODENAME-$BUILD_STREAM"
if [[ ! -d $HOST_WORKSPACE/$wheels_dir ]] ; then
    wheels_dir="std/build-wheels-$OS_ID-$BUILD_STREAM"
fi
wheels_file="$wheels_dir/stx-$DOCKER_BASE_OS-$BUILD_STREAM-wheels.tar"

#require_file "$HOST_WORKSPACE/$wheels_file"

declare -a cmd=(
    "./build-stx-images.sh"
    "--os=$OS_ID"
    "--os-codename=$OS_CODENAME"
    "--os-arch=$OS_ARCH"
    "--os-label=${DOCKER_BASE_OS}-${OS_CODENAME}-${OS_ARCH}"
    "--attempts=$DOCKER_BUILD_RETRY_COUNT"
    "--retry-delay=$DOCKER_BUILD_RETRY_DELAY"
    "--stream=$BUILD_STREAM"
    "--version=$TIMESTAMP"
    "--prefix=${BUILD_BRANCH_FOR_IMAGE_TAG}"
    "--user=$DOCKER_REGISTRY_ORG"
    "--latest"
)

# Add --os-label-legacy if specified
if [[ -n "$DOCKER_BASE_OS_LEGACY" ]] ; then
    cmd+=("--os-label-legacy=$DOCKER_BASE_OS_LEGACY")
fi

# Use resolved DOCKER_IMAGE_BASE if discovery ran, otherwise use original from build.conf
if [[ -f "$BUILD_HOME/DOCKER_IMAGE_BASE_INFO" ]] ; then
    source "$BUILD_HOME/DOCKER_IMAGE_BASE_INFO"
fi

# Base image provided by build parameter
if [[ -n "$DOCKER_IMAGE_BASE" ]] ; then
    cmd+=("--base=$DOCKER_IMAGE_BASE")
elif $BUILD_DOCKER_BASE_IMAGE ; then
    base_image_tag="${BASE_IMAGE_TAG_PREFIX}-${OS_CODENAME}-${OS_ARCH}-${BUILD_STREAM}-$TIMESTAMP"
    docker_base_image="$DOCKER_REGISTRY_ORG/stx-$DOCKER_BASE_OS:$base_image_tag"
    if [[ -n "$DOCKER_REGISTRY" ]] ; then
        docker_base_image="$DOCKER_REGISTRY/$docker_base_image"
    fi
    cmd+=("--base=$docker_base_image")
    cmd+=("--no-pull-base")
fi

if [[ -n "$DOCKER_REGISTRY" ]] ; then
    cmd+=("--registry=$DOCKER_REGISTRY")
fi

if [[ -f "$WORKSPACE_ROOT/$wheels_file" ]] ; then
    cmd+=("--wheels=\$MY_WORKSPACE/$wheels_file")
fi

if [[ "$USE_DOCKER_CACHE" == true ]] ; then
    cmd+=("--cache")
fi

# add --only if $DOCKER_IMAGE_LIST contains anything
if [[ -n "$DOCKER_IMAGE_LIST" ]] ; then
    comma=
    only=
    for img in $(echo "$DOCKER_IMAGE_LIST" | sed 's/[,;]+/ /g') ; do
        [[ -n "$img" ]] || continue
        only+="${only}${comma}${img}"
        comma=","
    done
    if [[ -n "$only" ]] ; then
        cmd+=("--only=$only")
    fi
fi

# build-stx-base.sh can only push to one repo. We will push to any
# additional repos manually.
if $PUSH_DOCKER_IMAGES ; then
    cmd+=("--push")
fi

# Usage: retag_and_push $IMAGE_LIST_FILE
retag_and_push() {
    if [[ -n "$EXTRA_REGISTRY_PREFIX_LIST" ]] ; then
        local list_file="$1"
        local src_img
        for src_img in $(grep -E -v '^\s*(#.*)?$' $list_file) ; do
            local reg_prefix base_img
            base_img="${src_img#$DOCKER_REGISTRY/$DOCKER_REGISTRY_ORG}"
            if [[ "$base_img" == "$src_img" ]] ; then
                die "$list_file: unexpected image \"$src_img\""
            fi
            for reg_prefix in $EXTRA_REGISTRY_PREFIX_LIST ; do
                local dst_img="$(echo "${reg_prefix}/$base_img" | sed 's!//*!/!g')"
                stx_docker_cmd $DRY_RUN_ARG "docker tag $src_img $dst_img"
                with_retries -d "$DOCKER_BUILD_RETRY_DELAY" "$DOCKER_BUILD_RETRY_COUNT" stx_docker_cmd $DRY_RUN_ARG "docker push $dst_img"
            done
        done
    fi
}

# build them
lists_dir="$HOST_WORKSPACE/std/build-images"
OS_LABEL="${DOCKER_BASE_OS}-${OS_CODENAME}-${OS_ARCH}"
versioned_list_file="$lists_dir/images-$OS_LABEL-$BUILD_STREAM-versioned.lst"
latest_list_file="$lists_dir/images-$OS_LABEL-$BUILD_STREAM-latest.lst"
declare -a all_list_files=("$versioned_list_file" "$latest_list_file")

# Include legacy record files only when legacy tags are generated
if [[ -n "$DOCKER_BASE_OS_LEGACY" || ( "$OS_CODENAME" == "bullseye" && "$OS_ARCH" == "amd64" ) ]]; then
    OS_LABEL_LEGACY="${DOCKER_BASE_OS_LEGACY:-${DOCKER_BASE_OS}}"
    versioned_list_file_legacy="$lists_dir/images-$OS_LABEL_LEGACY-$BUILD_STREAM-versioned.lst"
    latest_list_file_legacy="$lists_dir/images-$OS_LABEL_LEGACY-$BUILD_STREAM-latest.lst"
    all_list_files+=("$versioned_list_file_legacy" "$latest_list_file_legacy")
fi
rm -rf --one-file-system "$lists_dir"
mkdir -p "$lists_dir"
failed=0

touch "${all_list_files[@]}"
for os in $(echo $DOCKER_OS_LIST | sed 's/,/ /g') ; do

    # save list files because build script truncates them under some circumstances
    for list_file in "${all_list_files[@]}" ; do
        mv "${list_file}" "${list_file}.save"
    done

    notice "building $BUILD_STREAM $os images"
    $DRY_RUN || rm -f "${all_list_files[@]}"
    if ! stx_docker_cmd $DRY_RUN_ARG "cd \$MY_REPO/build-tools/build-docker-images && ${cmd[*]} --os=$os" ; then
        failed=1
    fi
    if $PUSH_DOCKER_IMAGES ; then
        for list_file in "${all_list_files[@]}" ; do
            if [[ -f "$list_file" ]] ; then
                retag_and_push "$list_file"
            fi
        done
    fi

    # append + restore list files
    for list_file in "${all_list_files[@]}" ; do
        if [[ -f "$list_file" ]] ; then
            cat "$list_file" >>"${list_file}.save"
        fi
        mv "${list_file}.save" "${list_file}"
    done

done

if [[ $failed -eq 1 ]] ; then
    error "one or more images failed to build, see output above"
    exit 1
fi

notice "all images built successfully"
find "$lists_dir" -mindepth 1 -maxdepth 1 -name "images-*.lst" -type f -not -empty
