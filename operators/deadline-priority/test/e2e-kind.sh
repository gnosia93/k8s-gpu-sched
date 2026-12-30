#!/usr/bin/env bash
# deadline-priority operator를 kind 클러스터에서 시험한다(AWS 비용 없음).
#   1. kind 클러스터 + Kueue v0.21.2 + operator + ValidatingAdmissionPolicy
#   2. S11과 같은 시나리오: 쿼터를 normal Job 2개로 채운 뒤 마감 5분 Job / 5일 Job 제출
#      → 5분 Job만 high로 올라가 normal Job 하나를 선점하고 Admitted, 5일 Job은 그대로
#   3. 팀 한도(--max-high-per-namespace=2): 마감이 급한 Job을 2개 더 내면 하나만 올라가고 하나는 NamespaceLimitReached
#   4. ValidatingAdmissionPolicy: opt-in 안 된 namespace, 형식 오류, 사용자가 기록 annotation을 넣는 경우 거부
# 사용법: operators/deadline-priority 에서 ./test/e2e-kind.sh   (KEEP=1 이면 끝나고 클러스터를 남김)
set -uo pipefail
cd "$(dirname "$0")/.."
CLUSTER=${CLUSTER:-deadline-priority}
KUEUE=${KUEUE:-v0.21.2}
CTX=kind-$CLUSTER
k() { kubectl --context "$CTX" "$@"; }
ts() { date -u +%T; }
iso() { date -u -v+"$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "+$1" +%Y-%m-%dT%H:%M:%SZ; }  # macOS / GNU date
pass=0; fail=0
check() { if eval "$2"; then echo "  PASS $1"; pass=$((pass+1)); else echo "  FAIL $1"; fail=$((fail+1)); fi; }

submit() {  # submit <name> <deadline|""> [namespace]
  local ns=${3:-team-a}
  sed -e "s/name: NAME/name: $1/" -e "s/namespace: team-a/namespace: $ns/" config/samples/job.yaml |
    if [[ -z "$2" ]]; then grep -v 'example.com/deadline' | sed '/^  annotations:$/d'; else sed "s/DEADLINE/$2/"; fi |
    k apply -f - 2>&1
}
prio() { k -n team-a get job "$1" -o jsonpath='{.metadata.labels.kueue\.x-k8s\.io/priority-class}'; }
admitted() { k -n team-a get workloads -o json | jq -r --arg j "$1" '.items[] | select(.metadata.ownerReferences[0].name==$j)
  | (.status.conditions // []) | map(select(.type=="Admitted" and .status=="True")) | length'; }

echo "## $(ts) kind 클러스터와 Kueue $KUEUE"
kind get clusters 2>/dev/null | grep -qx "$CLUSTER" || kind create cluster --name "$CLUSTER" --wait 120s
k version 2>/dev/null | grep -i server
k apply --server-side -f "https://github.com/kubernetes-sigs/kueue/releases/download/$KUEUE/manifests.yaml" >/dev/null
k -n kueue-system rollout status deploy/kueue-controller-manager --timeout=300s
for i in $(seq 1 30); do k apply -f config/samples/kueue-cpu.yaml >/dev/null 2>&1 && break; sleep 5; done  # webhook 준비 대기
k apply -f config/samples/kueue-cpu.yaml

echo "## $(ts) operator"
kind load docker-image deadline-priority:dev --name "$CLUSTER"
k apply -f config/rbac.yaml -f config/validating-admission-policy.yaml -f config/deployment.yaml
k -n deadline-priority-system rollout status deploy/deadline-priority --timeout=120s

echo "## $(ts) 1. S11 시나리오: a-1, a-2(normal, 마감 없음)로 CPU 쿼터 2를 채운다"
submit a-1 ""; submit a-2 ""
sleep 10
submit a-urgent "$(iso 5M)"     # 마감 5분 → high
submit a-later "$(iso 5d)"      # 마감 5일 → 그대로(72시간 경계에서 다시 봄)
sleep 30
k -n team-a get jobs -L kueue.x-k8s.io/priority-class
k -n team-a get workloads -o custom-columns=NAME:.metadata.name,PRIORITY:.spec.priority,ADMITTED:.status.conditions[?\(@.type==\"Admitted\"\)].status,EVICTED:.status.conditions[?\(@.type==\"Evicted\"\)].reason
check "a-urgent normal → high" '[[ $(prio a-urgent) == high ]]'
check "a-urgent Admitted" '[[ $(admitted a-urgent) == 1 ]]'
check "a-later는 normal 그대로" '[[ $(prio a-later) == normal ]]'
check "a-1 또는 a-2 하나가 선점됨" '[[ $(( $(admitted a-1) + $(admitted a-2) )) == 1 ]]'

echo "## $(ts) 2. 팀 한도(2개): 마감이 급한 Job 2개를 더 낸다"
submit a-urgent2 "$(iso 3M)"; sleep 5; submit a-urgent3 "$(iso 3M)"
sleep 20
check "a-urgent2 high(두 번째)" '[[ $(prio a-urgent2) == high ]]'
check "a-urgent3는 한도에 걸려 normal" '[[ $(prio a-urgent3) == normal ]]'
check "a-urgent3에 NamespaceLimitReached event" \
  'k -n team-a get events.events.k8s.io --field-selector regarding.name=a-urgent3 -o jsonpath="{.items[*].reason}" | grep -q NamespaceLimitReached'

echo "## $(ts) 3. ValidatingAdmissionPolicy"
out=$(submit x-1 "$(iso 5M)" team-x); echo "  $out"
check "opt-in 안 된 namespace의 마감 거부" '[[ $out == *"deadline-priority.example.com/enabled=true"* ]]'
out=$(submit a-bad "2027-01-02 15:00"); echo "  $out"
check "형식 오류 거부" '[[ $out == *"형식"* ]]'
out=$(k -n team-a annotate job a-later deadline-priority.example.com/raised-to=high 2>&1); echo "  $out"
check "사용자가 기록 annotation을 넣으면 거부" '[[ $out == *"operator만"* ]]'

echo "## $(ts) event와 operator log"
k -n team-a get events.events.k8s.io -o custom-columns=JOB:.regarding.name,TYPE:.type,REASON:.reason,NOTE:.note --sort-by=.metadata.creationTimestamp | grep -E 'JOB|Priority|Limit|Invalid'
k -n deadline-priority-system logs deploy/deadline-priority --tail=20

echo "## 결과: PASS $pass, FAIL $fail"
[[ ${KEEP:-0} == 1 ]] || kind delete cluster --name "$CLUSTER"
(( fail == 0 ))
