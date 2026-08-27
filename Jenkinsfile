pipeline {
  agent none

  parameters {
    string(name: 'ATLAS_AGENT_LABEL', defaultValue: 'atlas-cli', description: 'Label of an agent with Bash, Atlas CLI, and jq installed.')
    string(name: 'POLL_INTERVAL_MINUTES', defaultValue: '5', description: 'Minutes to wait between Atlas export status checks.')
    string(name: 'EXPORT_TIMEOUT_HOURS', defaultValue: '12', description: 'Maximum time to wait for the export to finish.')
  }

  triggers {
    cron('30 3 * * *')
  }

  options {
    timestamps()
    disableConcurrentBuilds()
  }

  stages {
    stage('Submit Atlas export') {
      agent { label "${params.ATLAS_AGENT_LABEL}" }
      steps {
        withCredentials([
          usernamePassword(credentialsId: 'atlas-api-key', usernameVariable: 'MCLI_PUBLIC_API_KEY', passwordVariable: 'MCLI_PRIVATE_API_KEY'),
          string(credentialsId: 'atlas-project-id', variable: 'MCLI_PROJECT_ID'),
          string(credentialsId: 'atlas-cluster-name', variable: 'CLUSTER_NAME'),
          string(credentialsId: 'atlas-export-bucket-name', variable: 'BUCKET_NAME'),
          string(credentialsId: 'atlas-iam-role-id', variable: 'IAM_ROLE_ID')
        ]) {
          script {
            def jobOutput = sh(
              script: 'WATCH_JOB=false CLOUD_PROVIDER=AWS /bin/bash ./atlas_backup_export_job.sh',
              returnStdout: true
            )
            def jobMatch = jobOutput =~ /(?m)^exportJobId=(.+)$/
            if (!jobMatch.find()) {
              error('The export script completed without reporting exportJobId.')
            }
            env.EXPORT_JOB_ID = jobMatch.group(1).trim()
          }
        }
        echo "Submitted Atlas export job ${env.EXPORT_JOB_ID}"
      }
    }

    stage('Wait for Atlas export') {
      steps {
        script {
          timeout(time: params.EXPORT_TIMEOUT_HOURS as Integer, unit: 'HOURS') {
            waitUntil(initialRecurrencePeriod: 60000) {
              def exportState = ''

              node(params.ATLAS_AGENT_LABEL) {
                withCredentials([
                  usernamePassword(credentialsId: 'atlas-api-key', usernameVariable: 'MCLI_PUBLIC_API_KEY', passwordVariable: 'MCLI_PRIVATE_API_KEY'),
                  string(credentialsId: 'atlas-project-id', variable: 'MCLI_PROJECT_ID'),
                  string(credentialsId: 'atlas-cluster-name', variable: 'CLUSTER_NAME')
                ]) {
                  exportState = sh(
                    script: '''
                      atlas backups exports jobs list "$CLUSTER_NAME" --output json |
                        jq -r --arg jobId "$EXPORT_JOB_ID" \
                          'if type == "array" then . else (.results // []) end | .[] | select(.id == $jobId) | (.state // .status // "")'
                    ''',
                    returnStdout: true
                  ).trim()
                }
              }

              if (exportState == 'Successful') {
                echo "Atlas export job ${env.EXPORT_JOB_ID} completed successfully."
                return true
              }
              if (exportState in ['Failed', 'Cancelled']) {
                error("Atlas export job ${env.EXPORT_JOB_ID} ended with state: ${exportState}")
              }

              echo "Atlas export job ${env.EXPORT_JOB_ID} is ${exportState ?: 'not yet visible'}; checking again in ${params.POLL_INTERVAL_MINUTES} minutes."
              sleep time: params.POLL_INTERVAL_MINUTES as Integer, unit: 'MINUTES'
              return false
            }
          }
        }
      }
    }
  }
}
