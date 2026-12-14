# GitHub Actions CI/CD Setup Guide

**Project:** `TDPATEL1/jenkins-hello-world`\
**Workflow:** `.github/workflows/build.yml`\
**Workflow name:** `C Build Pipeline`\
**Runner:** Self-hosted Ubuntu 24.04 on WSL2\
**Artifact repository:** JFrog Artifactory --- `jenkins-artifacts`

This document explains how GitHub Actions was set up for the C
application, how the self-hosted runner works, how GitHub Actions
communicates with JFrog, how artifacts are built and tested, how the PR
test flag works, and how the cleanup workflow is designed.

> **Accuracy note:** This guide uses the latest project decisions
> available in the conversation history. The cleanup implementation was
> discussed and implemented in an earlier workflow revision; verify that
> the cleanup job is still present in the current `build.yml` before
> treating it as active. Workflow action versions and exact YAML should
> always be checked against the repository's current file.

------------------------------------------------------------------------

## 1. Project overview

GitHub Actions automates the build and artifact workflow for the C
application.

The workflow is stored in the repository:

``` text
TDPATEL1/jenkins-hello-world
```

Workflow file:

``` text
.github/workflows/build.yml
```

The pipeline is designed to:

1.  Detect a push to `main` or a pull-request event.
2.  Run the workflow on the self-hosted Ubuntu runner.
3.  Compile the C source file using GCC.
4.  Create build metadata and a ZIP artifact.
5.  Upload the ZIP to JFrog Artifactory.
6.  For pull requests, read the test setting from the PR description.
7.  If tests are enabled, download the artifact from JFrog and test the
    downloaded executable.
8.  Run old-PR artifact cleanup, if the cleanup job remains enabled in
    the current workflow.

The important design principle is that the test stage validates the
artifact downloaded from JFrog, rather than only testing a file left in
the build workspace.

------------------------------------------------------------------------

## 2. Architecture

``` text
Developer
   |
   | git push / open / update Pull Request
   v
GitHub repository
TDPATEL1/jenkins-hello-world
   |
   | GitHub Actions event
   v
Workflow: .github/workflows/build.yml
   |
   | runs-on: [self-hosted, Linux, X64]
   v
Self-hosted runner
Ubuntu 24.04 on WSL2
   |
   | Build
   | gcc -> executable -> manifest.json -> ZIP
   |
   | Upload
   v
JFrog Artifactory
Repository: jenkins-artifacts
   |
   | Download artifact for test
   v
Test job
   |
   | extract -> execute -> compare output
   v
Pass / Fail result shown in GitHub Actions
```

GitHub Actions is the workflow orchestration service. The actual
commands execute on the self-hosted runner machine. The runner uses the
secrets configured in the GitHub repository to authenticate to JFrog.

------------------------------------------------------------------------

## 3. Environment and components

  Component                              Project configuration
  -------------------------------------- --------------------------------
  GitHub repository                      `TDPATEL1/jenkins-hello-world`
  Workflow file                          `.github/workflows/build.yml`
  Workflow name                          `C Build Pipeline`
  Runner name                            `ubuntu-wsl-runner`
  Runner version observed                `2.338.2`
  Runner operating system                Ubuntu 24.04 on WSL2
  Runner labels                          `self-hosted`, `Linux`, `X64`
  Runner work folder                     `_work`
  Compiler                               GCC
  Artifact repository                    `jenkins-artifacts`
  JFrog base URL secret                  `JFROG_URL`
  JFrog token secret                     `JFROG_TOKEN`
  Application version used               `1.0.0.3`
  Application/repository metadata name   `Jenkins-hello-world`
  Timezone for build timestamp           `Asia/Kolkata`

The runner is installed in the WSL Ubuntu user's home directory:

``` text
~/actions-runner
```

The project working directory used during development was:

``` text
~/jenkins-hello-world
```

------------------------------------------------------------------------

## 4. GitHub Actions setup

### 4.1 Create or open the GitHub repository

Repository:

