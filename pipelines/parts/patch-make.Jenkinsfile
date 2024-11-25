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
        booleanParam(
            name: 'SIGN_PATCH'
        )
        string (
            name: 'BUILD_HOME'
        )
        string(
            name: 'CUSTOM_PATCH_RECIPE',
            description: "Allow you to specify the path to a custom patch recipe to be used when creating the patch.",
            defaultValue: ""
        )
        string(
            name: 'PATCH_NAME',
            description: "Allow you to specify a custom patch name for the .patch file.",
            defaultValue: ""
        )
    }
    stages {
        stage("patch-make") {
            steps {
                sh("bash ${Constants.SCRIPTS_DIR}/patch-make.sh")
            }
        }
    }
    post {
        cleanup {
            cleanupPartJob()
        }
    }
}
