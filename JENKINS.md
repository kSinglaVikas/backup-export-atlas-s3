# Jenkins Setup

`Jenkinsfile` submits an Atlas backup export, then waits for it to reach a terminal state. The build remains running, but it releases the Jenkins executor while sleeping; an executor is allocated only to submit the job and perform each status check.

## Requirements

- Jenkins Pipeline, Credentials Binding, and Pipeline: Nodes and Processes plugins.
- A Jenkins agent labeled `atlas-cli` by default. It must have Bash, [Atlas CLI](https://www.mongodb.com/docs/atlas/cli/current/install-atlas-cli/), and [`jq`](https://jqlang.org/download/) installed and available on `PATH`.
- Network access from that agent to Atlas API endpoints.
- A Jenkins service account with permission to use the required credentials and run this pipeline.

## Atlas service account

Create a dedicated Atlas programmatic API key for Jenkins. Do not use a human user's API key.

According to Atlas [required access for Cloud Backup exports](https://www.mongodb.com/docs/atlas/backup/cloud-backup/export/aws-s3/?interface=atlas-cli#required-access), assign the service account these project roles:

- `Project Backup Manager` or `Project Owner`: required to configure or manage the export bucket.
- `Project Backup Export Operator` or `Project Owner`: required to create, list, and monitor export jobs.

Assign both non-owner roles to minimize permissions. `Project Owner` satisfies both requirements, but grants broader access. This job does not create or manage Cloud Backup object storage private endpoints; that operation requires `Project Owner`.

The key is restricted to the Atlas project that owns the source cluster. If your Atlas organization uses IP access lists for API keys, allow the Jenkins agents' egress IP addresses.

## Jenkins credentials

Create this credential at the folder level that owns the pipeline. Its ID is referenced directly by `Jenkinsfile`.

| Credential ID | Jenkins type | Value |
| --- | --- | --- |
| `atlas-api-key` | Username with password | Atlas API public key as username; private key as password |

The pipeline maps this credential to `MCLI_PUBLIC_API_KEY` and `MCLI_PRIVATE_API_KEY`, which the Atlas CLI reads non-interactively. Credential Binding masks their values in console output. Keep the pipeline repository private and restrict Jenkins job configuration permissions.

`ATLAS_PROJECT_ID`, `CLUSTER_NAME`, `BUCKET_NAME`, and `IAM_ROLE_ID` are non-secret identifiers. Configure them as Jenkins build parameters, described below.

## Create the pipeline job

1. Create a Pipeline job or Multibranch Pipeline pointing to this repository.
2. Set the script path to `Jenkinsfile`.
3. Ensure the job can access the `atlas-api-key` credential.
4. Verify an agent has the `atlas-cli` label, or change the `ATLAS_AGENT_LABEL` build parameter.
5. Run a manual build and check that it reports the submitted `EXPORT_JOB_ID`.

The Jenkinsfile schedules a daily build at `03:30` in the Jenkins controller's time zone. Change `cron('30 3 * * *')` if a different cadence or time zone is required.

## Build parameters

| Parameter | Default | Purpose |
| --- | --- | --- |
| `ATLAS_AGENT_LABEL` | `atlas-cli` | Jenkins label for agents that have the required CLI tools. |
| `ATLAS_PROJECT_ID` | Empty | Atlas project ID that owns the source cluster. |
| `CLUSTER_NAME` | Empty | Atlas source cluster name. |
| `BUCKET_NAME` | Empty | Atlas export destination bucket name. |
| `IAM_ROLE_ID` | Empty | Atlas cloud provider access `roleId` used by the destination bucket. |
| `POLL_INTERVAL_MINUTES` | `5` | Delay between short Atlas status checks. |
| `EXPORT_TIMEOUT_HOURS` | `12` | Maximum elapsed time before Jenkins marks the build failed. |

The submission always sets `WATCH_JOB=false`: Jenkins performs the wait itself. This lets the pipeline sleep without retaining an executor and fails the build when Atlas reports `Failed` or `Cancelled`. Jenkins prevents overlapping scheduled runs with `disableConcurrentBuilds()`.