``` text
https://github.com/TDPATEL1/jenkins-hello-world
```

The repository contains the C source code, tests, and GitHub Actions
workflow.

The workflow must be committed to the repository at:

``` text
.github/workflows/build.yml
```

GitHub automatically discovers YAML workflow files placed inside
`.github/workflows/`.

### 4.2 Create the workflow directory and file

From the repository root:

``` bash
mkdir -p .github/workflows
```

Create or edit:

``` text
.github/workflows/build.yml
```

The workflow file defines:

-   Workflow name.
-   Events that trigger it.
-   Jobs.
-   Runner selection.
-   Environment variables.
-   Shell commands.
-   Artifact upload/download.
-   JFrog API requests.
-   Test conditions.
-   Cleanup logic, if enabled.

### 4.3 Workflow triggers

The original project workflow used:

``` yaml
on:
  push:
    branches:
      - main
  pull_request:
```

This means:

-   A push to `main` triggers the workflow.
-   Pull-request events trigger the workflow.
-   With no explicit `types`, GitHub uses its default pull-request
    activity types, including `opened`, `synchronize`, and `reopened`.

If `types` is explicitly configured, only the listed pull-request
activity types trigger the workflow. For example, setting only `edited`
would prevent the normal `opened` and `synchronize` events from
triggering it.

The current repository's `build.yml` is the source of truth for the
exact trigger configuration.

------------------------------------------------------------------------

## 5. Self-hosted runner setup

### 5.1 What is a self-hosted runner?

GitHub-hosted runners are machines provided and managed by GitHub. A
self-hosted runner is a machine controlled by the project owner that
receives and executes GitHub Actions jobs.

This project uses Ubuntu 24.04 running under WSL2 on the Windows
development machine.

The runner allows the workflow to use the local environment and
installed tools, including GCC.

### 5.2 Runner details

  Setting                   Value
  ------------------------- -------------------------------
  Runner name               `ubuntu-wsl-runner`
  Runner version observed   `2.338.2`
  Operating system          Ubuntu 24.04
  Architecture              X64
  Labels                    `self-hosted`, `Linux`, `X64`
  Installation directory    `~/actions-runner`
  Work directory            `_work`

### 5.3 Register the runner with GitHub

In the GitHub repository:

1.  Open **Settings**.
2.  Open **Actions → Runners**.
3.  Select **New self-hosted runner**.
4.  Select Linux and the appropriate architecture.
5.  Follow GitHub's displayed download, extraction, and configuration
    commands.
6.  Use the runner name `ubuntu-wsl-runner`.
7.  Keep the standard labels or ensure the workflow's `runs-on` labels
    match.
8.  Start the runner.

GitHub generates repository-specific registration commands and a
temporary registration token. Use the commands shown by GitHub at setup
time. Do not save the temporary registration token in this
documentation.

### 5.4 Start the runner

From the runner directory:

``` bash
cd ~/actions-runner
./run.sh
```

Keep the runner process running while jobs need to execute. The runner
must be online and idle/available for GitHub to assign a job.

The runner can be checked in:

**GitHub repository → Settings → Actions → Runners**

It should appear as online.

### 5.5 Runner labels and workflow selection

The workflow selects the runner with:

``` yaml
runs-on: [self-hosted, Linux, X64]
```

All labels in the list must match labels on the runner. If the labels do
not match, GitHub will leave the job queued while waiting for a
compatible runner.

### 5.6 Install required tools

The first build failed with:

``` text
gcc: command not found
```

GCC was then installed in the Ubuntu WSL environment.

Install the tools required by the workflow and test scripts:

``` bash
sudo apt update
sudo apt install -y build-essential curl zip unzip python3
```

Check the tools:

``` bash
gcc --version
curl --version
zip -v
unzip -v
python3 --version
```

The test script uses Python, so `python3` must be installed as well as
GCC. A later test run showed that GCC and archive/network tools were
available but `python3` was missing; this caused the test script to fail
until the missing dependency was addressed.

