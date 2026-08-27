# Jenkins Setup

`Jenkinsfile` submits an Atlas backup export, then waits for it to reach a terminal state. The build remains running, but it releases the Jenkins executor while sleeping; an executor is allocated only to submit the job and perform each status check.

## Requirements

- Jenkins Pipeline, Credentials Binding, and Pipeline: Nodes and Processes plugins.
- A Jenkins agent labeled `atlas-cli` by default. It must have Bash, [Atlas CLI](https://www.mongodb.com/docs/atlas/cli/current/install-atlas-cli/), and [`jq`](https://jqlang.org/download/) installed and available on `PATH`.
- Network access from that agent to Atlas API endpoints.
- A Jenkins service account with permission to use the required credentials and run this pipeline.

## Atlas service account

Create a dedicated Atlas programmatic API key for Jenkins. Do not use a human user's API key.

Assign the least-privileged Atlas project role that permits this workflow. It must be able to:

- Read cluster details and backup snapshots.
- Read cloud provider access configuration.
- List or create export buckets.
- Create, list, and monitor backup export jobs.

Use a non-production project first to confirm the exact custom role or built-in role meets these permissions. The key is restricted to the Atlas project that owns the source cluster. If your Atlas organization uses IP access lists for API keys, allow the Jenkins agents' egress IP addresses.

## Jenkins credentials

Create these credentials at the folder level that owns the pipeline. The credential IDs below are referenced directly by `Jenkinsfile`.

| Credential ID | Jenkins type | Value |
| --- | --- | --- |
| `atlas-api-key` | Username with password | Atlas API public key as username; private key as password |
| `atlas-project-id` | Secret text | Source Atlas project ID |
| `atlas-cluster-name` | Secret text | Source cluster name |
| `atlas-export-bucket-name` | Secret text | Configured Atlas export destination bucket name |
| `atlas-iam-role-id` | Secret text | Atlas cloud provider access `roleId` used by the destination bucket |

The pipeline maps the first two credentials to `MCLI_PUBLIC_API_KEY`, `MCLI_PRIVATE_API_KEY`, and `MCLI_PROJECT_ID`, which the Atlas CLI reads non-interactively. Credential Binding masks their values in console output. Keep the pipeline repository private and restrict Jenkins job configuration permissions.

## Create the pipeline job

1. Create a Pipeline job or Multibranch Pipeline pointing to this repository.
2. Set the script path to `Jenkinsfile`.
3. Ensure the job can access the credentials above.
4. Verify an agent has the `atlas-cli` label, or change the `ATLAS_AGENT_LABEL` build parameter.
5. Run a manual build and check that it reports the submitted `EXPORT_JOB_ID`.

The Jenkinsfile schedules a daily build at `03:30` in the Jenkins controller's time zone. Change `cron('30 3 * * *')` if a different cadence or time zone is required.

## Build parameters

| Parameter | Default | Purpose |
| --- | --- | --- |
| `ATLAS_AGENT_LABEL` | `atlas-cli` | Jenkins label for agents that have the required CLI tools. |
| `POLL_INTERVAL_MINUTES` | `5` | Delay between short Atlas status checks. |
| `EXPORT_TIMEOUT_HOURS` | `12` | Maximum elapsed time before Jenkins marks the build failed. |

The submission always sets `WATCH_JOB=false`: Jenkins performs the wait itself. This lets the pipeline sleep without retaining an executor and fails the build when Atlas reports `Failed` or `Cancelled`. Jenkins prevents overlapping scheduled runs with `disableConcurrentBuilds()`.
