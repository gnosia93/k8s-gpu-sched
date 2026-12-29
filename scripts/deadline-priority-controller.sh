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
# BACKEND:
#   kueue : Job label kueue.x-k8s.io/priority-class 변경 (S9에서 선점 반영 확인)
#   kai   : K9 결과에 따라 사용 (docs/preemption-and-extension.md 참고)
#
# 사용법: BACKEND=kueue HIGH_WITHIN=86400 NORMAL_WITHIN=259200 INTERVAL=30 scripts/deadline-priority-controller.sh
#   ONCE=1 이면 한 번만 reconcile 하고 끝낸다.
#
# 실제 운영에서는 controller-runtime(Go) 등으로 Job을 watch하는 operator로 만든다.
# 이 스크립트는 reconcile 로직을 보여 주기 위한 최소 구현이다.
set -euo pipefail
BACKEND=${BACKEND:-kueue}
HIGH_WITHIN=${HIGH_WITHIN:-86400}       # 24시간
NORMAL_WITHIN=${NORMAL_WITHIN:-259200}  # 72시간
INTERVAL=${INTERVAL:-30}
ANN=example.com/deadline

declare -A RANK
case "$BACKEND" in
  kueue) LOW=low; NORMAL=normal; HIGH=high; RANK=([low]=1 [normal]=2 [high]=3) ;;
  kai)   LOW=train; NORMAL=build-preemptible; HIGH=build; RANK=([train]=1 [build-preemptible]=2 [build]=3 [inference]=4) ;;
  *) echo "unknown BACKEND=$BACKEND"; exit 1 ;;
esac

current_prio() {  # current_prio <ns> <job>
  case "$BACKEND" in
    kueue) kubectl -n "$1" get job "$2" -o jsonpath='{.metadata.labels.kueue\.x-k8s\.io/priority-class}' ;;
    kai)   kubectl -n "$1" get job "$2" -o jsonpath='{.metadata.labels.priorityClassName}' ;;
  esac
}

set_prio() {  # set_prio <ns> <job> <prio>
  case "$BACKEND" in
    kueue) kubectl -n "$1" label job "$2" "kueue.x-k8s.io/priority-class=$3" --overwrite >/dev/null ;;
    kai)   kubectl -n "$1" label job "$2" "priorityClassName=$3" --overwrite >/dev/null ;;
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
    cur=$(current_prio "$ns" "$job"); cur=${cur:-$LOW}
    if (( ${RANK[$want]:-0} > ${RANK[$cur]:-0} )); then
      set_prio "$ns" "$job" "$want"
      echo "$(date -u +%T) $ns/$job: 남은 시간 ${left}s, 우선순위 $cur → $want"
    fi
  done
}

if [[ "${ONCE:-0}" == 1 ]]; then reconcile; exit 0; fi
echo "deadline controller start: BACKEND=$BACKEND HIGH_WITHIN=${HIGH_WITHIN}s NORMAL_WITHIN=${NORMAL_WITHIN}s"
while true; do reconcile; sleep "$INTERVAL"; done