Because this is a self-hosted runner, installing a tool once on the
runner machine makes it available to future jobs. GitHub-hosted runner
images have a different preinstalled-tool environment.

### 5.7 Runner workspace

The runner uses `_work` as its work folder. GitHub Actions checks out
the repository into a job-specific directory under that folder.

Do not hard-code the workspace path in the workflow. Use GitHub Actions
context variables such as `${{ github.workspace }}` or normal relative
paths from the checked-out repository.

------------------------------------------------------------------------

## 6. GitHub repository secrets

The workflow needs credentials to upload to and download from JFrog
Artifactory.

Configure repository secrets:

1.  Open the GitHub repository.
2.  Select **Settings → Secrets and variables → Actions**.
3.  Select **New repository secret**.
4.  Add the secret names below.
5.  Enter the actual values from the JFrog configuration.

  Secret name     Purpose
  --------------- --------------------------------------------------
  `JFROG_URL`     Base URL of the Artifactory service
  `JFROG_TOKEN`   Authentication token used for JFrog API requests

The workflow accesses secrets using expressions such as:

``` yaml
${{ secrets.JFROG_URL }}
${{ secrets.JFROG_TOKEN }}
```

The actual values must never be written into the YAML file, committed to
GitHub, or printed in logs.

### 6.1 Secret naming

Secret names are case-sensitive in the workflow expression. The names
used in the project are:

``` text
JFROG_URL
JFROG_TOKEN
```

The URL secret is the base URL expected by the workflow. The project has
used the JFrog Artifactory service URL and appended the
repository/artifact path in the workflow.

Do not confuse the browser-facing Artifactory UI port with the
API/service URL used by the workflow. Check the actual value stored in
`JFROG_URL`.

### 6.2 Security practices

-   Use a JFrog access token with only the required repository
    permissions.
-   Never echo the token.
-   Avoid enabling shell tracing (`set -x`) around commands that use
    secrets.
-   Do not put credentials in artifact names or manifests.
-   Rotate a token if it has been exposed.
-   Prefer repository-level secrets when only this repository needs
    access.

------------------------------------------------------------------------

## 7. Workflow environment and artifact naming

The project uses these build values:

  Variable               Value or meaning
  ---------------------- -------------------------------------------
  `VERSION`              `1.0.0.3`
  `GIT_REPO_NAME`        `Jenkins-hello-world`
  `REPO`                 `jenkins-artifacts`
  `BUILD_TYPE`           `master` for main; `PR` for pull requests
  PR artifact folder     `PR`
  Main artifact folder   `master`
  Timezone               `Asia/Kolkata`
  Commit ID              Short 7-character commit hash

The timestamp format used by the project is:

``` text
%Y.%m.%d_%H.%M
```

The artifact filename pattern is:

``` text
1.0.0.3_<BUILD_TYPE>_<YYYY.MM.DD_HH.MM>_<SHORT_COMMIT>.zip
```

Examples:

``` text
1.0.0.3_master_2026.11.18_15.44_44a6b9f.zip
1.0.0.3_PR_2026.11.18_15.44_44a6b9f.zip
```

The PR artifact is stored in the `PR` folder in JFrog, and the
main-branch artifact is stored in the `master` folder. The PR number is
also represented in build metadata/type in the workflow's current naming
logic; verify the exact filename format in the current YAML before using
the examples in scripts or automation.

A typical timestamp command is:

``` bash
TZ=Asia/Kolkata date '+%Y.%m.%d_%H.%M'
```

A typical short commit command is:

``` bash
git rev-parse --short=7 HEAD
```

Use GitHub's event context to distinguish the main branch from a pull
request. For pull requests, the workflow should use the PR
number/context rather than assuming the source branch name is unique.

------------------------------------------------------------------------

## 8. Build job

The build job runs on the self-hosted runner.

The C application source file is:

``` text
hello.c
```

The project compile command is:

``` bash
gcc -Wall -Wextra hello.c -o a.out
```

The flags mean:

