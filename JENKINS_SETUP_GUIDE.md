# Jenkins CI/CD Setup and Integration Guide

**Project:** `TDPATEL1/jenkins-hello-world`\
**Purpose:** Maintain parallel Jenkins and GitHub Actions CI workflows for the C application, publish versioned ZIP artifacts to JFrog Artifactory, run optional PR tests, report CI results, and maintain PR artifact retention.

> **Documentation note:** This guide records the configuration discussed
> for this project. Where an exact plugin list, credential type, webhook
> URL, or command was not available in the project history, it is
> explicitly marked **verify in Jenkins** rather than guessed. Never
> place PATs, passwords, API tokens, or other secret values in this
> file.

------------------------------------------------------------------------

## 1. Architecture overview

The CI/CD flow is:

1.  A developer pushes code and/or opens or updates a pull request in
    GitHub.
2.  GitHub notifies Jenkins through the configured GitHub
    integration/webhook.
3.  Jenkins Multibranch Pipeline discovers the branch or pull request
    and loads the `Jenkinsfile` from the repository.
4.  Jenkins checks out the source code in its Docker container.
5.  Jenkins compiles the C application using GCC.
6.  Jenkins packages the executable and metadata into a versioned ZIP
    file.
7.  Jenkins uploads the ZIP artifact to the `jenkins-artifacts`
    repository in JFrog Artifactory.
8.  For a pull request, Jenkins reads the PR description setting and
    either runs or skips the test stage according to the configured
    value.
9.  The test stage downloads the artifact from JFrog and tests the
    downloaded executable.
10. Jenkins reports the build/check result back to GitHub.

### High-level communication diagram

``` text
Developer
   |
   | git push / create or update Pull Request
   v
GitHub repository
TDPATEL1/jenkins-hello-world
   |
   | webhook / GitHub Branch Source integration
   v
Public tunnel (ngrok, when used)
   |
   | forwards HTTPS traffic to localhost:8080
   v
Windows host / Docker Desktop
   |
   v
Jenkins container: jenkins
   |  Multibranch Pipeline
   |  checkout -> build -> package -> upload -> test
   |
   | Docker network: rt_default
   v
JFrog Artifactory container: artifactory
   |
   v
Repository: jenkins-artifacts
```

Jenkins and Artifactory communicate over their shared Docker network.
The GitHub integration communicates with GitHub's API and receives
GitHub events through the configured webhook/tunnel route.

------------------------------------------------------------------------

## 2. Environment and components

  ---------------------------------------------------------------------------
  Component                           Project configuration
  ----------------------------------- ---------------------------------------
  Source repository                   `TDPATEL1/jenkins-hello-world`

  Jenkins container                   `jenkins`

  Jenkins image                       `jenkins-gcc:latest`

  Jenkins base image used to build    `jenkins/jenkins:lts-jdk21`
  the custom image                    

  Jenkins web UI                      `http://localhost:8080`

  Jenkins agent/inbound port          `50000`

  Jenkins persistent volume           `jenkins_home`

  Jenkins home inside container       `/var/jenkins_home`

  Artifactory container               `artifactory`

  Artifactory version                 `7.161.15`

  Artifactory UI port                 `8081`

  Artifactory service port            `8082`

  PostgreSQL container                `postgresql` / `postgres` (container
                                      naming should be checked against the
                                      current Compose file)

  PostgreSQL image/version            `postgres:17.10-alpine`

  Artifact repository                 `jenkins-artifacts`

  Docker network                      `rt_default`

  Jenkins-to-Artifactory URL          `http://artifactory:8082/artifactory`

  Application compiler                GCC
  ---------------------------------------------------------------------------

The Jenkins image was customized to include GCC/build tools so that the
pipeline can compile the C application inside the Jenkins container.

------------------------------------------------------------------------

## 3. Docker setup

### 3.1 Install and start Docker Desktop

The environment uses Windows with Docker Desktop and the WSL2 backend.
The project commands are run from the Ubuntu WSL environment.

Confirm Docker is available:

``` bash
docker --version
docker compose version
docker ps
```

Docker Desktop must be running before starting the Jenkins and
Artifactory containers.

### 3.2 Build the custom Jenkins image

The custom image is named `jenkins-gcc:latest`. Its base is the Jenkins
LTS image with JDK 21, with GCC/build tools added.

A representative Dockerfile for this image is:

``` dockerfile
FROM jenkins/jenkins:lts-jdk21

USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential \
    && rm -rf /var/lib/apt/lists/*
USER jenkins
```

Build it from the directory containing the Dockerfile:

``` bash
docker build -t jenkins-gcc:latest .
```

Check that GCC is available in the image/container:

``` bash
docker exec jenkins gcc --version
```

The environment previously reported GCC 14.2.0 and Java 21.0.13. Confirm
the current versions with the commands above if they have changed.

### 3.3 Jenkins container configuration

The Jenkins container is named `jenkins`, uses `jenkins-gcc:latest`, and
exposes:

-   Host port `8080` to container port `8080` for the Jenkins web UI.
-   Host port `50000` to container port `50000` for inbound agent
    connections, if needed.
-   Named volume `jenkins_home` mounted at `/var/jenkins_home` to
    persist Jenkins configuration, jobs, plugins, and credentials.

Inspect the running container:

``` bash
docker ps
docker inspect jenkins
docker logs -f jenkins
```

Open Jenkins locally:

``` text
http://localhost:8080
```

The persistent Docker volume is important: deleting/recreating the
container does not normally delete Jenkins configuration as long as the
same volume is retained.

Useful volume checks:

``` bash
docker volume inspect jenkins_home
docker exec jenkins ls -la /var/jenkins_home
```

The Docker-managed volume data was observed under:

``` text
/var/lib/docker/volumes/jenkins_home/_data
```

Do not edit Jenkins' internal credential files directly. Use the Jenkins
UI and credential management features.

### 3.4 Artifactory and PostgreSQL containers

Artifactory is run separately from Jenkins using Docker Compose. The
Artifactory installation directory used in this environment is:

``` text
/mnt/d/jfrog-artifactory/artifactory-oss-7.161.15
```

The setup uses separate Compose projects/files:

-   PostgreSQL Compose project: `rt-postgres`, using
    `docker-compose-postgres.yaml`.
-   Artifactory Compose project: `rt`, using `docker-compose.yaml`.

Start PostgreSQL first, then Artifactory, from the directory containing
the corresponding Compose files:

``` bash
docker compose -f docker-compose-postgres.yaml up -d
docker compose -f docker-compose.yaml up -d
```

The exact Compose file and service names should be checked before
running these commands. To inspect status:

``` bash
docker ps
docker compose ps
docker logs -f artifactory
```

Artifactory UI:

``` text
http://localhost:8081
```

Artifactory's internal service endpoint used by Jenkins:

``` text
http://artifactory:8082/artifactory
```

The `artifactory` hostname is the Docker service/container DNS name on
the shared Docker network. It is not the Windows host's `localhost`
address.

### 3.5 Docker network communication

The shared Docker bridge network is:

``` text
rt_default
```

The network was observed with these addresses at the time of inspection:

  Container     Network address
  ------------- -----------------
  Jenkins       `172.20.0.2`
  Artifactory   `172.20.0.3`
  PostgreSQL    `172.20.0.4`

Container IP addresses can change when containers are recreated. Use
Docker DNS names such as `artifactory`, not hard-coded container IP
addresses.

Inspect the network:

``` bash
docker network inspect rt_default
```

Check whether Jenkins can resolve and reach Artifactory:

``` bash
docker exec jenkins getent hosts artifactory
docker exec jenkins bash -lc 'curl -I http://artifactory:8082/artifactory'
```

A successful HTTP response confirms network-level reachability;
authentication and repository permissions must still be checked
separately.

------------------------------------------------------------------------

## 4. Jenkins initial configuration

### 4.1 First-time access

1.  Start Docker Desktop.
2.  Start the Jenkins container.
3.  Open `http://localhost:8080`.
4.  Retrieve the initial administrator password if this is a fresh
    Jenkins home:

``` bash
docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

5.  Complete the Jenkins setup wizard.
6.  Create the administrator account.
7.  Install the suggested plugins or the required plugins for the
    pipeline and GitHub integration.
8.  Confirm the Jenkins URL and save the configuration.

If the existing `jenkins_home` volume is being reused, Jenkins may
already be configured and the first-time wizard will not appear.

### 4.2 Plugins and integrations

The project uses Jenkins capabilities for:

-   Pipeline execution and `Jenkinsfile` processing.
-   Git checkout.
-   GitHub repository and pull-request discovery through a Multibranch
    Pipeline.
-   Jenkins credentials and credential binding.
-   GitHub API authentication and pull-request status/check reporting.

**Important:** The exact historical plugin inventory was not available
in the project notes. Do not treat the following as a verified
installation list. Open **Manage Jenkins → Plugins → Installed plugins**
and record the installed plugin names and versions for the final
inventory. Plugins commonly involved in this configuration include:

  -----------------------------------------------------------------------
  Capability                          Plugin name to verify
  ----------------------------------- -----------------------------------
  Pipeline jobs and Jenkinsfile       Pipeline and its required
  execution                           supporting plugins

  Git checkout                        Git

  GitHub multibranch/PR discovery     GitHub Branch Source

  Credential storage and binding      Credentials and Credentials Binding

  GitHub commit status/check          GitHub Checks / GitHub-related
  reporting                           integration plugins, depending on
                                      the configured implementation
  -----------------------------------------------------------------------

The GitHub integration shown in the later Jenkins logs used **GitHub App
authentication for Jenkins PR Checks**. The precise GitHub App
credential ID and installed checks-plugin name should be confirmed in
Jenkins before documenting them as exact.

------------------------------------------------------------------------

## 5. Jenkins credentials

Credentials are stored in Jenkins and referenced by credential ID. The
pipeline should never contain the actual token or password.

The following IDs/purposes were present in the project configuration
history:

  -----------------------------------------------------------------------
  Credential ID /         Purpose                 Handling
  integration                                     
  ----------------------- ----------------------- -----------------------
  `github-pat`            GitHub API access from  Used through Jenkins
                          the pipeline, including `withCredentials`; the
                          reading the             pipeline history used
                          pull-request            username/password
                          description/setting     binding

  `artifactory-creds`     Authentication for      Confirm the current
                          uploading               credential type and
                          to/downloading from     scope in Jenkins
                          JFrog Artifactory       

  GitHub App              GitHub Branch Source /  The exact credential ID
  authentication          PR check integration    was not recorded;
                          seen in Jenkins logs    inspect the GitHub
                                                  configuration in
                                                  Jenkins
  -----------------------------------------------------------------------

### 5.1 Add or inspect credentials

Navigate to:

**Manage Jenkins → Credentials → System → Global credentials
(unrestricted)**

For each credential:

1.  Select **Add Credentials**.
2.  Choose the credential kind that matches the integration.
3.  Enter the username/secret/token in the secure fields.
4.  Set the ID to the ID referenced by the Jenkinsfile.
5.  Save.

For `github-pat`, the Jenkinsfile history used a username/password
credential binding. The username is the GitHub account/user value
expected by the API request and the password field holds the PAT.
Confirm the actual stored kind and username in Jenkins.

For `artifactory-creds`, confirm whether the current credential is a
username/password or secret-text credential before changing the pipeline
binding. The ID alone does not establish its type.

### 5.2 Secret safety

-   Never commit credentials to GitHub.
-   Never paste real PATs or JFrog tokens into a Jenkinsfile.
-   Never include token values in build logs or documentation.
-   Use Jenkins credential IDs and `withCredentials`/credential binding.
-   Rotate a credential if it has been exposed.
-   Grant only the permissions required for the relevant repository/API
    operations.

------------------------------------------------------------------------

## 6. GitHub integration

### 6.1 Repository

``` text
https://github.com/TDPATEL1/jenkins-hello-world
```

The repository contains the application source, tests, and the
`Jenkinsfile`.

### 6.2 Multibranch Pipeline job

The configured Jenkins job is:

``` text
hello-world-c-multibranch
```

The Multibranch Pipeline job discovers branches and pull requests from
GitHub. It loads the `Jenkinsfile` from the discovered branch/PR
revision and creates separate child jobs for the relevant branches and
pull requests.

The Jenkins workspace observed for a PR build followed this pattern:

``` text
/var/jenkins_home/workspace/<multibranch-job>_PR-<number>-head
```

For example, a PR head workspace was observed as:

``` text
/var/jenkins_home/workspace/o-world-c-multibranch_PR-39-head
```

The exact folder prefix can vary with the Jenkins job's full name.

### 6.3 Configure the Multibranch Pipeline

In Jenkins:

1.  Select **New Item**.
2.  Enter `hello-world-c-multibranch`.
3.  Choose **Multibranch Pipeline**.
4.  Add a GitHub Branch Source.
5.  Select the GitHub server/credentials configured for the repository.
6.  Set the repository owner to `TDPATEL1`.
7.  Set the repository to `jenkins-hello-world`.
8.  Configure branch and pull-request discovery behaviours as required.
9.  Ensure the repository contains a `Jenkinsfile` at the expected path.
10. Save and run **Scan Multibranch Pipeline Now**.

The configured job is intended to build pull requests when they are
opened or updated, rather than building every ordinary feature-branch
push. Confirm the current discovery behaviours and build strategies in
the job configuration because they determine exactly which events create
builds.

### 6.4 Pull-request checks

Jenkins uses GitHub integration to report PR build/check results. A
later build log showed:

``` text
Connecting to https://api.github.com using ... (GitHub App authentication for Jenkins PR Checks)
```

This indicates GitHub App authentication was being used for PR check
reporting in that run. A separate pipeline step also used the
`github-pat` credential to query the PR API.

These are distinct uses: the credential used by a pipeline API request
is not necessarily the same credential used by the GitHub Branch
Source/check integration.

------------------------------------------------------------------------

## 7. Making local Jenkins reachable by GitHub

### 7.1 Why localhost alone is not enough

`http://localhost:8080` is reachable from the local computer. GitHub's
servers cannot call the developer's `localhost` directly.

