#!/usr/bin/env bash
# 마감 시각 기반 우선순위 올리기 controller (operator 패턴 예제, kubectl만 사용)
#
# Job annotation:
#   example.com/deadline: "2027-01-02T15:00:00Z"   # 이 시각까지 끝나야 하는 작업 (RFC 3339, UTC)
#
# 남은 시간에 따라 우선순위 단계를 정하고, 스케줄러별 필드를 바꾼다.
#   남은 시간 <= HIGH_WITHIN  : high
#   남은 시간 <= NORMAL_WITHIN: normal
#   그 외                     : 바꾸지 않음 (사용자가 정한 값 유지)
# 우선순위는 올리기만 하고 내리지 않는다(이미 높으면 그대로).
#
# BACKEND (스케줄러마다 "실행 중에 바꿔도 반영되는 필드"가 다르다):
#   kueue   : Job label kueue.x-k8s.io/priority-class 변경. Kueue + Volcano/KAI 조합도 이것을 쓴다 (S9, S11)
#   volcano : PodGroup spec.priorityClassName 변경. 변경이 유지되고 선점에 반영된다 (V9, V11)
#   kai     : PodGroup 변경은 pod-grouper가 되돌린다(K9). 그래서 아직 Pod가 하나도 bind되지 않은 Job만
#             더 높은 PriorityClass로 다시 만든다(delete → create). 실행 중인 Job은 건드리지 않는다 (K11)
#
# 사용법: BACKEND=kueue HIGH_WITHIN=86400 NORMAL_WITHIN=259200 INTERVAL=30 scripts/deadline-priority-controller.sh
#   ONCE=1 이면 한 번만 reconcile 하고 끝낸다.
#   우선순위 이름은 LOW/NORMAL/HIGH 환경 변수로 바꿀 수 있다.
#
# 실제 운영에서는 controller-runtime(Go) 등으로 Job을 watch하는 operator로 만든다.
# 이 스크립트는 reconcile 로직을 보여 주기 위한 최소 구현이다.
set -euo pipefail
BACKEND=${BACKEND:-kueue}
HIGH_WITHIN=${HIGH_WITHIN:-86400}       # 24시간
NORMAL_WITHIN=${NORMAL_WITHIN:-259200}  # 72시간
INTERVAL=${INTERVAL:-30}
ANN=example.com/deadline

case "$BACKEND" in
  kueue)   LOW=${LOW:-low};      NORMAL=${NORMAL:-normal};            HIGH=${HIGH:-high} ;;
  volcano) LOW=${LOW:-vc-low};   NORMAL=${NORMAL:-vc-normal};         HIGH=${HIGH:-vc-high} ;;
  kai)     LOW=${LOW:-train};    NORMAL=${NORMAL:-build-preemptible}; HIGH=${HIGH:-build} ;;
  *) echo "unknown BACKEND=$BACKEND"; exit 1 ;;
esac
rank() { case "$1" in "$LOW"|"") echo 1 ;; "$NORMAL") echo 2 ;; "$HIGH") echo 3 ;; *) echo 0 ;; esac; }

pg_name() {  # Volcano PodGroup 이름: Pod template annotation scheduling.k8s.io/group-name
  kubectl -n "$1" get job "$2" -o jsonpath='{.spec.template.metadata.annotations.scheduling\.k8s\.io/group-name}'
}

current_prio() {  # current_prio <ns> <job>
  case "$BACKEND" in
    kueue)   kubectl -n "$1" get job "$2" -o jsonpath='{.metadata.labels.kueue\.x-k8s\.io/priority-class}' ;;
    volcano) local pg; pg=$(pg_name "$1" "$2"); [[ -n "$pg" ]] && kubectl -n "$1" get podgroups.scheduling.volcano.sh "$pg" -o jsonpath='{.spec.priorityClassName}' ;;
    kai)     kubectl -n "$1" get job "$2" -o jsonpath='{.spec.template.spec.priorityClassName}' ;;
  esac
}