-   `-Wall`: enable a broad set of compiler warnings.
-   `-Wextra`: enable additional warnings.
-   `hello.c`: source file.
-   `-o a.out`: name the generated executable `a.out`.

A simple local check is:

``` bash
./a.out
```

The workflow should fail if compilation fails. GitHub Actions normally
stops a `run` step when a command exits with a non-zero status.

### Build metadata

The workflow records metadata such as:

-   Application version.
-   Repository/application name.
-   Branch or pull-request build type.
-   Build timestamp.
-   Full commit SHA.
-   Short commit SHA.

The metadata is written to `manifest.json` and packaged with the
executable.

------------------------------------------------------------------------

## 9. Package the artifact

The ZIP contains:

``` text
a.out
manifest.json
```

The manifest records the build information needed to identify the
artifact later.

The artifact is named using the version, build type, timestamp, and
short commit hash.

The workflow creates the ZIP and uploads it to the JFrog repository. The
ZIP is the deliverable that the test job later downloads.

The project has used a temporary GitHub Actions artifact between jobs in
earlier workflow revisions, with a retention period of one day. That
temporary artifact is an internal hand-off mechanism; the durable build
artifact is stored in JFrog. Check the current workflow to confirm
whether this hand-off is still used.

------------------------------------------------------------------------

## 10. Upload the artifact to JFrog Artifactory

### 10.1 JFrog repository

Repository key:

``` text
jenkins-artifacts
```

The workflow uploads the ZIP under a folder based on the build type:

``` text
jenkins-artifacts/master/<artifact-name>.zip
jenkins-artifacts/PR/<artifact-name>.zip
```

### 10.2 Authentication

The workflow uses:

-   `JFROG_URL`
-   `JFROG_TOKEN`

The token is sent as an authentication header for the JFrog API request.
The exact URL and request command should be read from the current
`build.yml`.

A generic upload pattern is:

``` bash
curl --fail --silent --show-error \
  -H "Authorization: Bearer ${JFROG_TOKEN}" \
  -T "${ZIP_NAME}" \
  "${JFROG_URL}/artifactory/${REPO}/${ARTIFACT_FOLDER}/${ZIP_NAME}"
```

This illustrates the project's bearer-token upload pattern. Keep the
actual endpoint consistent with the value stored in `JFROG_URL`; do not
append `/artifactory` twice if the secret already contains it.

`--fail` makes curl return a failure status for HTTP error responses.
`--show-error` displays useful errors while `--silent` avoids progress
output.

### 10.3 Verify upload

After a successful upload:

1.  Open the Artifactory UI.
2.  Navigate to the `jenkins-artifacts` repository.
3.  Open the `master` or `PR` folder.
4.  Confirm that the generated ZIP exists.
5.  Confirm the filename matches the workflow output.
6.  Confirm the ZIP contains `a.out` and `manifest.json`.

------------------------------------------------------------------------

## 11. Test job: download from JFrog and execute

The test job is designed to verify the artifact stored in JFrog.

The intended process is:

1.  Obtain the artifact filename and destination path from the
    build/upload job outputs.
2.  Download the ZIP from JFrog using `JFROG_URL` and `JFROG_TOKEN`.
3.  Extract the ZIP.
4.  Make the executable runnable if required.
5.  Run the test script.
6.  Fail the job if the program output does not match the expected
    output.

The project test script is:

``` text
tests/test_hello.sh
```

The test script checks the program's output against the expected output
derived from the source. It uses Python to parse/derive the expected
string, so Python 3 is a runner dependency.

The important validation is that the test job downloads the ZIP from
JFrog before executing the program. This verifies both artifact
publication and artifact retrieval, not just compilation.

### Why download from JFrog?

If the test only executes the original workspace executable, it does not
prove that:

-   The upload succeeded.
-   The stored artifact is retrievable.
-   The ZIP is valid.
-   The packaged executable works after extraction.

Downloading from JFrog validates the artifact delivery path end to end.

------------------------------------------------------------------------

