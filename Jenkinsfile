pipeline {
    agent any

    environment {
        ARTIFACTORY_URL = 'http://artifactory:8082/artifactory'
        REPO            = 'jenkins-artifacts'
        VERSION         = '1.0.0.3'
        GIT_REPO_NAME   = 'Jenkins-hello-world'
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
                            // Default: Boolean true (stored as environment text)
                            env.TEST_RUN = 'true'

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
                                env.ARTIFACT_FOLDER = "PR-${env.CHANGE_ID}"
                                env.BUILD_TYPE      = "PR-${env.CHANGE_ID}"
                            } else if (env.BRANCH_NAME == 'main') {
                                env.ARTIFACT_FOLDER = 'master'
                                env.BUILD_TYPE      = 'master'
                            } else {
                                error("Unsupported branch: ${env.BRANCH_NAME}")
                            }

                            env.ARTIFACT_NAME = "${env.VERSION}_${env.BUILD_TYPE}_${env.BUILD_TIMESTAMP}_${env.COMMIT_SHORT}"
                            env.ZIP_NAME      = "${env.ARTIFACT_NAME}.zip"

                            echo "Commit: ${env.COMMIT_FULL}"
                            echo "Artifact: ${env.ZIP_NAME}"
                            echo "Folder: ${env.ARTIFACT_FOLDER}"
                            echo "Default TEST_RUN: ${env.TEST_RUN.toBoolean()}"
                        }
                    }
                }

                // ----------------------------------
                // 2. Check PR Test Setting
                // ----------------------------------
                stage('Check PR Test Setting') {
                    when {
                        expression {
                            return env.CHANGE_ID != null &&
                                   !env.CHANGE_ID.trim().isEmpty()
                        }
                    }

                    steps {
                        script {
                            if (!env.CHANGE_URL) {
                                error("CHANGE_URL is not set for PR #${env.CHANGE_ID}")
                            }

                            def detectedTestRun = ''

                            withCredentials([
                                usernamePassword(
                                    credentialsId: 'github-pat',
                                    usernameVariable: 'GITHUB_USERNAME',
                                    passwordVariable: 'GITHUB_TOKEN'
                                )
                            ]) {
                                detectedTestRun = sh(
                                    script: '''
                                        set -eu

                                        # ----------------------------------
                                        # Generate GitHub API URL
                                        # ----------------------------------
                                        API_URL=$(printf '%s' "$CHANGE_URL" |
                                            sed -E 's#^https://github[.]com/([^/]+)/([^/]+)/pull/([0-9]+)/?.*$#https://api.github.com/repos/\\1/\\2/pulls/\\3#')

                                        case "$API_URL" in
                                            https://api.github.com/repos/*/*/pulls/*)
                                                ;;
                                            *)
                                                echo "ERROR: Invalid GitHub PR URL" >&2
                                                exit 1
                                                ;;
                                        esac

                                        echo "PR Number: $CHANGE_ID" >&2
                                        echo "GitHub API URL: $API_URL" >&2

                                        # ----------------------------------
                                        # Fetch PR Details
                                        # ----------------------------------
                                        rm -f pr.json

                                        HTTP_CODE=$(curl -sS \
                                            -w '%{http_code}' \
                                            -H "Authorization: Bearer $GITHUB_TOKEN" \
                                            -H "Accept: application/vnd.github+json" \
                                            -H "X-GitHub-Api-Version: 2022-11-28" \
                                            "$API_URL" \
                                            -o pr.json)

                                        echo "GitHub API HTTP Status: $HTTP_CODE" >&2

                                        if [ "$HTTP_CODE" != "200" ]; then
                                            python3 - "$HTTP_CODE" <<'PY'
import json
import sys

http_code = sys.argv[1]
message = ""

try:
    with open("pr.json", "r", encoding="utf-8") as f:
        data = json.load(f)
    message = data.get("message", "")
except Exception:
    pass

print(
    f"ERROR: GitHub API request failed with HTTP {http_code}: {message}",
    file=sys.stderr
)
PY
                                            exit 1
                                        fi

                                        # ----------------------------------
                                        # Parse PR Description
                                        # ----------------------------------
                                        python3 - "$CHANGE_ID" <<'PY'
import json
import re
import sys

expected_pr = str(sys.argv[1]).strip()

with open("pr.json", "r", encoding="utf-8") as f:
    pr = json.load(f)

# Verify PR number
actual_pr = str(pr.get("number", "")).strip()

if actual_pr != expected_pr:
    print(
        f"ERROR: PR number mismatch. Expected {expected_pr}, got {actual_pr}",
        file=sys.stderr
    )
    sys.exit(1)

# Read PR information
title = pr.get("title") or ""
raw_body = pr.get("body")

body_state = (
    "null" if raw_body is None
    else "empty" if not raw_body.strip()
    else "populated"
)

print(f"PR Title: {title}", file=sys.stderr)
print(f"PR Body State: {body_state}", file=sys.stderr)

# Normalize line endings without escape sequences
cleaned = (raw_body or "").replace(chr(13), "")

# Ignore fenced code blocks
cleaned = re.sub(r"```.*?```", "", cleaned, flags=re.DOTALL)
cleaned = re.sub(r"~~~.*?~~~", "", cleaned, flags=re.DOTALL)

# Ignore inline code
cleaned = re.sub(r"`[^`]*`", "", cleaned)

# Match standalone TEST_RUN setting
# Supports:
# TEST_RUN=false
# TEST_RUN = false
# TEST_RUN: false
# - TEST_RUN=false
# - TEST_RUN: false
# Case-insensitive matching

pattern = re.compile(
    r"^[ \t]*(?:-[ \t]*)?TEST_RUN[ \t]*[:=][ \t]*(true|false)[ \t]*$",
    re.IGNORECASE
)

matches = []

for line in cleaned.splitlines():
    match = pattern.match(line)
    if match:
        matches.append(match.group(1).lower())

# Use the last valid setting
if matches:
    result = matches[-1]
    print(f"Detected PR Setting: {result}", file=sys.stderr)
else:
    result = "true"
    print("No TEST_RUN setting found. Defaulting to true.", file=sys.stderr)

# Only print the final value to stdout
print(result)
PY
                                    ''',
                                    returnStdout: true
                                ).trim()
                            }

                            // ----------------------------------
                            // Validate and Assign TEST_RUN
                            // ----------------------------------
                            if (!(detectedTestRun in ['true', 'false'])) {
                                error("Invalid TEST_RUN value returned: '${detectedTestRun}'")
                            }

                            env.TEST_RUN = detectedTestRun

                            // Convert environment string to Groovy Boolean
                            boolean testRunBoolean = env.TEST_RUN.toBoolean()

                            echo "PR Number: ${env.CHANGE_ID}"
                            echo "Final TEST_RUN: ${testRunBoolean}"
                        }
                    }
                }

                // ----------------------------------
                // 3. Resolve Third-party Static Library
                // ----------------------------------
                stage('Resolve Third-party Static Library') {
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

                                echo "Initializing thirdparty submodule..."
                                git submodule sync --recursive
                                git submodule update --init --recursive

                                # Read the exact gitlink SHA recorded by this build's checkout.
                                PR_THIRDPARTY_COMMIT=$(git ls-tree HEAD thirdparty | awk '{print $3}')
                                if [ -z "$PR_THIRDPARTY_COMMIT" ]; then
                                    echo "ERROR: Could not find thirdparty submodule entry in HEAD."
                                    exit 1
                                fi

                                # Fetch the latest main branch, then read its recorded submodule SHA.
                                git fetch origin +refs/heads/main:refs/remotes/origin/main
                                MAIN_THIRDPARTY_COMMIT=$(git ls-tree refs/remotes/origin/main thirdparty | awk '{print $3}')
                                if [ -z "$MAIN_THIRDPARTY_COMMIT" ]; then
                                    echo "ERROR: Could not find thirdparty submodule entry on origin/main."
                                    exit 1
                                fi

                                echo "Build checkout thirdparty SHA: $PR_THIRDPARTY_COMMIT"
                                echo "Latest main thirdparty SHA:    $MAIN_THIRDPARTY_COMMIT"

                                # Save the exact submodule commit for manifest generation.
                                echo "$PR_THIRDPARTY_COMMIT" > thirdparty_commit.txt

                                LIBRARY_URL="$ARTIFACTORY_URL/$REPO/thirdparty-libraries/$PR_THIRDPARTY_COMMIT/thirdparty.a"
                                mkdir -p build
                                rm -f build/thirdparty.a

                                # Reuse a matching library only when the submodule SHA matches main.
                                if [ "$PR_THIRDPARTY_COMMIT" = "$MAIN_THIRDPARTY_COMMIT" ]; then
                                    echo "Submodule SHA matches latest main. Checking JFrog for cached library..."

                                    HTTP_CODE=$(curl --silent --show-error \
                                        -u "$ART_USER:$ART_PASS" \
                                        -w '%{http_code}' \
                                        -o build/thirdparty.a \
                                        "$LIBRARY_URL" || true)

                                    if [ "$HTTP_CODE" = "200" ] && [ -s build/thirdparty.a ]; then
                                        echo "Matching static library found in JFrog. Reusing it."
                                    elif [ "$HTTP_CODE" = "404" ]; then
                                        echo "Matching library is missing from JFrog. Building it now."
                                        rm -f build/thirdparty.a
                                        gcc -c thirdparty/file2.c -o build/file2.o
                                        ar rcs build/thirdparty.a build/file2.o
                                        curl --fail --silent --show-error \
                                            -u "$ART_USER:$ART_PASS" \
                                            -T build/thirdparty.a \
                                            "$LIBRARY_URL"
                                        echo "New static library uploaded to JFrog."
                                    else
                                        echo "ERROR: JFrog download failed (HTTP $HTTP_CODE)." >&2
                                        rm -f build/thirdparty.a
                                        exit 1
                                    fi
                                else
                                    echo "Submodule SHA differs from latest main. Building a new static library."
                                    gcc -c thirdparty/file2.c -o build/file2.o
                                    ar rcs build/thirdparty.a build/file2.o
                                    curl --fail --silent --show-error \
                                        -u "$ART_USER:$ART_PASS" \
                                        -T build/thirdparty.a \
                                        "$LIBRARY_URL"
                                    echo "New static library uploaded to JFrog."
                                fi

                                test -s build/thirdparty.a
                                echo "Resolved library:"
                                ls -lh build/thirdparty.a
                            '''
                        }
                    }
                }

                // ----------------------------------
                // 4. Compile and Run C Program
                // ----------------------------------
                stage('Compile C Program') {
                    steps {
                        sh '''
                            set -eu

                            gcc --version
                            gcc hello.c -Ithirdparty build/thirdparty.a -o a.out

                            ./a.out
                        '''
                    }
                }

                // ----------------------------------
                // 5. Prepare Artifact Package
                // ----------------------------------
                stage('Prepare Artifact Package') {
                    steps {
                        sh '''
                            set -eu

                            rm -rf package
                            mkdir -p package

                            cp a.out package/a.out
                            THIRDPARTY_COMMIT=$(cat thirdparty_commit.txt)

                            cat > package/manifest.json <<EOF
{
    "timestamp": "$BUILD_TIMESTAMP",
    "$GIT_REPO_NAME": {
        "commit": "$COMMIT_FULL"
    },
    "third-party": {
        "commit": "$THIRDPARTY_COMMIT"
    }
}
EOF

                            test -s package/manifest.json

                            cd package
                            jar --create --file "../$ZIP_NAME" a.out manifest.json
                            cd ..

                            echo "Package contents:"
                            jar --list --file "$ZIP_NAME"
                        '''
                    }
                }
            }

            post {
                success {
                    publishChecks(
                        name: 'Jenkins / Build',
                        title: 'Build Successful',
                        summary: 'C application linked with the resolved third-party static library; ZIP package created successfully.',
                        status: 'COMPLETED',
                        conclusion: 'SUCCESS',
                        detailsURL: env.BUILD_URL
                    )
                }

                failure {
                    publishChecks(
                        name: 'Jenkins / Build',
                        title: 'Build Failed',
                        summary: 'Build or artifact packaging failed.',
                        status: 'COMPLETED',
                        conclusion: 'FAILURE',
                        detailsURL: env.BUILD_URL
                    )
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
                            "$ARTIFACTORY_URL/$REPO/application-builds/$ARTIFACT_FOLDER/$ZIP_NAME"

                        echo "Artifact uploaded successfully!"
                    '''
                }

                // Display Artifactory link on Jenkins build status page
                script {
                    def artifactUrl =
                        "http://localhost:8082/ui/repos/tree/General/${REPO}/application-builds/${ARTIFACT_FOLDER}/${ZIP_NAME}"

                    currentBuild.description =
                        "<a href='${artifactUrl}' target='_blank'>View Artifact in Artifactory</a>"
                }
            }

            post {
                success {
                    publishChecks(
                        name: 'Jenkins / Upload Artifact',
                        title: 'Artifact Upload Successful',
                        summary: 'Application ZIP uploaded to JFrog application-builds successfully.',
                        status: 'COMPLETED',
                        conclusion: 'SUCCESS',
                        detailsURL: env.BUILD_URL
                    )
                }

                failure {
                    publishChecks(
                        name: 'Jenkins / Upload Artifact',
                        title: 'Artifact Upload Failed',
                        summary: 'Failed to upload the artifact to JFrog.',
                        status: 'COMPLETED',
                        conclusion: 'FAILURE',
                        detailsURL: env.BUILD_URL
                    )
                }
            }
        }

        // ==========================================
        // JOB 3: AUTOMATED TESTS
        // ==========================================
        stage('Automated Tests') {
            when {
                expression {
                    // Convert String to actual Boolean
                    return env.TEST_RUN.toBoolean()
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

                                DOWNLOAD_URL="$ARTIFACTORY_URL/$REPO/application-builds/$ARTIFACT_FOLDER/$ZIP_NAME"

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

                            test -s test-package/a.out
                            test -s test-package/manifest.json

                            mv test-package/a.out a.out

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

            post {
                success {
                    publishChecks(
                        name: 'Jenkins / Automated Tests',
                        title: 'Automated Tests Successful',
                        summary: 'Automated tests completed successfully.',
                        status: 'COMPLETED',
                        conclusion: 'SUCCESS',
                        detailsURL: env.BUILD_URL
                    )
                }

                failure {
                    publishChecks(
                        name: 'Jenkins / Automated Tests',
                        title: 'Automated Tests Failed',
                        summary: 'One or more automated tests failed.',
                        status: 'COMPLETED',
                        conclusion: 'FAILURE',
                        detailsURL: env.BUILD_URL
                    )
                }
            }
        }
    }

    // ==========================================
    // POST BUILD ACTIONS + PR EMAIL NOTIFICATION
    // ==========================================
    post {
        always {
            echo 'Pipeline execution completed.'

            script {
                // Publish the skipped-tests check only when TEST_RUN was initialized.
                if (env.CHANGE_ID && env.TEST_RUN?.toBoolean() == false) {
                    try {
                        publishChecks(
                            name: 'Jenkins / Automated Tests',
                            title: 'Automated Tests Skipped',
                            summary: 'Tests were skipped because TEST_RUN=false was specified in the PR description.',
                            status: 'COMPLETED',
                            conclusion: 'SKIPPED',
                            detailsURL: env.BUILD_URL
                        )
                    } catch (Exception checkError) {
                        echo "WARNING: Could not publish skipped-tests check: ${checkError.message}"
                    }
                }

                // Send notifications only for pull-request builds.
                if (env.CHANGE_ID && !env.CHANGE_ID.trim().isEmpty()) {
                    try {
                        // Get the latest commit's committer email.
                        // %ce is the committer email (not the author email).
                        def latestCommitInfo = sh(
                            script: "git log -1 --format='%H%x09%ce'",
                            returnStdout: true
                        ).trim().split('\\t', 2)

                        if (latestCommitInfo.length < 2 || !latestCommitInfo[0]) {
                            error('Could not read the latest commit information from the PR checkout.')
                        }

                        env.NOTIFY_COMMIT_SHA = latestCommitInfo[0].trim()
                        def committerEmail = latestCommitInfo[1].trim()

                        // Read the repository owner's email from the tracked .repoowner file.
                        def repoOwnerEmail = ''
                        if (fileExists('.repoowner')) {
                            repoOwnerEmail = readFile('.repoowner')
                                .readLines()
                                .collect { it.trim() }
                                .find { it && !it.startsWith('#') } ?: ''
                        } else {
                            echo "WARNING: .repoowner file was not found in the workspace."
                        }

                        // Add committer and repository owner, removing duplicate addresses.
                        def recipientsByEmail = [:]
                        def addRecipient = { String candidateEmail ->
                            def cleanEmail = candidateEmail?.trim()
                            if (cleanEmail && cleanEmail ==~ /(?i)^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$/) {
                                def normalizedEmail = cleanEmail.toLowerCase()
                                if (!recipientsByEmail.containsKey(normalizedEmail)) {
                                    recipientsByEmail[normalizedEmail] = cleanEmail
                                }
                            } else if (cleanEmail) {
                                echo "WARNING: Ignoring invalid email address: ${cleanEmail}"
                            }
                        }

                        addRecipient(committerEmail)
                        addRecipient(repoOwnerEmail)

                        def recipients = recipientsByEmail.values().join(',')

                        if (!recipients) {
                            echo 'WARNING: No valid notification recipients were found. No email was sent.'
                        } else {
                            def finalStatus = currentBuild.currentResult ?: 'UNKNOWN'
                            def failureDetails = ''

                            if (finalStatus == 'FAILURE') {
                                // Email-ext expands this token into the last 60 console-log lines.
                                failureDetails = '''
Failure details (last 60 console lines):
${BUILD_LOG, maxLines=60, escapeHtml=false}
'''
                            } else {
                                failureDetails = 'Failure details: Not applicable.'
                            }

                            def emailSubject = "[Jenkins] ${finalStatus}: ${env.GIT_REPO_NAME} PR #${env.CHANGE_ID}"
                            def emailBody = """Hello,

The Jenkins pipeline for the following Pull Request has completed.

Repository: ${env.GIT_REPO_NAME}
PR Number: #${env.CHANGE_ID}
Latest Committer Email: ${committerEmail ?: 'Not available'}
Repository Owner Email: ${repoOwnerEmail ?: 'Not available'}
Pipeline Status: ${finalStatus}
Build Number: ${env.BUILD_NUMBER}
Build URL: ${env.BUILD_URL}

${failureDetails}

Regards,
Jenkins CI
"""

                            echo "Sending pipeline notification to: ${recipients}"
                            emailext(
                                to: recipients,
                                subject: emailSubject,
                                body: emailBody,
                                mimeType: 'text/plain'
                            )
                            echo 'PR pipeline notification email sent.'
                        }
                    } catch (Exception notificationError) {
                        // A notification problem must not overwrite the actual pipeline result.
                        echo "WARNING: PR email notification could not be sent: ${notificationError.message}"
                    }
                } else {
                    echo 'Not a pull-request build; PR email notification skipped.'
                }
            }
        }

        success {
            echo 'Pipeline completed successfully.'
        }

        failure {
            echo 'Pipeline failed.'
        }
    }
}