A public HTTPS tunnel such as ngrok can expose the local Jenkins port
temporarily:

``` text
GitHub
  |
  | HTTPS request to the public tunnel URL
  v
ngrok
  |
  | forwards request to localhost:8080
  v
Jenkins running in Docker
```

### 7.2 Start the tunnel

When using ngrok, start a tunnel that forwards to local port 8080:

``` bash
ngrok http 8080
```

ngrok displays a public forwarding URL. Use the current HTTPS forwarding
URL; do not assume an old URL remains valid.

### 7.3 Configure GitHub webhook delivery

In the GitHub repository:

1.  Open **Settings → Webhooks**.
2.  Add or update the webhook destination using the Jenkins webhook
    endpoint appropriate to the installed GitHub integration.
3.  Select the content type and event types required by the integration.
4.  Save the webhook.
5.  Check **Recent Deliveries** in GitHub to see whether the request was
    delivered successfully.

The exact webhook endpoint depends on the Jenkins GitHub
plugin/integration configuration. Confirm the endpoint shown by the
installed plugin or Jenkins documentation; do not guess it.

For a Multibranch Pipeline using GitHub Branch Source, repository
scanning and webhook integration must be configured consistently. A
webhook is not a replacement for the Multibranch Pipeline repository
source configuration.

### 7.4 Operational notes

-   Keep Docker Desktop, Jenkins, and the tunnel process running while
    GitHub must reach the local Jenkins instance.
-   A temporary ngrok URL can change after restarting the tunnel. Update
    the GitHub webhook if the URL changes.
-   Protect the Jenkins instance with authentication and appropriate
    network/security settings.
-   Do not expose Jenkins without access controls.
-   A local tunnel makes the local service reachable; it does not make
    Jenkins a permanently hosted public server.

------------------------------------------------------------------------

## 8. Jenkins pipeline and build configuration

The pipeline is stored in the repository's `Jenkinsfile`. The
environment values used in the project include:

``` groovy
environment {
    ARTIFACTORY_URL = 'http://artifactory:8082/artifactory'
    REPO = 'jenkins-artifacts'
    VERSION = '1.0.0.3'
    GIT_REPO_NAME = 'Jenkins-hello-world'
    RUN_TEST = 'true'
}
```

`RUN_TEST` is a Groovy/Jenkins environment string, not a native Boolean
environment variable. The PR setting is obtained from the GitHub
pull-request description by the pipeline logic. The current
implementation should be checked to confirm how the PR value is parsed
and converted into a Boolean decision.

### 8.1 Pipeline stages

The project pipeline is organized around these jobs/stages:

1.  **Build** -- compile the C source code with GCC.
2.  **Upload Artifact** -- create and upload a ZIP package to JFrog
    Artifactory.
3.  **Test** -- download the artifact from JFrog and execute the test
    against the downloaded program.

A PR-setting check is also used to determine whether the test stage
should run. The desired behaviour is that a PR description setting of
`TEST_RUN=false` skips the test stage while the build and artifact
upload still take place. The exact parser/Boolean conversion is defined
by the current Jenkinsfile and should be kept consistent with the GitHub
Actions implementation.

### 8.2 Build

The C application is compiled using GCC. The project has used a command
equivalent to:

``` bash
gcc -Wall -Wextra hello.c -o a.out
```

The custom Jenkins image is required because the standard Jenkins image
does not necessarily include GCC.

### 8.3 Artifact metadata and naming

The pipeline creates metadata including:

-   Version: `1.0.0.3`
-   Build type: `master` for the main branch, or `PR-<number>` for a
    pull request
-   Build timestamp using the `Asia/Kolkata` timezone
-   Short Git commit hash (7 characters)
-   Repository/application name: `Jenkins-hello-world`

The timestamp format used in the project is:

``` text
YYYY.MM.DD_HH.MM
```

The artifact naming pattern is:

``` text
1.0.0.3_<build-type>_<YYYY.MM.DD_HH.MM>_<short-commit>.zip
```

Examples:

``` text
1.0.0.3_master_2026.11.18_15.44_44a6b9f.zip
1.0.0.3_PR-39_2026.11.18_15.44_44a6b9f.zip
```