## 12. Pull-request test control: `TEST_RUN=false`

The latest project decision uses a setting in the pull-request
description to control whether the test job runs.

The PR description is plain text. It is not a YAML Boolean input.

Example PR description:

``` text
Please review the changes.

TEST_RUN=false
```

The parser was designed to recognize a standalone setting with flexible
spacing/case and supported separators such as `:` or `=`. The last valid
setting is used. If no valid setting is found, the default is `true`.

Examples:

``` text
TEST_RUN=false
TEST_RUN = false
test_run: false
Test_Run = True
```

The intended behaviour is:

  PR description setting     Build   JFrog upload            Test
  ------------------------ ------- -------------- ---------------
  `TEST_RUN=true`              Yes            Yes             Yes
  `TEST_RUN=false`             Yes            Yes         Skipped
  Missing setting              Yes            Yes   Yes (default)

### Important distinction: string vs Boolean

The text in the PR description is a string. GitHub Actions expressions
can evaluate conditions to Boolean true/false, but the source text
itself is not a native YAML Boolean.

The workflow must:

1.  Read the PR description using GitHub's event/API data.
2.  Parse the setting as text.
3.  Normalize case and whitespace.
4.  Convert the parsed value into a Boolean decision.
5.  Use that Boolean result in the test job's `if:` condition.

Do not write a condition that treats the string `"false"` as false
automatically. A non-empty string is truthy in many programming
contexts.

The latest parser decision in this project uses the name `TEST_RUN` (not
the older `RUN_TEST` spelling). Keep the workflow and documentation
consistent with the current `build.yml`.

------------------------------------------------------------------------

## 13. Artifact cleanup for closed pull requests

An earlier GitHub Actions workflow revision implemented cleanup for old
PR artifacts.

The cleanup design was:

-   Search the JFrog `PR/` folder for ZIP artifacts older than seven
    days.
-   Retrieve the relevant GitHub pull-request states.
-   Delete an old PR artifact only when its corresponding pull request
    is confirmed `closed`.
-   Keep artifacts for open PRs.
-   Keep artifacts when the PR cannot be found or its state cannot be
    confirmed.
-   Closed PRs include both merged and unmerged PRs.
-   The cleanup job was designed to run as part of workflow executions,
    not only on a PR-closed event.

The JFrog search used AQL with a creation-date cutoff equivalent to:

``` text
created before 7 days ago
```

The cleanup process must be conservative: do not delete an artifact
merely because it is old if the PR is still open or its state is
unknown.

**Current-status warning:** Cleanup was implemented in an earlier
workflow version, but the project history does not conclusively
establish that the latest `build.yml` still contains it. Check the
current file before assuming cleanup is active.

### Cleanup security

The token used for cleanup needs permission to search and delete
artifacts in the relevant JFrog repository. Keep that permission scoped
to the required repository if possible. Log artifact paths and deletion
results, but never log the token.

------------------------------------------------------------------------

## 14. GitHub Actions workflow concepts used

  -----------------------------------------------------------------------
  YAML key / concept                  Purpose
  ----------------------------------- -----------------------------------
  `name`                              Name displayed in the Actions tab

  `on`                                Events that trigger the workflow

  `push`                              Trigger on a push event

  `pull_request`                      Trigger on a pull-request event

  `jobs`                              Defines the jobs in the workflow

  `runs-on`                           Selects the runner

  `steps`                             Ordered operations within a job

  `uses`                              Runs a reusable action

  `run`                               Executes shell commands

  `env`                               Defines environment variables

  `secrets`                           Accesses encrypted GitHub secrets

  `with`                              Passes inputs to an action

  `needs`                             Declares job dependencies

  `if`                                Conditionally runs a job or step

  `outputs`                           Shares values from a job/step

  `always()`                          Allows a step/job to run even after
                                      an earlier failure, subject to job
                                      dependency and condition rules
  -----------------------------------------------------------------------

### Jobs and dependencies

