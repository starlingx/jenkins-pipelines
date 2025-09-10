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
            name: 'DRY_RUN'
        )
        booleanParam (
            name: 'SHELL_XTRACE'
        )
        booleanParam (
            name: 'BUILD_ISO'
        )
    }
    stages {
        stage ("signing-preflight") {
            steps {
                // Pre-flight checks before signing process
                sh ("${Constants.SCRIPTS_DIR}/signing-preflight.sh")
            }
        }
        stage ("sign-iso") {
            steps {
                sh ("${Constants.SCRIPTS_DIR}/sign-iso.sh")
            }
        }
    }
    post {
        always {
            notAborted {
                sh ("${Constants.SCRIPTS_DIR}/archive-iso.sh")
            }
        }
        cleanup {
            cleanupPartJob()
        }
    }
}

