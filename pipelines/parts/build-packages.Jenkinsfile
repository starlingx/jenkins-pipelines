// vim: syn=groovy

//
// Copyright (c) 2022 Wind River Systems, Inc.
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
        string (
            name: 'MASTER_JOB_NAME'
        )
        string (
            name: 'MASTER_BUILD_NUMBER'
        )
        string (
            name: 'JENKINS_SCRIPTS_BRANCH'
        )
        string (
            name: 'BUILD_HOME'
        )
        string (
            name: 'TIMESTAMP'
        )
        string (
            name: 'PUBLISH_TIMESTAMP'
        )
        booleanParam (
            name: 'PKG_REUSE'
        )
        booleanParam (
            name: 'DRY_RUN'
        )
        booleanParam (
            name: 'SHELL_XTRACE'
        )
        booleanParam (
            name: 'BUILD_PACKAGES'
        )
        string (
            name: 'BUILD_PACKAGES_LIST'
        )
        booleanParam (
            name: 'BUILD_RT'
        )
        booleanParam (
            name: 'CLEAN_PACKAGES'
        )
        booleanParam (
            name: 'BUILD_ISO'
        )
        string(
            name: 'STX_SHARED_SOURCE'
        )
        string(
            name: 'STX_SHARED_REPO'
        )
        booleanParam(
            name: 'PATCH_BUILD',
            defaultValue: false,
            description: "Identify if we are building a patch." +
            "As we use the same sub-jobs than the usual build we need to know when we are creating a patch."
        )
    }

    stages {
        stage ("build-packages") {
            steps {
                sh ("${Constants.SCRIPTS_DIR}/build-packages.sh")
            }
        }
    }
    post {
        always {
            notAborted {
                sh ("${Constants.SCRIPTS_DIR}/archive-packages.sh")
            }
        }
        cleanup {
            cleanupPartJob()
        }
    }
}
