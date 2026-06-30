# Atlas Backup Export Runbook and Job

This workspace contains an automated job script that reproduces the known-good Atlas backup export flow and always uses the latest completed snapshot.

## Files

- `atlas_backup_export_job.sh`: End-to-end export job automation

## What the job does

1. Confirms the target cluster exists.
2. Detects MongoDB version and sets `CUSTOM_DATA` (default `ver=<version>`).
3. Finds the latest snapshot with status `completed`.
4. Verifies the Atlas cloud provider access role (`iamRoleId`).
5. Finds or creates the export destination bucket.
6. Creates the export job for the latest completed snapshot.
7. Lists jobs and optionally watches the created job.

## Default values (from your successful run)

- `CLUSTER_NAME=<your-cluster-name>`
- `BUCKET_NAME=<your-export-bucket-name>`
- `IAM_ROLE_ID=<your-atlas-cloud-provider-access-role-id>`
- `CLOUD_PROVIDER=AWS`
- `WATCH_JOB=true`

## Prerequisites

- Atlas CLI installed and authenticated (`atlas auth login`)
- `jq` installed
- Required Atlas permissions for backup export operations

## Pre-req setup steps

1. Install Atlas CLI.
2. Install `jq`.
3. Authenticate with Atlas CLI:

  ```bash
  atlas auth login
  ```

4. Set your target Atlas project (if needed):

  ```bash
  atlas config set project_id <your-project-id>
  ```

5. Confirm access and locate required values:

  ```bash
  atlas clusters list
  atlas api cloudProviderAccess listCloudProviderAccess --version 2023-01-01
  ```

6. Export environment variables for this job:

  ```bash
  export CLUSTER_NAME=<your-cluster-name>
  export BUCKET_NAME=<your-export-bucket-name>
  export IAM_ROLE_ID=<your-atlas-cloud-provider-access-role-id>
  export CLOUD_PROVIDER=AWS
  export WATCH_JOB=true
  ```

## Run manually

```bash
chmod +x ./atlas_backup_export_job.sh
./atlas_backup_export_job.sh
```

## Override variables

```bash
CLUSTER_NAME=Cluster0 \
BUCKET_NAME=<your-export-bucket-name> \
IAM_ROLE_ID=<your-atlas-cloud-provider-access-role-id> \
WATCH_JOB=false \
./atlas_backup_export_job.sh
```

## Schedule as a cron job (example)

Run every day at 03:30 UTC:

```cron
30 3 * * * cd /Users/vikas.k.singla/working/backup-export && /bin/bash ./atlas_backup_export_job.sh >> ./backup-export.log 2>&1
```

## Equivalent manual sequence (reference)

```bash
atlas clusters list
atlas backups snapshots list Cluster0
atlas api cloudProviderAccess listCloudProviderAccess --version 2023-01-01
atlas backups exports buckets create <your-export-bucket-name> --cloudProvider AWS --iamRoleId <your-atlas-cloud-provider-access-role-id>
atlas backups exports buckets list
atlas backups exports jobs create \
  --bucketId <bucket-id> \
  --clusterName <your-cluster-name> \
  --customData ver=<mongodb-version> \
  --snapshotId <latest-completed-snapshot-id>
atlas backups exports jobs list <your-cluster-name>
atlas backups exports jobs watch <job-id> --clusterName <your-cluster-name>
```

## Notes

- The job intentionally picks the latest completed snapshot each run.
- If the export bucket already exists with the same name and role, it is reused.
- Watch mode requires `--clusterName` for `atlas backups exports jobs watch`.
- Exported data format reference: https://www.mongodb.com/docs/atlas/backup/cloud-backup/export/?cloud-provider=aws&connection-type=public&interface=atlas-cli#exported-data-format
