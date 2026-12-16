#!/bin/bash
# Real controller + real inbound agents. The agent of attempt 1 is killed and its node removed
# while `sh` runs, the way a reclaimed spot VM disappears.
set -u
IMG=batch-control-e2e-jenkins:2.568.3
J=http://127.0.0.1:8091
D=$(cd "$(dirname "$0")" && pwd -W 2>/dev/null || pwd)
CJ=/tmp/pl1076.cookies
docker network create pl1076 >/dev/null 2>&1
docker rm -f pl-ctl >/dev/null 2>&1
MSYS_NO_PATHCONV=1 docker run -d --init --name pl-ctl --network pl1076 -m 1500m -p 127.0.0.1:8091:8080 \
  -e JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Xmx768m" $IMG >/dev/null
until [ "$(curl -s -o /dev/null -w '%{http_code}' $J/login)" = 200 ]; do sleep 3; done
groovy() { # run a script on the controller's script console
  local crumb; crumb=$(curl -s -c $CJ -b $CJ "$J/crumbIssuer/api/xml?xpath=concat(//crumbRequestField,%22:%22,//crumb)")
  curl -s -c $CJ -b $CJ -H "$crumb" --data-urlencode "script=$1" $J/scriptText
}
jver=$(curl -s -I $J/login | tr -d '\r' | awk -F': ' 'tolower($1)=="x-jenkins"{print $2}')
echo "Jenkins $jver"
groovy 'Jenkins.get().setNumExecutors(0); Jenkins.get().save(); println "built-in executors: 0"'
add_agent() { # name -> starts an inbound agent container for a new node labelled spot
  local secret
  secret=$(groovy "import hudson.slaves.*
def n = new DumbSlave('$1', '/tmp/ws', new JNLPLauncher(true))
n.labelString = 'spot'; n.numExecutors = 1; n.retentionStrategy = RetentionStrategy.NOOP
Jenkins.get().addNode(n)
print Jenkins.get().getComputer('$1').jnlpMac")
  MSYS_NO_PATHCONV=1 docker run -d --init --rm --name "pl-$1" --network pl1076 -m 400m --entrypoint sh $IMG -c \
    "curl -s -o /tmp/agent.jar http://pl-ctl:8080/jnlpJars/agent.jar && exec java -Xmx128m -jar /tmp/agent.jar -url http://pl-ctl:8080/ -name $1 -secret $secret -webSocket -workDir /tmp/agent" >/dev/null
  until [ "$(groovy "print Jenkins.get().getComputer('$1').online")" = true ]; do sleep 2; done
  echo "agent $1 online"
}
run_job() { # job, script file, agent names
  local job=$1 file=$2 a1=$3 a2=$4
  groovy "import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.CpsFlowDefinition
def j = Jenkins.get().createProject(WorkflowJob, '$job')
j.definition = new CpsFlowDefinition(new File('/tmp/$file').text, false)
j.save(); println 'job $job created'" 
  add_agent $a1
  groovy "Jenkins.get().getItem('$job').scheduleBuild2(0); println 'build scheduled'"
  until curl -s $J/job/$job/1/consoleText | grep -q BUILDING; do sleep 2; done
  sleep 3
  echo ">>> spot VM reclaimed: killing agent container pl-$a1 and removing node $a1"
  docker kill pl-$a1 >/dev/null
  groovy "Jenkins.get().removeNode(Jenkins.get().getNode('$a1')); println 'node $a1 removed'"
  add_agent $a2
  until [ "$(curl -s $J/job/$job/1/api/json?tree=building | grep -o '"building":false')" ]; do sleep 3; done
  echo "----- $job #1: $(curl -s $J/job/$job/1/api/json?tree=result | grep -o '"result":"[A-Z]*"')"
  curl -s $J/job/$job/1/consoleText > "$D/$job.console.txt"
  grep -E "attempt [0-9]|Agent .* was removed|Retrying|RESULT|Archiving|Finished:" "$D/$job.console.txt"
  docker kill pl-$a2 >/dev/null 2>&1
}
docker cp "$D/before.groovy" pl-ctl:/tmp/before.groovy
docker cp "$D/after.groovy" pl-ctl:/tmp/after.groovy
run_job before before.groovy spot-1 spot-2
run_job after after.groovy spot-3 spot-4
docker rm -f pl-ctl >/dev/null; docker network rm pl1076 >/dev/null