When build, upload, test, and cleanup are separate jobs, use `needs` to
express their dependency order. A test job needs the upload job to
complete before it downloads the artifact.

If cleanup must run even after a build/test failure, its condition must
deliberately account for failure/cancellation and its dependencies.
`always()` is commonly used for this, but it should be applied carefully
so cleanup does not run before required information is available.

------------------------------------------------------------------------

## 15. How to monitor workflow execution

1.  Open the GitHub repository.
2.  Select the **Actions** tab.
3.  Select **C Build Pipeline**.
4.  Open the run associated with the commit or pull request.
5.  Select each job to inspect its logs.

A normal successful run should show the build and upload stages as
successful. The test stage should either pass or be explicitly skipped
according to the PR setting.

When a job remains queued, check that `ubuntu-wsl-runner` is online and
that its labels match the workflow's `runs-on` list.

------------------------------------------------------------------------

## 16. Common errors and troubleshooting

### `gcc: command not found`

**Cause:** GCC is not installed on the self-hosted runner, or the
workflow is using a different runner.

**Fix:**

``` bash
sudo apt update
sudo apt install -y build-essential
gcc --version
```

### Runner is offline

**Cause:** The runner process is not running, the WSL environment is
stopped, or the runner has lost its GitHub connection.

**Fix:**

``` bash
cd ~/actions-runner
./run.sh
```

Then check the runner status in repository settings.

### Job is waiting for a runner

**Cause:** No online runner matches all labels in `runs-on`.

**Fix:** Confirm the runner has `self-hosted`, `Linux`, and `X64`
labels, and check that the workflow uses the same labels.

### `python3: command not found`

**Cause:** Python 3 is missing from the self-hosted runner.

**Fix:**

``` bash
sudo apt update
sudo apt install -y python3
python3 --version
```

### JFrog upload returns an HTTP error

Check:

-   `JFROG_URL` is correct.
-   `JFROG_TOKEN` is valid and not expired.
-   The token has deploy/write permission.
-   Repository key is exactly `jenkins-artifacts`.
-   The destination folder and artifact filename are correct.
-   The workflow is not duplicating `/artifactory` in the URL.

Use `curl --fail --show-error` so HTTP failures return a non-zero exit
status.

### JFrog download fails

Check:

-   The upload job completed successfully.
-   The test job is using the same artifact name/path.
-   The token has read permission.
-   The URL is correct.
-   The ZIP exists in the expected `PR` or `master` folder.

### Test runs even when `TEST_RUN=false`

Check:

-   The PR description contains a valid standalone setting.
-   The workflow is reading the correct PR body.
-   The parser handles case, whitespace, and separators.
-   The parsed value is converted to a Boolean.
-   The test job's `if:` condition uses the parsed output.
-   The workflow run is using the latest commit containing the YAML
    change.

### Test is skipped unexpectedly

Check:

-   Whether the PR description contains a later valid setting that
    overrides the earlier one.
-   Whether the parser's default is `true`.
-   Whether the job output is passed correctly between jobs.
-   Whether the `needs` dependency or another condition prevents the job
    from starting.

### ZIP or executable is missing

Check that the ZIP includes:

``` text
a.out
manifest.json
```

Then inspect the downloaded ZIP and ensure the test job extracts it into
the expected directory before execution.

------------------------------------------------------------------------

## 17. Security and maintenance checklist

-   [ ] Keep `JFROG_URL` and `JFROG_TOKEN` in GitHub Actions secrets.
-   [ ] Never commit token values.
-   [ ] Use least-privilege JFrog permissions.
-   [ ] Keep the self-hosted runner patched and secure.
-   [ ] Keep the runner online when workflow execution is expected.
-   [ ] Confirm the workflow uses the intended runner labels.
-   [ ] Keep required dependencies installed (`gcc`, `curl`, `zip`,
    `unzip`, `python3`).
