def authorEmailMap = [
    'TDPATEL1'  : 'example@gmail.com',
    'developer1': 'developer1@gmail.com',
    'developer2': 'developer2@gmail.com'
]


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
                                env.ARTIFACT_FOLDER = 'PR'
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

            post {
                success {
                    publishChecks(
                        name: 'Jenkins / Build',
                        title: 'Build Successful',
                        summary: 'C program compiled and artifact package created successfully.',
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
                            "$ARTIFACTORY_URL/$REPO/$ARTIFACT_FOLDER/$ZIP_NAME"

                        echo "Artifact uploaded successfully!"
                    '''
                }

                // Display Artifactory link on Jenkins build status page
                script {
                    def artifactUrl =
                        "http://localhost:8082/ui/repos/tree/General/${REPO}/${ARTIFACT_FOLDER}/${ZIP_NAME}"

                    currentBuild.description =
                        "<a href='${artifactUrl}' target='_blank'>View Artifact in Artifactory</a>"
                }
            }

            post {
                success {
                    publishChecks(
                        name: 'Jenkins / Upload Artifact',
                        title: 'Artifact Upload Successful',
                        summary: 'Artifact uploaded to JFrog successfully.',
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
                        // %ae is the latest commit author's email (not the committer email).
                        def latestCommitInfo = sh(
                            script: "git log -1 --format='%H%x09%ae'",
                            returnStdout: true
                        ).trim().split('\\t', 2)

                        if (latestCommitInfo.length < 2 || !latestCommitInfo[0]) {
                            error('Could not read the latest commit SHA from the PR checkout.')
                        }

                        env.NOTIFY_COMMIT_SHA = latestCommitInfo[0].trim()
                        def latestCommitEmail = latestCommitInfo.length > 1 ? latestCommitInfo[1].trim() : ''

                        // Fetch the PR creator/title and the latest commit's GitHub author login.
                        // The login lets us use the same username-to-email mapping for both people.
                        withCredentials([
                            usernamePassword(
                                credentialsId: 'github-pat',
                                usernameVariable: 'GITHUB_USERNAME',
                                passwordVariable: 'GITHUB_TOKEN'
                            )
                        ]) {
                            sh(script: '''
                                set -eu

                                API_URL=$(printf '%s' "$CHANGE_URL" |
                                    sed -E 's#^https://github[.]com/([^/]+)/([^/]+)/pull/([0-9]+)/?.*$#https://api.github.com/repos/\\1/\\2/pulls/\\3#')

                                case "$API_URL" in
                                    https://api.github.com/repos/*/*/pulls/*) ;;
                                    *) echo "ERROR: Invalid GitHub PR URL: $CHANGE_URL" >&2; exit 1 ;;
                                esac

                                REPO_API_URL="${API_URL%/pulls/*}"

                                curl --fail --silent --show-error \
                                    -H "Authorization: Bearer $GITHUB_TOKEN" \
                                    -H "Accept: application/vnd.github+json" \
                                    -H "X-GitHub-Api-Version: 2022-11-28" \
                                    "$API_URL" \
                                    -o notification_pr.json

                                # If GitHub cannot associate the commit with an account,
                                # keep an empty commit-author login and use the Git email fallback.
                                if ! curl --fail --silent --show-error \
                                    -H "Authorization: Bearer $GITHUB_TOKEN" \
                                    -H "Accept: application/vnd.github+json" \
                                    -H "X-GitHub-Api-Version: 2022-11-28" \
                                    "$REPO_API_URL/commits/$NOTIFY_COMMIT_SHA" \
                                    -o notification_commit.json; then
                                    printf '{}\\n' > notification_commit.json
                                fi

                                python3 - <<'PYTHON'
import json
import os

with open('notification_pr.json', 'r', encoding='utf-8') as f:
    pr = json.load(f)

expected_pr = str(os.environ.get('CHANGE_ID', '')).strip()
actual_pr = str(pr.get('number', '')).strip()
if actual_pr != expected_pr:
    raise SystemExit(f'PR number mismatch: expected {expected_pr}, received {actual_pr}')

pr_author = (pr.get('user') or {}).get('login') or ''
pr_title = pr.get('title') or ''
if not pr_author:
    raise SystemExit('GitHub PR API response did not contain the PR creator username.')

try:
    with open('notification_commit.json', 'r', encoding='utf-8') as f:
        commit = json.load(f)
    latest_author_login = ((commit.get('author') or {}).get('login')) or ''
except Exception:
    latest_author_login = ''

with open('notification_pr_author.txt', 'w', encoding='utf-8') as f:
    f.write(pr_author)
with open('notification_pr_title.txt', 'w', encoding='utf-8') as f:
    f.write(pr_title)
with open('notification_commit_author.txt', 'w', encoding='utf-8') as f:
    f.write(latest_author_login)
PYTHON
                            ''')
                        }

                        def prAuthor = readFile('notification_pr_author.txt').trim()
                        def prTitle = readFile('notification_pr_title.txt').trim()
                        def latestAuthorLogin = readFile('notification_commit_author.txt').trim()

                        // Find mapping keys case-insensitively.
                        def mappedEmailFor = { String username ->
                            if (!username) {
                                return null
                            }
                            def entry = authorEmailMap.find { key, value ->
                                key.equalsIgnoreCase(username)
                            }
                            return entry?.value
                        }

                        def prAuthorEmail = mappedEmailFor(prAuthor)
                        def latestAuthorMappedEmail = mappedEmailFor(latestAuthorLogin)

                        // Prefer the mapping for the latest author; otherwise use git %ae.
                        def latestAuthorEmail = latestAuthorMappedEmail ?: latestCommitEmail

                        // Deduplicate addresses (case-insensitively).
                        // If PR creator and latest author are the same GitHub account,
                        // both use the same mapping and therefore produce one recipient.
                        def recipientsByEmail = [:]
                        def addRecipient = { String candidateEmail ->
                            if (candidateEmail?.trim() && candidateEmail.contains('@')) {
                                def cleanEmail = candidateEmail.trim()
                                def normalizedEmail = cleanEmail.toLowerCase()
                                if (!recipientsByEmail.containsKey(normalizedEmail)) {
                                    recipientsByEmail[normalizedEmail] = cleanEmail
                                }
                            }
                        }

                        if (prAuthorEmail) {
                            addRecipient(prAuthorEmail)
                        } else {
                            echo "WARNING: No email mapping found for PR creator '${prAuthor}'"
                        }

                        if (latestAuthorEmail) {
                            addRecipient(latestAuthorEmail)
                        } else {
                            echo "WARNING: No email address found for latest commit author '${latestAuthorLogin ?: 'unknown'}'"
                        }

                        def recipients = recipientsByEmail.values().join(',')

                        if (!recipients) {
                            echo 'WARNING: No notification recipients were resolved. No email was sent.'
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
PR Title: ${prTitle}
PR Creator: ${prAuthor}
Latest Commit Author: ${latestAuthorLogin ?: 'Not associated with a GitHub account'}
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