The ZIP package contains the compiled executable and a `manifest.json`
file with build metadata.

### 8.4 Upload to JFrog

The pipeline uploads the generated ZIP to the Artifactory repository:

``` text
jenkins-artifacts
```

The internal base URL is:

``` text
http://artifactory:8082/artifactory
```

The `artifactory` hostname works because Jenkins and Artifactory share
the Docker network. The pipeline uses the Jenkins-managed Artifactory
credential rather than embedding credentials in the upload command.

### 8.5 Test the artifact from JFrog

The test stage is designed to validate the artifact stored in
Artifactory, not merely the executable left in the original build
workspace.

The general flow is:

1.  Resolve the artifact name generated by the build.
2.  Download that ZIP from `jenkins-artifacts`.
3.  Extract the ZIP.
4.  Make the executable runnable if required.
5.  Execute the downloaded program.
6.  Compare its output with the expected output.
7.  Fail the Jenkins build if the result does not match.

The repository test script used in this project is:

``` text
tests/test_hello.sh
```

The test validates the program output against the expected output
derived from the source. The important CI/CD property is that the test
uses the artifact downloaded from JFrog, proving that the uploaded
artifact can be retrieved and executed.

------------------------------------------------------------------------

## 9. GitHub pull-request test setting

The project uses the `TEST_RUN` setting in the pull-request description
(or the corresponding configured pipeline input) to control whether the
automated test stage runs. The Jenkins implementation was corrected and
confirmed working on 8 December 2026. The same behavior was also recorded
for GitHub Actions, but verify the current workflow before assuming its
latest implementation is identical.

Desired behaviour:

  ---------------------------------------------------------------------------
  PR description                  Build    Upload to JFrog               Test
  setting                                                  
  ------------------ ------------------ ------------------ ------------------
  `TEST_RUN=true`                   Yes                Yes                Yes

  `TEST_RUN=false`                  Yes                Yes            Skipped

  Setting absent     Follow the default                Yes Follow the default
                         defined in the                        defined in the
                            Jenkinsfile                           Jenkinsfile
  ---------------------------------------------------------------------------

The pipeline reads the PR description using GitHub's API. It uses the
`github-pat` credential through Jenkins credential binding for this API
call. The PR number and URL are supplied by Multibranch Pipeline
environment variables such as `CHANGE_ID` and `CHANGE_URL`.

**Boolean handling:** Jenkins environment variables are strings. A text
value such as `"false"` is not itself a native Boolean. The pipeline
must explicitly parse/compare the value and produce a Boolean decision.
Do not use a non-empty string as a Boolean condition, because `"false"`
is still a non-empty string in Groovy.

The test stage should be guarded by the Boolean result of that parsing
logic. Keep the default behaviour explicit so that a missing setting
cannot accidentally skip or run tests unexpectedly.

------------------------------------------------------------------------

## 10. How Jenkins communicates with GitHub and JFrog

### 10.1 Jenkins ↔ GitHub

Jenkins uses GitHub integration for two main purposes:

-   **Inbound event/discovery:** GitHub webhook deliveries and
    Multibranch Pipeline scanning allow Jenkins to discover relevant
    branch/PR changes.
-   **Outbound API/check reporting:** Jenkins accesses GitHub's API to
    read PR information and report build/check status.

The `Jenkinsfile` is retrieved from the relevant branch or PR revision.
Git checkout then places the source in the Jenkins workspace.

### 10.2 Jenkins ↔ JFrog

Jenkins accesses Artifactory using the Docker-internal URL:

``` text
http://artifactory:8082/artifactory
```

It authenticates with the configured Jenkins Artifactory credential. The
pipeline uploads the generated ZIP to `jenkins-artifacts` and later
downloads the artifact for testing.

### 10.3 Why the two connections use different addresses

  ---------------------------------------------------------------------------------------
  Connection              Address                                 Reason
  ----------------------- --------------------------------------- -----------------------
  Browser on the host →   `http://localhost:8080`                 Host-published Docker
  Jenkins                                                         port

  GitHub → Jenkins        Current public HTTPS tunnel URL, when   GitHub cannot reach the
                          ngrok is used                           developer's localhost
                                                                  directly

  Jenkins container →     `http://artifactory:8082/artifactory`   Docker DNS on shared
  Artifactory container                                           network

  Browser on the host →   `http://localhost:8081`                 Host-published
  Artifactory                                                     Artifactory UI port
  ---------------------------------------------------------------------------------------

Inside the Jenkins container, `localhost` refers to the Jenkins
container itself. It does not refer to the Artifactory container or the
Windows host.

------------------------------------------------------------------------

## 11. Useful Docker and Jenkins commands