-   [ ] Review workflow logs for accidental secret exposure.
-   [ ] Confirm PR test-control defaults.
-   [ ] Confirm the test job downloads from JFrog.
-   [ ] Confirm artifact paths and naming.
-   [ ] Verify cleanup logic before relying on automated deletion.
-   [ ] Review GitHub Actions permissions and third-party action
    versions.

------------------------------------------------------------------------

## 18. End-to-end workflow summary

``` text
Developer pushes to main or opens/updates a PR
                     |
                     v
        GitHub Actions event is triggered
                     |
                     v
        Select self-hosted Ubuntu runner
                     |
                     v
             Checkout repository
                     |
                     v
          Compile hello.c using GCC
                     |
                     v
       Generate timestamp and commit metadata
                     |
                     v
        Create manifest.json and ZIP file
                     |
                     v
        Upload ZIP to JFrog Artifactory
                     |
                     v
       Read TEST_RUN from PR description
                     |
            +--------+--------+
            |                 |
       TEST_RUN=false    TEST_RUN=true
            |                 |
            v                 v
        Skip tests       Download ZIP from JFrog
                              |
                              v
                         Extract ZIP
                              |
                              v
                         Run test script
                              |
                              v
                       Validate output
                              |
                              v
                       Report job result
```

If the cleanup job is present and enabled, it separately searches for PR
artifacts older than seven days and deletes only those associated with
pull requests confirmed closed.

**Final result:** GitHub Actions automates the C build on the
self-hosted Ubuntu runner, publishes versioned artifacts to JFrog
Artifactory, and can validate the exact uploaded artifact by downloading
and executing it. Pull-request description control determines whether
the test job runs, while cleanup can manage old artifacts from closed
PRs.


--------------------------------------------------------------------------

## 19. Email notifications for pull requests (December 2026 update)

Email notifications were added to the GitHub Actions work so the people
responsible for a change can receive the pipeline result. The test scenario
uses two GitHub accounts:

- `TDPATEL1` — repository owner.
- `TDPATEL-2` — second account used to create a pull request.

### 19.1 Recipient behavior and an important limitation

The recipient must be chosen deliberately. The email associated with the
latest commit is not necessarily the email address of the person who opened
the pull request.

For example:

1. `TDPATEL-2` opens a pull request.
2. `TDPATEL1` later pushes another commit to that same pull request.
3. The latest commit's author/committer email may now belong to
   `TDPATEL1`, even though `TDPATEL-2` remains the PR creator.

Therefore, **latest committer email must not be described as the PR
creator's email**.

The recipient approach discussed for the Actions workflow is:

- Obtain the email associated with the commit/event being built, using
  the workflow's Git metadata/event context.
- Read the repository-owner email from the `.repoowner` file.
- Remove duplicate email addresses before sending.

This approach notifies the current commit-related address and the
repository-owner address. It does **not**, by itself, guarantee that the
original PR author receives an email after another person pushes a commit.

### 19.2 Public and private GitHub email addresses

A GitHub user's public profile email may be blank. A private GitHub
noreply address may be used for commits instead of the user's personal
email. Also, the email shown by `git log` is the author/committer value
recorded in the commit; it is not proof that the address is verified,
deliverable, or belongs to the PR opener.

Do not assume that cloning a repository exposes every contributor's
private email address. Git history contains the email values recorded in
commits, not a directory of all GitHub account email addresses.

### 19.3 Repository owner address file

The workflow's recipient design uses a root-level file named:

```text
.repoowner
```

It should contain the intended repository-owner email address, for
example one email address on a single line. Keep this file free of SMTP
passwords, GitHub tokens, and JFrog tokens.

The workflow should:

1. Check that `.repoowner` exists and is non-empty.
2. Read and validate the address.
3. Combine it with the commit-related recipient, if available.
4. Normalize and de-duplicate the addresses.
5. Avoid printing sensitive or unnecessary personal information in logs.

If `.repoowner` is missing or invalid, the notification step should fail
clearly or follow an explicitly documented fallback. It should not
silently send to an unintended address.

### 19.4 Gmail SMTP configuration

