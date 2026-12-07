
pipeline {
    agent any

    environment {
        ARTIFACTORY_URL = 'http://artifactory:8082/artifactory'
        REPO = 'jenkins-artifacts'
        VERSION = '1.0.0.3'
        GIT_REPO_NAME = 'Jenkins-hello-world'
        RUN_TEST = 'true'
    }

    stages {

        // ==========================================
        // JOB 1: BUILD
        // ==========================================

        stage('Build') {
            stages {

                // ----------------------------------
                // 1. Build Metadata
                // ----------------------------------

                stage('Build Metadata') {
                    steps {
                        script {
                            env.BUILD_TIMESTAMP = sh(
                                script: "TZ=Asia/Kolkata date '+%Y.%m.%d_%H.%M'",
                                returnStdout: true
                            ).trim()

                            env.COMMIT_FULL = sh(
                                script: 'git rev-parse HEAD',
                                returnStdout: true
                            ).trim()

                            env.COMMIT_SHORT = env.COMMIT_FULL.take(7)

                            if (env.CHANGE_ID) {
                                env.ARTIFACT_FOLDER = 'PR'
                                env.BUILD_TYPE = "PR-${env.CHANGE_ID}"

                            } else if (env.BRANCH_NAME == 'main') {
                                env.ARTIFACT_FOLDER = 'master'
                                env.BUILD_TYPE = 'master'

                            } else {
                                error("Unsupported branch: ${env.BRANCH_NAME}")
                            }

                            env.ARTIFACT_NAME =
                                "${env.VERSION}_${env.BUILD_TYPE}_${env.BUILD_TIMESTAMP}_${env.COMMIT_SHORT}"

                            env.ZIP_NAME = "${env.ARTIFACT_NAME}.zip"

                            echo "Artifact: ${env.ZIP_NAME}"
                            echo "Folder: ${env.ARTIFACT_FOLDER}"
                        }
                    }
                }

                // ----------------------------------
                // 2. Check PR Test Setting
                // ----------------------------------

                stage('Check PR Test Setting') {
                    when {
                        expression {
                            return env.CHANGE_ID != null
                        }
                    }

                    steps {
                        script {
                            withCredentials([
                                usernamePassword(
                                    credentialsId: 'github-pat',
                                    usernameVariable: 'GITHUB_USERNAME',
                                    passwordVariable: 'GITHUB_TOKEN'
                                )
                            ]) {

                                env.RUN_TEST = sh(
                                    script: '''
                                        set -eu

                                        API_URL=$(printf '%s' "$CHANGE_URL" |
                                            sed -E 's#^https://github.com/([^/]+)/([^/]+)/pull/([0-9]+)/?.*$#https://api.github.com/repos/\\1/\\2/pulls/\\3#'
                                        )

                                        curl --fail --silent --show-error \
                                            -H "Authorization: Bearer $GITHUB_TOKEN" \
                                            -H "Accept: application/vnd.github+json" \
                                            "$API_URL" \
                                            -o pr.json

                                        python3 -c '
import json

with open("pr.json", "r") as file:
    pr = json.load(file)

body = pr.get("body") or ""

print("false" if "RUN_TEST=false" in body else "true")
'
                                    ''',
                                    returnStdout: true
                                ).trim()
                            }

                            echo "PR Number: ${env.CHANGE_ID}"
                            echo "RUN_TEST: ${env.RUN_TEST}"
                        }
                    }
                }

                // ----------------------------------
                // 3. Compile C Program
                // ----------------------------------

                stage('Compile C Program') {
                    steps {
                        sh '''
                            set -eu

                            gcc --version
                            gcc hello.c -o a.out

                            ./a.out
                        '''
                    }
                }

                // ----------------------------------
                // 4. Prepare Artifact Package
                // ----------------------------------

                stage('Prepare Artifact Package') {
                    steps {
                        sh '''
                            set -eu

                            rm -rf package
                            mkdir -p package

                            cp a.out "package/$ARTIFACT_NAME"

                            cat > package/manifest.json <<EOF
{
    "timestamp": "$BUILD_TIMESTAMP",
    "$GIT_REPO_NAME": {
        "commit": "$COMMIT_FULL"
    }
}
EOF

                            test -s package/manifest.json

                            cd package

                            jar --create --file "../$ZIP_NAME" \
                                "$ARTIFACT_NAME" manifest.json

                            cd ..

                            echo "Package contents:"
                            jar --list --file "$ZIP_NAME"
                        '''
                    }
                }
            }
        }

        // ==========================================
        // JOB 2: UPLOAD TO JFROG
        // ==========================================

        stage('Upload to JFrog') {
            steps {
                withCredentials([
                    usernamePassword(
                        credentialsId: 'artifactory-creds',
                        usernameVariable: 'ART_USER',
                        passwordVariable: 'ART_PASS'
                    )
                ]) {
                    sh '''
                        set -eu

                        curl --fail --silent --show-error \
                            -u "$ART_USER:$ART_PASS" \
                            -T "$ZIP_NAME" \
                            "$ARTIFACTORY_URL/$REPO/$ARTIFACT_FOLDER/$ZIP_NAME"

                        echo "Artifact uploaded successfully!"
                    '''
                }
            }
        }

        // ==========================================
        // JOB 3: AUTOMATED TESTS
        // ==========================================

        stage('Automated Tests') {
            when {
                expression {
                    return env.RUN_TEST != 'false'
                }
            }

            stages {

                // ----------------------------------
                // 1. Download Artifact from JFrog
                // ----------------------------------

                stage('Download Artifact from JFrog') {
                    steps {
                        withCredentials([
                            usernamePassword(
                                credentialsId: 'artifactory-creds',
                                usernameVariable: 'ART_USER',
                                passwordVariable: 'ART_PASS'
                            )
                        ]) {
                            sh '''
                                set -eu

                                DOWNLOAD_URL="$ARTIFACTORY_URL/$REPO/$ARTIFACT_FOLDER/$ZIP_NAME"

                                curl --fail --silent --show-error \
                                    -u "$ART_USER:$ART_PASS" \
                                    -o "$ZIP_NAME" \
                                    "$DOWNLOAD_URL"

                                echo "Artifact downloaded successfully!"
                            '''
                        }
                    }
                }

                // ----------------------------------
                // 2. Extract Artifact
                // ----------------------------------

                stage('Extract Artifact') {
                    steps {
                        sh '''
                            set -eu

                            rm -rf test-package
                            mkdir -p test-package

                            unzip -o "$ZIP_NAME" -d test-package

                            mv "test-package/$ARTIFACT_NAME" a.out

                            chmod +x a.out
                        '''
                    }
                }

                // ----------------------------------
                // 3. Run Automated Tests
                // ----------------------------------

                stage('Run Automated Tests') {
                    steps {
                        sh '''
                            set -eu

                            chmod +x tests/test_hello.sh

                            bash tests/test_hello.sh
                        '''
                    }
                }
            }
        }
    }

    // ==========================================
    // POST BUILD ACTIONS
    // ==========================================

    post {
        always {
            echo "Jenkins pipeline finished: ${currentBuild.currentResult}"
        }

        success {
            echo "Pipeline completed successfully!"
        }

        failure {
            echo "Pipeline failed. Check the stage logs."
        }
    }
}
