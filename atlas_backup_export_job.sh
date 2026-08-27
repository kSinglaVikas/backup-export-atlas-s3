#!/usr/bin/env bash
set -euo pipefail

# Atlas Backup Export Job
# - Finds the latest completed snapshot for a cluster
# - Ensures an export destination bucket exists
# - Creates an export job for that snapshot
# - Optionally watches the job until completion

CLUSTER_NAME="${CLUSTER_NAME:-<your-cluster-name>}"
BUCKET_NAME="${BUCKET_NAME:-<your-export-bucket-name>}"
IAM_ROLE_ID="${IAM_ROLE_ID:-<your-atlas-cloud-provider-access-role-id>}"
CLOUD_PROVIDER="${CLOUD_PROVIDER:-AWS}"
WATCH_JOB="${WATCH_JOB:-true}"
CUSTOM_DATA="${CUSTOM_DATA:-}"

log() {
  printf '[%s] %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*"
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

json_array() {
  # Atlas CLI JSON responses can be either a plain array or an object with "results".
  jq 'if type == "array" then . else (.results // []) end'
}

require_cmd atlas
require_cmd jq

if [[ "$CLUSTER_NAME" == "<your-cluster-name>" || "$BUCKET_NAME" == "<your-export-bucket-name>" || "$IAM_ROLE_ID" == "<your-atlas-cloud-provider-access-role-id>" ]]; then
  echo "Please set CLUSTER_NAME, BUCKET_NAME, and IAM_ROLE_ID before running this script." >&2
  exit 1
fi

log "Starting Atlas backup export job"
log "Cluster: ${CLUSTER_NAME} | Bucket: ${BUCKET_NAME} | Role: ${IAM_ROLE_ID}"

# 1) Confirm cluster and infer MongoDB version for custom data when not provided.
cluster_json="$(atlas clusters list --output json)"
cluster_row="$(printf '%s' "$cluster_json" | json_array | jq -c --arg name "$CLUSTER_NAME" '.[] | select(.name == $name)')"

if [[ -z "$cluster_row" ]]; then
  echo "Cluster not found: ${CLUSTER_NAME}" >&2
  exit 1
fi

cluster_state="$(printf '%s' "$cluster_row" | jq -r '.stateName // .state // "UNKNOWN"')"
cluster_mdb_version="$(printf '%s' "$cluster_row" | jq -r '.mongoDBVersion // .mongodbMajorVersion // "unknown"')"
log "Cluster found with state=${cluster_state}, mongoDBVersion=${cluster_mdb_version}"

if [[ -z "$CUSTOM_DATA" ]]; then
  CUSTOM_DATA="ver=${cluster_mdb_version}"
fi

# 2) Get latest completed snapshot.
snapshots_json="$(atlas backups snapshots list "$CLUSTER_NAME" --output json)"
snapshot_id="$(printf '%s' "$snapshots_json" \
  | json_array \
  | jq -r '
      map(select(((.status // "") | ascii_downcase) == "completed"))
      | sort_by(.createdAt // .createdDate // "")
      | last
      | .id // empty
    ')"


if [[ -z "$snapshot_id" ]]; then
  echo "No completed snapshots found for cluster: ${CLUSTER_NAME}" >&2
  exit 1
fi
log "Latest completed snapshot: ${snapshot_id}"

# 3) Ensure IAM role is visible in Atlas cloud provider access list.
role_found="$(atlas api cloudProviderAccess listCloudProviderAccess --version 2023-01-01 --output json \
  | jq -r --arg role "$IAM_ROLE_ID" '.awsIamRoles[]? | select(.roleId == $role) | .roleId' \
  | head -n 1)"

if [[ -z "$role_found" ]]; then
  echo "IAM roleId not found in Atlas cloud provider access: ${IAM_ROLE_ID}" >&2
  exit 1
fi
log "Verified IAM roleId in cloud provider access: ${IAM_ROLE_ID}"

# 4) Find or create export bucket destination.
get_bucket_id() {
  atlas backups exports buckets list --output json \
    | json_array \
    | jq -r --arg bucket "$BUCKET_NAME" --arg role "$IAM_ROLE_ID" '
        .[]
        | select((.bucketName == $bucket) and (.iamRoleId == $role))
        | ._id
      ' \
    | head -n 1
}

bucket_id="$(get_bucket_id || true)"
if [[ -z "$bucket_id" ]]; then
  log "Export bucket not found. Creating destination bucket: ${BUCKET_NAME}"
  atlas backups exports buckets create "$BUCKET_NAME" \
    --cloudProvider "$CLOUD_PROVIDER" \
    --iamRoleId "$IAM_ROLE_ID" >/dev/null
  bucket_id="$(get_bucket_id || true)"
fi

if [[ -z "$bucket_id" ]]; then
  echo "Failed to resolve export bucket ID for ${BUCKET_NAME}" >&2
  exit 1
fi
log "Export bucket ID: ${bucket_id}"

# 5) Create export job.
job_json="$(atlas backups exports jobs create \
  --bucketId "$bucket_id" \
  --clusterName "$CLUSTER_NAME" \
  --customData "$CUSTOM_DATA" \
  --snapshotId "$snapshot_id" \
  --output json)"

export_job_id="$(printf '%s' "$job_json" | jq -r '.id // empty')"
if [[ -z "$export_job_id" ]]; then
  # Fallback: resolve the most recent matching queued/in-progress job.
  export_job_id="$(atlas backups exports jobs list "$CLUSTER_NAME" --output json \
    | json_array \
    | jq -r --arg bucket "$bucket_id" --arg snap "$snapshot_id" '
        map(select(.exportBucketId == $bucket and .snapshotId == $snap))
        | sort_by(.createdAt // .createdDate // "")
        | reverse
        | .[0].id // empty
      ')"
fi

if [[ -z "$export_job_id" ]]; then
  echo "Export job was created, but no job ID could be resolved." >&2
  exit 1
fi

log "Export job ID: ${export_job_id}"

# 6) Print current status.
atlas backups exports jobs list "$CLUSTER_NAME"

# 7) Optional watch.
case "$WATCH_JOB" in
  true|TRUE|True)
  log "Watching export job until terminal state"
  atlas backups exports jobs watch "$export_job_id" --clusterName "$CLUSTER_NAME"
  ;;
  *)
  log "WATCH_JOB=false, skipping watch"
  ;;
esac

log "Done"

echo
printf 'clusterName=%s\n' "$CLUSTER_NAME"
printf 'iamRoleId=%s\n' "$IAM_ROLE_ID"
printf 'bucketId=%s\n' "$bucket_id"
printf 'snapshotId=%s\n' "$snapshot_id"
printf 'exportJobId=%s\n' "$export_job_id"