The Actions email implementation discussed in the project uses Gmail
SMTP. The following repository Actions secrets were proposed:

| Secret | Purpose |
|---|---|
| `SMTP_SERVER` | Gmail SMTP host |
| `SMTP_PORT` | SMTP port |
| `SMTP_USERNAME` | Gmail sender account |
| `SMTP_PASSWORD` | Gmail App Password |

Store these values under **Repository → Settings → Secrets and variables
→ Actions**. Use a Google App Password where applicable; do not place the
sender password directly in `build.yml`, `.repoowner`, or the repository.

The project history does not conclusively establish that the final
notification job has been merged and successfully tested. Confirm the
current YAML and GitHub repository secrets before treating these names
and the notification job as active configuration.

### 19.5 Notification job dependencies and failure behavior

The workflow has separate build, upload, and test jobs. A notification job
that must wait for all three can declare:

```yaml
needs: [build, upload, test]
```

By default, a job with `needs` is skipped if a required job fails or is
skipped. Consequently, the example above does **not** guarantee that an
email notification will be sent for failed builds or skipped tests.

If the notification must report both success and failure, configure its
job-level condition deliberately, for example with `always()`, and then
inspect the results of the required jobs (`needs.<job>.result`) to build
an accurate status message. The notification job must not report success
merely because it ran.

Also consider the intended `TEST_RUN=false` behavior: if the test job is
skipped by design, the notification should describe it as skipped by
configuration rather than as a pipeline failure. If a prerequisite job
fails, the notification should still be able to run and report that
failure.

A simplified structural example is:

```yaml
notify:
  needs: [build, upload, test]
  if: always()
  runs-on: [self-hosted, Linux, X64]
  steps:
    - name: Prepare and send notification
      run: |
        echo "Inspect needs.build.result, needs.upload.result, and needs.test.result"
```

This is a structural example, not a complete SMTP implementation. Keep
the actual email action/script and secret references in the repository's
current workflow.

### 19.6 Email verification test matrix

Test the real workflow with both GitHub accounts and verify the delivered
recipient list:

| Scenario | What to verify |
|---|---|
| PR opened by `TDPATEL-2` | Commit-related recipient and repository-owner address are handled as intended |
| New commit pushed by `TDPATEL1` to the same PR | The workflow does not mistake the latest committer for the original PR creator |
| Build fails | Failure notification is still sent if that is the requirement |
| Upload fails | Email reports upload failure, not success |
| `TEST_RUN=false` | Test is reported as intentionally skipped |
| Duplicate address | Recipient is included only once |
| Missing `.repoowner` | Clear, safe behavior; no unintended recipient |
| SMTP authentication fails | Logs show a useful error without exposing the App Password |

Do not mark PR-author email delivery as complete until the original PR
author's address is obtained through a reliable, authorized source and
the two-account test confirms the behavior.

--------------------------------------------------------------------------

## 20. Updated implementation status

The following status separates established project configuration from
items that still require checking in the live repository:

| Area | Status based on project history |
|---|---|
| Self-hosted Ubuntu 24.04 WSL2 runner | Set up and used |
| GCC build and JFrog artifact upload | Implemented in the workflow |
| Test by downloading the artifact from JFrog | Implemented in the workflow design |
| `TEST_RUN` PR-description parsing | Implemented; verify latest committed YAML |
| Main/PR artifact folders | `master/` and `PR/` |
| Cleanup of old artifacts for closed PRs | Implemented in an earlier revision; verify it remains in current YAML |
| Gmail SMTP notification job | Discussed/configuration planned; verify merge and successful test |
| Commit-related email plus `.repoowner` recipient approach | Selected approach; verify current code and real delivery |
| Guaranteed notification to original PR author | Not established by commit-email lookup alone |

### Final maintenance rule

The repository's `.github/workflows/build.yml` is the source of truth
for what is currently active. This setup guide records the implementation
and decisions discussed through 11 December 2026, but should be updated
again whenever the workflow YAML, repository secrets, runner labels, or
notification recipient logic changes.