``` bash
# List running containers
docker ps

# View Jenkins logs
docker logs -f jenkins

# Open a shell inside Jenkins
docker exec -it jenkins bash

# Check GCC inside Jenkins
docker exec jenkins gcc --version

# Inspect Jenkins container configuration
docker inspect jenkins

# Inspect persistent Jenkins volume
docker volume inspect jenkins_home

# Inspect shared Docker network
docker network inspect rt_default

# Check Artifactory logs
docker logs -f artifactory

# Check Compose services (run in the relevant Compose directory)
docker compose ps

# Start a Compose project
docker compose up -d

# Stop a Compose project without deleting its volumes
docker compose down
```

Before using `docker compose down`, confirm the current directory and
Compose project. Do not add `-v` unless you intentionally want to remove
the associated volumes and understand the data-loss impact.

------------------------------------------------------------------------

## 12. Troubleshooting checklist

### Jenkins UI does not open

-   Confirm Docker Desktop is running.
-   Run `docker ps` and check that `jenkins` is running.
-   Check `docker logs jenkins`.
-   Confirm host port `8080` is mapped to container port `8080`.

### GitHub event does not trigger a build

-   Confirm the ngrok tunnel is running and forwarding to port `8080`,
    if used.
-   Confirm the GitHub webhook URL is the current public HTTPS URL.
-   Check GitHub **Settings → Webhooks → Recent Deliveries**.
-   Check Jenkins GitHub Branch Source configuration and repository scan
    logs.
-   Confirm the GitHub App/PAT has the required permissions and has not
    expired.

### Jenkins cannot find the Jenkinsfile

-   Confirm the repository contains `Jenkinsfile` at the configured
    script path.
-   Confirm the Multibranch Pipeline points to the correct repository.
-   Check branch/PR discovery settings.
-   Check the Jenkins log for the revision from which the Jenkinsfile
    was obtained.

### GCC is missing

-   Confirm the job is running on the intended custom image/agent.
-   Run `docker exec jenkins gcc --version`.
-   Rebuild the custom image if the build tools were not included.

### Jenkins cannot connect to Artifactory

-   Confirm both containers are attached to `rt_default`.
-   Check `docker network inspect rt_default`.
-   Resolve `artifactory` from inside Jenkins.
-   Check Artifactory logs and service readiness.
-   Confirm the URL uses port `8082`, not the host UI port `8081`.
-   Confirm the Jenkins credential and repository permissions.

### Artifact upload or download fails

-   Confirm the repository key is `jenkins-artifacts`.
-   Confirm the artifact path and generated filename.
-   Confirm the Artifactory credential is valid and has the necessary
    permissions.
-   Check the HTTP response and Jenkins console output without printing
    secrets.

### Test stage behaves incorrectly

-   Check the exact PR description value and formatting.
-   Confirm the pipeline explicitly parses `"true"`/`"false"` into a
    Boolean.
-   Confirm the missing-setting default.
-   Confirm the test downloads the artifact from JFrog rather than using
    only the workspace executable.

------------------------------------------------------------------------

## 13. Configuration items to verify before treating this as the final inventory

These details were not fully captured in the available project notes and
should be checked in the live configuration:

-   Exact installed Jenkins plugin names and versions.
-   Exact GitHub App credential ID and permissions.
-   Exact current GitHub webhook URL and endpoint path.
-   Whether the current `github-pat` credential is still used for
    PR-description lookup.
-   Exact credential kind and scope for `artifactory-creds`.
-   Current Docker Compose service/container names and the current
    network membership.
-   Current Jenkinsfile's default behaviour when `RUN_TEST` is missing.
-   Current branch and pull-request discovery behaviours in the
    Multibranch Pipeline job.

This verification avoids documenting an old or assumed configuration as
if it were the current live setup.

------------------------------------------------------------------------

## 14. Final workflow summary

``` text
GitHub Pull Request / update
          |
          v
GitHub event + Multibranch discovery
          |
          v
Jenkins loads Jenkinsfile
          |
          v
Build C application with GCC
          |
          v
Create executable + manifest.json
          |
          v
Package versioned ZIP
          |
          v
Upload ZIP to JFrog Artifactory
          |
          v
Read PR test setting
          |
          +---- RUN_TEST=false ----> Skip test stage
          |
          +---- RUN_TEST=true -----> Download ZIP from JFrog
                                     |
                                     v
                                   Extract
                                     |
                                     v
                                   Execute
                                     |
                                     v
                                Validate output
                                     |
                                     v
                             Report result to GitHub
```

**Result:** Jenkins automates the build and artifact publication
process, while JFrog stores the versioned build output. GitHub provides
the source code and pull-request events, and Jenkins reports the CI
result back to the pull request.


