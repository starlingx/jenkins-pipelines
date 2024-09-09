#!/bin/bash

#
# Copyright (c) 2022 Wind River Systems, Inc.
#
# SPDX-License-Identifier: Apache-2.0
#

set -e
source $(dirname "$0")/lib/job_utils.sh

require_job_env BUILD_HOME
load_build_env
require_job_env BUILDER_POD_STARTUP_TIMEOUT

set -x
stx control stop
stx config --upgrade
### There is a timeout of 5 minutes on the --wait parameter 
stx control start --wait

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
