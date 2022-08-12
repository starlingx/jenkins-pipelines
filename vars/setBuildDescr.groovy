//
// Copyright (c) 2022 Wind River Systems, Inc.
//
// SPDX-License-Identifier: Apache-2.0
//

def call() {
    if (params.MASTER_JOB_NAME) {
        final masterBuildName = params.MASTER_JOB_NAME + ' #' + params.MASTER_BUILD_NUMBER + ' - ' + params.TIMESTAMP
        currentBuild.description = masterBuildName
    }
}