--------------------------------------------------------------------------

## 15. GitHub Actions workflow (parallel CI implementation)

Jenkins was not removed. GitHub Actions was added as a second CI path so
both systems can be exercised against the same repository and Artifactory
repository.

### 15.1 Workflow file and runner

- Workflow file: `.github/workflows/build.yml`
- Workflow name: `C Build Pipeline`
- Runner: self-hosted runner recorded as `ubuntu-wsl-runner`
- Repository: `TDPATEL1/jenkins-hello-world`

The self-hosted runner is used because it can reach the locally hosted
JFrog Artifactory service. Confirm the runner is online and assigned to
the repository before expecting a workflow run to start.

### 15.2 Triggers recorded for the workflow

The last workflow configuration reviewed used:

```yaml
name: C Build Pipeline

on:
  push:
    branches:
      - main
  pull_request:
    types:
      - opened
      - synchronize
      - reopened
```

This means the workflow is intended to run for pushes to `main` and when
a PR is opened, receives new commits, or is reopened. Ordinary pushes to
other branches are not included by the `push` branch filter. Check the
current file in GitHub because this trigger list can change.

### 15.3 Jobs and dependency order

The workflow has the logical jobs:

- `build`: checkout and compile `hello.c` with GCC, then prepare the
  versioned ZIP package and its metadata.
- `upload`: publish the ZIP to JFrog Artifactory.
- `test`: when enabled, retrieve the published ZIP from JFrog and test
  the executable inside it.

A downstream job can use `needs` to wait for prerequisite jobs. For
example:

```yaml
needs: [build, upload, test]
```

By default, a job with `needs` does not run if a required job fails or is
skipped. If a later notification job must run even when a previous job
fails, its condition must explicitly use an appropriate status function
such as `always()`; that behavior must be configured and tested separately.

### 15.4 JFrog destination and secrets

The GitHub Actions workflow publishes to the existing
`jenkins-artifacts` repository. The project history records paths in this
form:

```text
jenkins-artifacts/master/<ZIP_NAME>
jenkins-artifacts/PR/<ZIP_NAME>
```

The GitHub Actions configuration has used repository secrets for the
JFrog endpoint and token, recorded as `JFROG_URL` and `JFROG_TOKEN`.
Secret values must only be stored in GitHub repository Actions secrets
(or an appropriate environment secret), never in the YAML file.

The self-hosted runner must have the required command-line utilities.
A previous run created the ZIP but failed during a later step because
`unzip` was unavailable. Check required utilities on the runner when
diagnosing extraction or artifact-validation failures.

### 15.5 Optional PR tests

The intended behavior is:

| PR setting | Build | JFrog upload | Automated test |
|---|---:|---:|---:|
| `TEST_RUN=true` | Yes | Yes | Runs |
| `TEST_RUN=false` | Yes | Yes | Skipped |
| Missing setting | Yes | Yes | Uses the explicit workflow default |

Jenkins' Boolean parsing for this setting was fixed and the user confirmed
that it worked on 8 December 2026. Confirm the GitHub Actions parser and
its missing-value default in `.github/workflows/build.yml`; do not assume
that Jenkins and Actions automatically share the same implementation.

--------------------------------------------------------------------------

## 16. PR email notification work

The repository uses two GitHub accounts in the PR test scenario:

- `TDPATEL1`: repository owner / main account.
- `TDPATEL-2`: second account used to open a test PR.

A problem was observed when the original PR was opened by `TDPATEL-2`
and a later commit was made by `TDPATEL1`: a notification based on the
latest commit author can go to `TDPATEL1`, not necessarily the original
PR creator.

### 16.1 Recipient rule currently selected for the newer workflow

On 10 December 2026, the selected recipient approach for GitHub Actions
was changed to:

1. Use the current committer email for the event/build being processed.
2. Add the repository-owner email stored in the repository's
   `.repoowner` file.
3. Remove duplicate addresses before sending.

This is a committer-based rule, not a guarantee that the original PR
creator will always receive mail. The GitHub PR API does not generally
provide a public email address for the PR author, so do not document
PR-creator email delivery as solved by this method.

The `.repoowner` file must contain the intended repository-owner email
address and must be maintained if that address changes. Do not put SMTP
passwords or tokens in this file.

### 16.2 SMTP configuration

The GitHub Actions notification implementation was discussed, but the
available project history does not confirm that the notification job was
merged and successfully tested. The proposed Actions job used Gmail SMTP
and repository secrets with these names:

- `SMTP_SERVER`
- `SMTP_PORT`
- `SMTP_USERNAME`
- `SMTP_PASSWORD`