bound_pods() {  # Job의 Pod 중 노드에 bind된 개수
  kubectl -n "$1" get pods -l job-name="$2" -o json | jq '[.items[] | select(.spec.nodeName)] | length'
}

set_prio() {  # set_prio <ns> <job> <prio>  (바꿨으면 0, 건너뛰면 1)
  case "$BACKEND" in
    kueue) kubectl -n "$1" label job "$2" "kueue.x-k8s.io/priority-class=$3" --overwrite >/dev/null ;;
    volcano)
      local pg; pg=$(pg_name "$1" "$2")
      [[ -n "$pg" ]] || { echo "$(date -u +%T) $1/$2: PodGroup 이름 없음, 건너뜀"; return 1; }
      kubectl -n "$1" patch podgroups.scheduling.volcano.sh "$pg" --type=merge -p "{\"spec\":{\"priorityClassName\":\"$3\"}}" >/dev/null ;;
    kai)
      local b; b=$(bound_pods "$1" "$2")
      if (( b > 0 )); then
        echo "$(date -u +%T) $1/$2: Pod ${b}개가 이미 실행 중이라 다시 만들지 않음(진행 상황을 잃으므로)"
        return 1
      fi
      local f; f=$(mktemp)
      kubectl -n "$1" get job "$2" -o json | jq --arg p "$3" '
        del(.status, .metadata.uid, .metadata.resourceVersion, .metadata.creationTimestamp, .metadata.managedFields,
            .metadata.generation, .metadata.ownerReferences, .spec.selector,
            .metadata.labels["controller-uid"], .metadata.labels["batch.kubernetes.io/controller-uid"],
            .spec.template.metadata.labels["controller-uid"], .spec.template.metadata.labels["batch.kubernetes.io/controller-uid"],
            .spec.template.metadata.labels["batch.kubernetes.io/job-name"], .spec.template.metadata.labels["job-name"])
        | .spec.template.spec.priorityClassName = $p
        | .metadata.labels.priorityClassName = $p
        | .metadata.annotations["example.com/recreated-by"] = "deadline-priority-controller"' > "$f"
      kubectl -n "$1" delete job "$2" --cascade=foreground --wait=true >/dev/null
      kubectl create -f "$f" >/dev/null
      rm -f "$f" ;;
  esac
}

reconcile() {
  local now; now=$(date -u +%s)
  kubectl get jobs -A -o json | jq -r --arg a "$ANN" '
    .items[] | select(.metadata.annotations[$a] != null)
    | select((.status.conditions // []) | map(select(.status=="True" and (.type=="Complete" or .type=="Failed"))) | length == 0)
    | "\(.metadata.namespace) \(.metadata.name) \(.metadata.annotations[$a])"' |
  while read -r ns job deadline; do
    local d left want cur
    d=$(date -u -d "$deadline" +%s 2>/dev/null) || { echo "$(date -u +%T) $ns/$job: deadline 형식 오류 '$deadline'"; continue; }
    left=$(( d - now ))
    if (( left <= HIGH_WITHIN )); then want=$HIGH
    elif (( left <= NORMAL_WITHIN )); then want=$NORMAL
    else continue; fi
    cur=$(current_prio "$ns" "$job" || true); cur=${cur:-$LOW}
    if (( $(rank "$want") > $(rank "$cur") )); then
      if set_prio "$ns" "$job" "$want"; then
        echo "$(date -u +%T) $ns/$job: 남은 시간 ${left}s, 우선순위 $cur → $want ($BACKEND)"
      fi
    fi
  done
}

if [[ "${ONCE:-0}" == 1 ]]; then reconcile; exit 0; fi
echo "deadline controller start: BACKEND=$BACKEND HIGH_WITHIN=${HIGH_WITHIN}s NORMAL_WITHIN=${NORMAL_WITHIN}s"
while true; do reconcile; sleep "$INTERVAL"; done
