# Atlas Backup Export Runbook and Job

This workspace contains an automated job script that reproduces the known-good Atlas backup export flow and always uses the latest completed snapshot.

## Files

- `atlas_backup_export_job.sh`: End-to-end export job automation
- `Jenkinsfile`: Pipeline that submits and monitors an export without holding an executor between polls
- [JENKINS.md](JENKINS.md): Jenkins agent, credentials, service-account, and scheduling setup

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

- [Install Atlas CLI.](https://www.mongodb.com/docs/atlas/cli/current/install-atlas-cli/)
- [Install `jq`.](https://stedolan.github.io/jq/download/)
- [Setup Unified AWS Access](https://www.mongodb.com/docs/atlas/security/set-up-unified-aws-access/?interface=atlas-ui)
- [Required Atlas permissions for backup export operations](https://www.mongodb.com/docs/atlas/backup/cloud-backup/export/aws-s3/?interface=atlas-cli#prerequisites)

## Environment setup


1. Authenticate with Atlas CLI:

  ```bash
  atlas auth login
  ```

2. Get Atlas Organization and Project IDs, then set the project ID:

  ```bash
  atlas org list
  atlas config set org_id <your-org-id>
  atlas projects list --orgId <your-org-id>
  atlas config set project_id <your-project-id>
  ```

3. Confirm access and locate required values:

  ```bash
  atlas clusters list
  atlas api cloudProviderAccess listCloudProviderAccess --version 2023-01-01  # Look for roleId
  ```

4. Export environment variables for this job:

  ```bash
  export CLUSTER_NAME=<your-cluster-name>
  export BUCKET_NAME=<your-export-bucket-name>
  export IAM_ROLE_ID=<your-atlas-cloud-provider-access-role-id>
  export CLOUD_PROVIDER=AWS
  export WATCH_JOB=true
  ```

## Run the job script:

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
atlas backups exports buckets list  # Check if the bucket already exists
atlas backups exports buckets create $BUCKET_NAME --cloudProvider AWS --iamRoleId $IAM_ROLE_ID # Required for first run only
atlas backups exports buckets list
atlas backups exports jobs create \
  --bucketId <bucket-id> \
  --clusterName $CLUSTER_NAME \
  --customData ver='8.3.8' \
  --snapshotId <latest-completed-snapshot-id>
atlas backups exports jobs list $CLUSTER_NAME
atlas backups exports jobs watch <job-id> --clusterName $CLUSTER_NAME
```

## Notes

- The job intentionally picks the latest completed snapshot each run.
- If the export bucket already exists with the same name and role, it is reused.
- Watch mode requires `--clusterName` for `atlas backups exports jobs watch`.
- Atlas backup export guide: https://www.mongodb.com/docs/atlas/backup/cloud-backup/export/?interface=atlas-cli
- Atlas backup export to AWS S3: https://www.mongodb.com/docs/atlas/backup/cloud-backup/export/aws-s3/?interface=atlas-cli
- Exported data format reference: https://www.mongodb.com/docs/atlas/backup/cloud-backup/export/?cloud-provider=aws&connection-type=public&interface=atlas-cli#exported-data-format
