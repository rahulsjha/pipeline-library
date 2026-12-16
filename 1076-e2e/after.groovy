// Same minimal pipeline with the fix: claim before try, give the claim back when the attempt fails
boolean publishingIncrementals = false
boolean archivedArtifacts = false
Map tasks = [failFast: true]
tasks['windows-21'] = {
  int retryCounter = 0
  retry(count: 3, conditions: [agent(), nonresumable()]) {
    retryCounter++
    node('spot') {
      boolean doArchiveArtifacts = !archivedArtifacts
      if (doArchiveArtifacts) {
        archivedArtifacts = true
      }
      try {
        timeout(10) {
          echo "attempt ${retryCounter} on ${env.NODE_NAME}: doArchiveArtifacts=${doArchiveArtifacts}"
          sh 'echo BUILDING; sleep 25'
          if (doArchiveArtifacts) {
            writeFile file: 'demo-1.0-rc1.abc.jar', text: 'incremental'
            archiveArtifacts artifacts: 'demo-1.0-rc1.abc.jar'
            publishingIncrementals = true
          }
        }
      } catch (e) {
        if (doArchiveArtifacts) {
          archivedArtifacts = false
        }
        throw e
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