Do not treat these names or the notification job as live until verified
in the current workflow and repository secrets.

Jenkins Email Extension / Gmail SMTP had previously been configured and
a Jenkins email test had succeeded. Inspect the live Jenkins email
configuration and Jenkinsfile to confirm the current recipient logic and
success/failure conditions.

### 16.3 Notification verification checklist

- [ ] Confirm the current Jenkinsfile notification recipient logic.
- [ ] Confirm whether the GitHub Actions `notify` job exists in
      `.github/workflows/build.yml`.
- [ ] Confirm notification behavior on successful and failed builds.
- [ ] Test a PR opened by `TDPATEL-2`.
- [ ] Add a later commit from `TDPATEL1` and verify which addresses receive
      the notification.
- [ ] Confirm duplicate addresses are sent only once.
- [ ] Never print SMTP passwords or tokens in logs.

--------------------------------------------------------------------------

## 17. PR artifact cleanup

A separate cleanup task was added for old PR artifacts in Artifactory.
The project history records a Jenkins job named:

```text
PR-Artifact-Cleanup
```

A Jenkins console log showed that this job searches for old PR artifacts
using an age cutoff. The task requirement discussed was to remove PR
artifacts older than one week while retaining the main/master artifacts.

The exact final cleanup implementation, schedule, dry-run behavior,
pagination, and deletion safeguards are not fully established by the
available project notes. Verify the Jenkins job configuration and its
latest successful console output before treating the cleanup as fully
operational.

Important safeguards:

- Restrict deletion to the PR artifact path (for example, the `PR/`
  directory under `jenkins-artifacts`).
- Never delete the `master/` artifacts as part of PR cleanup.
- Log the candidate path and age before deletion.
- Test the selection logic before enabling permanent deletion.
- Keep the Artifactory token in Jenkins credentials, not in the script.

--------------------------------------------------------------------------

## 18. Current operational verification checklist

Use this checklist when validating the complete setup after a restart or
configuration change:

### Jenkins
- [ ] `jenkins` container is running and `http://localhost:8080` opens.
- [ ] `hello-world-c-multibranch` can scan the GitHub repository.
- [ ] GCC is available inside the Jenkins container.
- [ ] Jenkins and Artifactory are both attached to `rt_default`.
- [ ] Jenkins can reach `http://artifactory:8082/artifactory`.
- [ ] Jenkins build, upload, and artifact-download test stages pass.
- [ ] `TEST_RUN=false` skips only the test stage.
- [ ] Jenkins email settings and PR cleanup job are verified.

### GitHub Actions
- [ ] `ubuntu-wsl-runner` is online.
- [ ] `.github/workflows/build.yml` has the intended triggers.
- [ ] Build and upload jobs complete successfully.
- [ ] The ZIP is visible under the expected `master/` or `PR/` path.
- [ ] The test job downloads the ZIP from JFrog rather than testing only
      the runner's workspace copy.
- [ ] `TEST_RUN=false` skips tests without skipping build/upload.
- [ ] Any email notification job and its SMTP secrets are verified.

### JFrog
- [ ] Artifactory responds to the health check:

```bash
curl http://localhost:8081/artifactory/api/system/ping
```

Expected healthy response:

```text
OK
```

- [ ] `jenkins-artifacts` contains the expected branch/PR artifact.
- [ ] The artifact can be downloaded and extracted.
- [ ] PR cleanup does not affect `master/` artifacts.

--------------------------------------------------------------------------

## 19. Updated workflow overview

```text
                         GitHub repository
                     TDPATEL1/jenkins-hello-world
                                |
                 +--------------+--------------+
                 |                             |
          Jenkins integration           GitHub Actions
                 |                       build.yml
          Multibranch Pipeline          self-hosted runner
                 |                             |
          Checkout / GCC build          Checkout / GCC build
                 |                             |
          Create ZIP + manifest          Create ZIP + manifest
                 |                             |
          Upload to JFrog                Upload to JFrog
                 |                             |
          Download and test              Download and test
                 |                             |
          GitHub CI result               GitHub CI result
                 |                             |
                 +--------------+--------------+
                                |
                         JFrog Artifactory
                         jenkins-artifacts
                                |
                       PR artifact cleanup
                       (Jenkins job; verify)
```

**Current project position:** Jenkins remains active and GitHub Actions
runs alongside it. Both target the same JFrog artifact repository. The
Jenkins `TEST_RUN` behavior was confirmed working; the GitHub Actions
workflow and its build/upload/test flow have been developed, while the
latest email-notification implementation and exact cleanup schedule
should be checked against the live configuration before being described
as verified.
