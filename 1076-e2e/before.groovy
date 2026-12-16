// Minimal copy of the archive/publish logic of buildPlugin() before the fix (no library, no functions)
boolean publishingIncrementals = false
boolean archivedArtifacts = false
Map tasks = [failFast: true]
tasks['windows-21'] = {
  int retryCounter = 0
  retry(count: 3, conditions: [agent(), nonresumable()]) {
    retryCounter++
    node('spot') {
      try {
        timeout(10) {
          boolean doArchiveArtifacts = !archivedArtifacts
          if (doArchiveArtifacts) {
            archivedArtifacts = true
          }
          echo "attempt ${retryCounter} on ${env.NODE_NAME}: doArchiveArtifacts=${doArchiveArtifacts}"
          sh 'echo BUILDING; sleep 25'
          if (doArchiveArtifacts) {
            writeFile file: 'demo-1.0-rc1.abc.jar', text: 'incremental'
            archiveArtifacts artifacts: 'demo-1.0-rc1.abc.jar'
            publishingIncrementals = true
          }
        }
      } finally {
        echo 'cleanup'
      }
    }
  }
}
parallel(tasks)
echo "RESULT publishingIncrementals=${publishingIncrementals}"
if (publishingIncrementals) {
  echo 'RESULT infra.maybePublishIncrementals() is called'
} else {
  echo 'RESULT infra.maybePublishIncrementals() is NOT called'
}
