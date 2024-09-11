// vim: syn=groovy

//
// Copyright (c) 2024 Wind River Systems, Inc.
//
// SPDX-License-Identifier: Apache-2.0
//

library "common@${params.JENKINS_SCRIPTS_BRANCH}"

setBuildDescr()

pipeline {
    agent any
    options {
        timestamps()
    }
    parameters {
        string(
            name: 'MASTER_JOB_NAME'
        )
        string(
            name: 'MASTER_BUILD_NUMBER'
        )
        string(
            name: 'JENKINS_SCRIPTS_BRANCH'
        )
        string(
            name: 'BUILD_HOME'
        )
        string(
            name: 'SW_VERSION'
        )
        string(
            name: 'PATCH_NUM'
        )
        string(
            name: 'TIMESTAMP'
        )
        booleanParam(
            name: 'SHELL_XTRACE'
        )
        booleanParam(
            name: 'DRY_RUN'
        )
        string(
            name: 'PATCH_PREVIOUS'
        )
        string(
            name: 'PATCH_TAG'
        )
    }

    stages {
        stage ("publish-patch") {
            steps {
                sh("bash ${Constants.SCRIPTS_DIR}/publish-patch.sh")
            }
        }
    }
    post {
        cleanup {
            cleanupPartJob()
        }
    }
}