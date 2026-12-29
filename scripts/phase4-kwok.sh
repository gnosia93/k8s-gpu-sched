#!/usr/bin/env bash
# Phase 4: KWOK 가짜 노드로 대규모 스케줄링 측정 (Kueue)
#
#   install : KWOK v0.8.0 controller + stage 설치 (pod stage는 general: delay annotation 지원)
#   nodes   : 가짜 노드 192대 생성 (H100 x8 128대, A100 x8 64대)
#   queues  : 팀 16개 ClusterQueue/LocalQueue (cohort kwok-pool)
#   l1      : Workload WORKLOADS개(기본 2000) 일괄 제출 → admission 처리량, 지연 p50/p99
#   l2      : 클러스터를 low로 채운 뒤 high 대량 제출 → 선점 횟수, 안정화 시간
#   l4      : TAS required=rack Job 대량 제출 → 토폴로지 조건 준수율
#   l5 <kueue|kai|volcano> : L1과 같은 Workload를 스케줄러별로 제출, Pod bind 기준 지연과 gang 깨짐 수 비교
#   clean   : 테스트 Job 삭제
#   destroy : 가짜 노드, 큐, KWOK 삭제
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/phase4-kwok
mkdir -p "$OUT" .tmp
KWOK_VER=v0.8.0
TEAMS=${TEAMS:-16}

install() {
  # EKS는 exempt PriorityLevelConfiguration을 참조하는 FlowSchema 생성을 거부하므로 FlowSchema만 빼고 적용한다.
  curl -sL "https://github.com/kubernetes-sigs/kwok/releases/download/${KWOK_VER}/kwok.yaml" |
    python3 -c 'import sys; docs=sys.stdin.read().split("\n---"); print("\n---".join(d for d in docs if "kind: FlowSchema" not in d))' > .tmp/kwok.yaml
  kubectl apply -f .tmp/kwok.yaml
  kubectl -n kube-system patch deployment kwok-controller --type merge \
    -p '{"spec":{"template":{"spec":{"nodeSelector":{"role":"system"}}}}}'
  # node stage는 fast, pod stage는 general(delay annotation 지원)
  curl -sL "https://github.com/kubernetes-sigs/kwok/releases/download/${KWOK_VER}/stage-fast.yaml" > .tmp/stage-fast.yaml
  kubectl apply -f .tmp/stage-fast.yaml
  kubectl delete stage pod-ready pod-complete pod-delete --ignore-not-found
  for f in pod-create pod-ready pod-complete pod-delete; do
    kubectl apply -f "https://raw.githubusercontent.com/kubernetes-sigs/kwok/${KWOK_VER}/kustomize/stage/pod/general/${f}.yaml"
  done
  kubectl -n kube-system rollout status deployment/kwok-controller --timeout=180s
  kubectl get stages
}

node_yaml() {  # node_yaml <name> <gpu-type> <block> <rack>
cat <<YAML
apiVersion: v1
kind: Node
metadata:
  name: $1
  annotations: {kwok.x-k8s.io/node: fake, node.alpha.kubernetes.io/ttl: "0"}
  labels:
    type: kwok
    gpu-type: $2
    kubernetes.io/hostname: $1
    kubernetes.io/role: agent
    kwok.example.com/block: $3
    kwok.example.com/rack: $4
spec:
  taints: [{key: kwok.x-k8s.io/node, value: fake, effect: NoSchedule}]
status:
  allocatable: {cpu: "96", memory: 1Ti, nvidia.com/gpu: "8", pods: "110"}
  capacity: {cpu: "96", memory: 1Ti, nvidia.com/gpu: "8", pods: "110"}
  nodeInfo: {architecture: amd64, kubeletVersion: fake, operatingSystem: linux}
  phase: Running
---
YAML
}

nodes() {
  : > .tmp/kwok-nodes.yaml
  # H100: block h-0..3 x rack 0..7 x node 0..3
  for b in 0 1 2 3; do for r in $(seq 0 7); do for n in 0 1 2 3; do
    node_yaml "kwok-h100-b${b}-r${r}-n${n}" kwok-h100 "h-block-$b" "h-block-$b-rack-$r" >> .tmp/kwok-nodes.yaml
  done; done; done
  # A100: block a-0..1 x rack 0..7 x node 0..3
  for b in 0 1; do for r in $(seq 0 7); do for n in 0 1 2 3; do
    node_yaml "kwok-a100-b${b}-r${r}-n${n}" kwok-a100 "a-block-$b" "a-block-$b-rack-$r" >> .tmp/kwok-nodes.yaml
  done; done; done
  kubectl apply -f .tmp/kwok-nodes.yaml >/dev/null
  sleep 20
  kubectl get nodes -l type=kwok --no-headers | awk '{print $2}' | sort | uniq -c
  kubectl get nodes -l type=kwok -o json | jq '[.items[].status.allocatable["nvidia.com/gpu"]|tonumber]|add' | xargs echo "total fake GPU:"
}

queues() {
  kubectl apply -f manifests/kwok/kueue-kwok.yaml
  : > .tmp/kwok-queues.yaml
  for i in $(seq -w 0 $((TEAMS-1))); do
cat >> .tmp/kwok-queues.yaml <<YAML
apiVersion: v1
kind: Namespace
metadata: {name: kwok-team-$i}
---
apiVersion: kueue.x-k8s.io/v1beta2
kind: ClusterQueue
metadata: {name: cq-kwok-$i}
spec:
  cohortName: kwok-pool
  namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kwok-team-$i}}
  preemption: {withinClusterQueue: LowerPriority, reclaimWithinCohort: Any, borrowWithinCohort: {policy: LowerPriority, maxPriorityThreshold: 500}}
  resourceGroups:
  - coveredResources: ["cpu", "memory", "nvidia.com/gpu"]
    flavors:
    - name: kwok-h100
      resources:
      - {name: cpu, nominalQuota: "1000"}
      - {name: memory, nominalQuota: 10Ti}
      - {name: nvidia.com/gpu, nominalQuota: $((1024 / TEAMS))}
    - name: kwok-a100
      resources:
      - {name: cpu, nominalQuota: "1000"}
      - {name: memory, nominalQuota: 10Ti}
      - {name: nvidia.com/gpu, nominalQuota: $((512 / TEAMS))}
---
apiVersion: kueue.x-k8s.io/v1beta2
kind: LocalQueue
metadata: {name: lq, namespace: kwok-team-$i}
spec: {clusterQueue: cq-kwok-$i}
---
YAML
  done
  kubectl apply -f .tmp/kwok-queues.yaml >/dev/null
  kubectl get clusterqueues -o name | grep -c kwok | xargs echo "kwok ClusterQueues:"
}

clean() {
  for i in $(seq -w 0 $((TEAMS-1))); do
    kubectl -n kwok-team-$i delete jobs --all --wait=false >/dev/null 2>&1 || true
  done
  for i in $(seq 1 60); do
    n=$(kubectl get pods -A -l job-name --no-headers 2>/dev/null | grep -c '^kwok-team' || true)
    [[ "$n" == "0" ]] && break; sleep 5
  done
  kubectl get workloads -A --no-headers 2>/dev/null | grep -c '^kwok-team' | xargs echo "remaining kwok workloads:" || true
}

destroy() {
  clean
  kubectl delete -f .tmp/kwok-queues.yaml --ignore-not-found >/dev/null 2>&1 || true
  kubectl delete -f manifests/kwok/kueue-kwok.yaml --ignore-not-found >/dev/null 2>&1 || true
  kubectl delete nodes -l type=kwok --wait=false >/dev/null
  kubectl delete -f "https://github.com/kubernetes-sigs/kwok/releases/download/${KWOK_VER}/kwok.yaml" --ignore-not-found >/dev/null 2>&1 || true
}

# gen_workloads <file> <count> <prio-mix: "low:50,normal:40,high:10"> [tas-level]
# 크기 분포: Pod 1 x 8 GPU 50%, 2 x 8 25%, 4 x 8 15%, 8 x 8 10%
# flavor: H100 70%, A100 30% (nodeSelector gpu-type)
# 실행 시간: KWOK pod-complete delay 60~300초 무작위
gen_workloads() {
  local file=$1 count=$2 mix=$3 tas=${4:-}
  python3 - "$file" "$count" "$mix" "$TEAMS" "$tas" <<'PY'
import random, sys, subprocess, os
file, count, mix, teams, tas = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4]), sys.argv[5]
random.seed(42)
prios = []
for kv in mix.split(','):
    k, v = kv.split(':'); prios += [k] * int(v)
sizes = [1]*50 + [2]*25 + [4]*15 + [8]*10
out = []
for i in range(count):
    team = f"{random.randrange(teams):02d}"
    rep = random.choice(sizes)
    prio = random.choice(prios)
    gtype = 'kwok-h100' if random.random() < 0.7 else 'kwok-a100'
    dur = random.randint(60, 300)
    mode = os.environ.get("SCHED_MODE", "kueue")
    name, ns = f"w{i:05d}", f"kwok-team-{team}"
    env = dict(os.environ, NAME=name, NS=ns,
               REPLICAS=str(rep), GPU="8", NODE_ROLE="kwok", NO_SVC="1", BACKOFF_LIMIT="6",
               POD_ANNOTATIONS=f'pod-complete.stage.kwok.x-k8s.io/delay: "{dur}s"',
               JOB_LABELS=f"gpu-sched-test/size: \"{rep}\"")
    pre = ""
    if mode == "kueue":
        env.update(QUEUE="lq", PRIORITY=prio)
        if tas: env['TAS_REQUIRED'] = tas
    elif mode == "kai":
        env.update(SCHEDULER="kai-scheduler", PRIORITY_CLASS="train",
                   POD_LABELS=f"kai.scheduler/queue: {ns}",
                   JOB_LABELS=env["JOB_LABELS"] + f"\nkai.scheduler/queue: {ns}",
                   JOB_ANNOTATIONS=f'kai.scheduler/batch-min-member: "{rep}"')
    elif mode == "volcano":
        env.update(SCHEDULER="volcano", PRIORITY_CLASS="vc-normal",
                   POD_ANNOTATIONS=env["POD_ANNOTATIONS"] + f"\nscheduling.k8s.io/group-name: {name}")
        pre = (f"apiVersion: scheduling.volcano.sh/v1beta1\nkind: PodGroup\nmetadata:\n  name: {name}\n  namespace: {ns}\n"
               f"spec:\n  minMember: {rep}\n  queue: {ns}\n  minResources:\n    nvidia.com/gpu: \"{rep*8}\"\n---\n")
    y = pre + subprocess.run(["./scripts/gen-dist-job.sh"], env=env, capture_output=True, text=True, check=True).stdout
    # nodeSelector type: kwok -> gpu-type
    y = y.replace("        type: kwok\n", f"        type: kwok\n        gpu-type: {gtype}\n")
    out.append(y if y.endswith("\n") else y + "\n")
    out.append("---\n")
open(file, "w").write("".join(out))
PY
}

# 측정: Workload별 (생성 → Admitted) 지연, 시간당 admit 수, 선점 횟수
measure() {
  local tag=$1 t0=$2
  kubectl get workloads -A -o json > ".tmp/wl-$tag.json"
  python3 - ".tmp/wl-$tag.json" "$t0" <<'PY'
import json, sys, datetime as dt, statistics as st
d = json.load(open(sys.argv[1])); t0 = float(sys.argv[2])
P = lambda s: dt.datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc).timestamp()
lat, adm_ts, evicted, pre_reasons = [], [], 0, {}
items = [w for w in d["items"] if w["metadata"]["namespace"].startswith("kwok-team")]
for w in items:
    c = P(w["metadata"]["creationTimestamp"])
    conds = {x["type"]: x for x in w.get("status", {}).get("conditions", [])}
    a = conds.get("Admitted")
    if a and a["status"] == "True":
        t = P(a["lastTransitionTime"]); lat.append(t - c); adm_ts.append(t)
    elif conds.get("Finished", {}).get("status") == "True" and "QuotaReserved" in conds:
        t = P(conds["QuotaReserved"]["lastTransitionTime"]); lat.append(t - c); adm_ts.append(t)
    for k in ("Preempted", "Evicted"):
        x = conds.get(k)
        if x and x["status"] == "True" and k == "Preempted":
            evicted += 1; pre_reasons[x["reason"]] = pre_reasons.get(x["reason"], 0) + 1
    rs = w.get("status", {}).get("requeueState", {})
def pct(a, p):
    a = sorted(a); return a[min(len(a)-1, int(round(p/100*(len(a)-1))))] if a else float("nan")
print(f"workloads={len(items)} admitted_or_finished={len(lat)} pending={len(items)-len(lat)}")
if lat:
    print(f"admission latency (s): p50={pct(lat,50):.0f} p90={pct(lat,90):.0f} p99={pct(lat,99):.0f} max={max(lat):.0f}")
    first60 = [t for t in adm_ts if t - t0 <= 60]
    print(f"admitted within 60s of submit start: {len(first60)} ({len(first60)/60:.1f}/s)")
print(f"preempted workloads (current condition): {evicted} {pre_reasons}")
PY
}

gpu_usage() {
  kubectl get clusterqueues -o json | jq -r '
    [.items[] | select(.metadata.name|startswith("cq-kwok")) | .status.flavorsUsage[]? | .name as $f | .resources[] | select(.name=="nvidia.com/gpu") | {f:$f, t:(.total|tonumber), b:(.borrowed|tonumber)}]
    | group_by(.f)[] | "\(.[0].f): used=\(map(.t)|add) borrowed=\(map(.b)|add)"'
}

l1() {
  local N=${WORKLOADS:-2000}
  clean
  gen_workloads .tmp/l1.yaml "$N" "low:30,normal:60,high:10"
  {
    echo "## L1. Workload ${N}개 일괄 제출 (팀 ${TEAMS}개, GPU 1536장)"
    echo
    echo "크기: Pod 1/2/4/8개 x GPU 8 = 50/25/15/10%, flavor H100 70% / A100 30%, 우선순위 low 30 / normal 60 / high 10%, 실행 시간 60~300초"
    echo
    t0=$(date +%s); echo "submit start $(date -u +%T)"
    kubectl create -f .tmp/l1.yaml >/dev/null 2>.tmp/l1.err || true
    echo "submit end $(date -u +%T) ($(( $(date +%s) - t0 ))s), errors=$(grep -c . .tmp/l1.err || true)"
    echo
    for t in 60 180 600; do
      sleep $(( t0 + t - $(date +%s) > 0 ? t0 + t - $(date +%s) : 0 ))
      echo "### 제출 시작 ${t}s 후"
      echo '```'
      measure "l1-$t" "$t0"
      gpu_usage
      echo '```'
    done
  } | tee "$OUT/l1-bulk-submit.md"
}

l2() {
  clean
  gen_workloads .tmp/l2-low.yaml 400 "low:100"
  gen_workloads .tmp/l2-high.yaml 150 "high:100"
  sed -i 's/name: w0/name: h0/' .tmp/l2-high.yaml
  # low는 오래 실행되도록 delay를 길게
  sed -i 's/delay: "[0-9]*s"/delay: "3600s"/' .tmp/l2-low.yaml
  {
    echo "## L2. 선점 폭주: low 400개로 채운 뒤 high 150개 제출"
    echo
    kubectl create -f .tmp/l2-low.yaml >/dev/null 2>&1 || true
    sleep 90
    echo '```'; gpu_usage; echo '```'
    t0=$(date +%s); echo "high submit $(date -u +%T)"
    kubectl create -f .tmp/l2-high.yaml >/dev/null 2>&1 || true
    for t in 30 90 180; do
      sleep $(( t0 + t - $(date +%s) > 0 ? t0 + t - $(date +%s) : 0 ))
      echo "### high 제출 ${t}s 후"
      echo '```'
      kubectl get workloads -A -o json | jq -r --argjson t0 "$t0" '
        [.items[] | select(.metadata.namespace|startswith("kwok-team"))] as $w |
        "high admitted: \([$w[] | select(.metadata.name|test("job-h0")) | select(any(.status.conditions[]?; .type=="Admitted" and .status=="True"))] | length) / \([$w[] | select(.metadata.name|test("job-h0"))] | length)",
        "low preempted (Preempted=True 이력): \([$w[] | select(.metadata.name|test("job-w0")) | select(any(.status.conditions[]?; .type=="Preempted"))] | length)",
        "low admitted: \([$w[] | select(.metadata.name|test("job-w0")) | select(any(.status.conditions[]?; .type=="Admitted" and .status=="True"))] | length)"'
      gpu_usage
      echo '```'
    done
  } | tee "$OUT/l2-preemption-storm.md"
}

l4_violations() {  # rack 두 개 이상에 걸친 Job의 Pod별 상태와 Workload의 topology 배정·eviction 이력
  kubectl get pods -A -l job-name -o json > .tmp/l4-pods.json
  kubectl get workloads -A -o json > .tmp/l4-wl.json
  python3 - .tmp/l4-pods.json .tmp/l4-wl.json <<'PY'
import json, sys, re
pods = [p for p in json.load(open(sys.argv[1]))["items"] if p["metadata"]["namespace"].startswith("kwok-team") and p["spec"].get("nodeName")]
wls = json.load(open(sys.argv[2]))["items"]
by = {}
for p in pods:
    by.setdefault((p["metadata"]["namespace"], p["metadata"]["labels"]["job-name"]), []).append(p)
rk = lambda n: re.search(r"([ha]100-b[0-9]+-r[0-9]+)", n).group(1)
bad = {k: v for k, v in by.items() if len({rk(p["spec"]["nodeName"]) for p in v}) > 1}
print(f"\n### rack 위반 Job 상세 ({len(bad)}개)\n")
for (ns, job), ps in sorted(bad.items()):
    print(f"#### {ns}/{job}\n\n| Pod | 노드 | rack | phase | 생성 | 삭제 표시 |\n|---|---|---|---|---|---|")
    for p in sorted(ps, key=lambda p: p["metadata"]["creationTimestamp"]):
        print(f'| {p["metadata"]["name"]} | {p["spec"]["nodeName"]} | {rk(p["spec"]["nodeName"])} | {p["status"].get("phase")} | {p["metadata"]["creationTimestamp"]} | {p["metadata"].get("deletionTimestamp", "")} |')
    for w in wls:
        if w["metadata"]["namespace"] == ns and any(o.get("name") == job for o in w["metadata"].get("ownerReferences", [])):
            ta = [x.get("topologyAssignment") for x in (w.get("status", {}).get("admission") or {}).get("podSetAssignments", [])]
            print(f"\n- Workload {w['metadata']['name']} topologyAssignment: `{json.dumps(ta)}`")
            for c in w.get("status", {}).get("conditions", []):
                print(f"- condition {c['type']}={c['status']} reason={c.get('reason')} at {c.get('lastTransitionTime')}: {c.get('message', '')[:160]}")
            for e in (w.get("status", {}).get("schedulingStats", {}) or {}).get("evictions", []) or []:
                print(f"- eviction: {e}")
    print()
PY
}

l4() {
  local N=${WORKLOADS:-300}
  clean
  gen_workloads .tmp/l4.yaml "$N" "normal:100" "kwok.example.com/rack"
  {
    echo "## L4. 대규모 TAS: required=rack Job ${N}개"
    echo
    echo "rack 하나 = 노드 4대 = GPU 32장. Pod 1/2/4개 Job은 rack 하나에 들어가고, Pod 8개(64장) Job은 rack 하나에 안 들어가므로 Pending이어야 한다."
    echo
    t0=$(date +%s)
    kubectl create -f .tmp/l4.yaml >/dev/null 2>&1 || true
    sleep 120
    echo '```'
    measure l4 "$t0"
    kubectl get pods -A -l job-name -o json | jq -r '
      [.items[] | select(.metadata.namespace|startswith("kwok-team")) | select(.spec.nodeName) |
       {j: "\(.metadata.namespace)/\(.metadata.labels["job-name"])", rack: (.spec.nodeName | capture("(?<r>[ha]100-b[0-9]+-r[0-9]+)").r)}] |
      group_by(.j) | map({j: .[0].j, racks: (map(.rack)|unique|length), pods: length}) |
      "jobs with pods placed: \(length)",
      "jobs spanning >1 rack (위반): \(map(select(.racks>1))|length)",
      "pods per job distribution: \(group_by(.pods) | map("\(.[0].pods)pod=\(length)") | join(", "))"'
    kubectl get workloads -A -o json | jq -r '[.items[] | select(.metadata.namespace|startswith("kwok-team")) | select(any(.status.conditions[]?; .type=="QuotaReserved" and .status=="False" and (.message|test("topology"))))] | "pending by topology: \(length)"'
    echo '```'
    l4_violations
  } | tee "$OUT/l4-tas-at-scale.md"
}

# L5: 같은 Workload 집합(L1과 같은 seed)을 스케줄러별로 제출한다.
# 측정 기준은 Pod bind 시점이다(Job 생성 → 마지막 Pod PodScheduled). 그래서 스케줄러끼리 비교할 수 있다.
measure_pods() {
  local t0=$1
  kubectl get jobs -A -o json > .tmp/l5-jobs.json
  kubectl get pods -A -l job-name -o json > .tmp/l5-pods.json
  python3 - .tmp/l5-jobs.json .tmp/l5-pods.json "$t0" <<'PY'
import json, sys, datetime as dt
P = lambda s: dt.datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc).timestamp()
jobs = {f'{j["metadata"]["namespace"]}/{j["metadata"]["name"]}': j for j in json.load(open(sys.argv[1]))["items"] if j["metadata"]["namespace"].startswith("kwok-team")}
t0 = float(sys.argv[3])
bound = {}
for p in json.load(open(sys.argv[2]))["items"]:
    ns = p["metadata"]["namespace"]
    if not ns.startswith("kwok-team"): continue
    k = f'{ns}/{p["metadata"]["labels"]["job-name"]}'
    # 스케줄러마다 PodScheduled condition을 남기는 방식이 달라서 nodeName + startTime(kubelet/KWOK가 Pod를 받은 시각)을 쓴다
    st = p.get("status", {})
    if p["spec"].get("nodeName") and st.get("startTime"):
        bound.setdefault(k, []).append(P(st["startTime"]))
lat, done_ts, partial, finished_n = [], [], 0, 0
for k, j in jobs.items():
    n = j["spec"]["parallelism"]
    st = j.get("status", {})
    finished = any(c["type"] == "Complete" and c["status"] == "True" for c in st.get("conditions", []))
    b = bound.get(k, [])
    if len(b) >= n:
        t = max(b); lat.append(t - P(j["metadata"]["creationTimestamp"])); done_ts.append(t)
    elif finished:
        finished_n += 1
    elif 0 < len(b) < n:
        partial += 1
def pct(a, q):
    a = sorted(a); return a[min(len(a)-1, int(round(q/100*(len(a)-1))))] if a else float("nan")
print(f"jobs={len(jobs)} 전체 bind={len(lat)} 완료됐지만 Pod 기록 없음={finished_n} 일부 Pod만 bind(측정 시점)={partial}")
if lat:
    print(f"job 생성→전체 Pod bind (s): p50={pct(lat,50):.0f} p90={pct(lat,90):.0f} p99={pct(lat,99):.0f}")
    print(f"제출 시작 후 60s 안에 전체 bind된 Job: {len([t for t in done_ts if t - t0 <= 60])}")
PY
  kubectl get pods -A -l job-name -o json | jq -r '[.items[] | select(.metadata.namespace|startswith("kwok-team")) | select(.status.phase=="Running") | .spec.containers[0].resources.requests["nvidia.com/gpu"] // "0" | tonumber] | "Running Pod의 GPU 합계: \(add // 0) / 1536"'
}

l5_queues() {  # l5_queues <kai|volcano>
  : > .tmp/l5-queues.yaml
  if [[ $1 == kai ]]; then
    printf 'apiVersion: scheduling.run.ai/v2\nkind: Queue\nmetadata: {name: kwok-pool}\nspec:\n  resources:\n    cpu: {quota: -1, limit: -1, overQuotaWeight: 1}\n    memory: {quota: -1, limit: -1, overQuotaWeight: 1}\n    gpu: {quota: 1536, limit: -1, overQuotaWeight: 1}\n---\n' >> .tmp/l5-queues.yaml
  fi
  for i in $(seq -w 0 $((TEAMS-1))); do
    if [[ $1 == kai ]]; then
      printf 'apiVersion: scheduling.run.ai/v2\nkind: Queue\nmetadata: {name: kwok-team-%s}\nspec:\n  parentQueue: kwok-pool\n  resources:\n    cpu: {quota: -1, limit: -1, overQuotaWeight: 1}\n    memory: {quota: -1, limit: -1, overQuotaWeight: 1}\n    gpu: {quota: %d, limit: -1, overQuotaWeight: 1}\n---\n' "$i" $((1536 / TEAMS)) >> .tmp/l5-queues.yaml
    else
      printf 'apiVersion: scheduling.volcano.sh/v1beta1\nkind: Queue\nmetadata: {name: kwok-team-%s}\nspec:\n  reclaimable: true\n  deserved: {cpu: "1000", memory: 10Ti, nvidia.com/gpu: "%d"}\n  capability: {cpu: "100000", memory: 1000Ti, nvidia.com/gpu: "1536"}\n---\n' "$i" $((1536 / TEAMS)) >> .tmp/l5-queues.yaml
    fi
  done
  kubectl apply -f .tmp/l5-queues.yaml >/dev/null
}

l5() {  # l5 <kueue|kai|volcano>
  local mode=${1:-kueue} N=${WORKLOADS:-2000}
  clean
  if [[ $mode != kueue ]]; then l5_queues "$mode"; fi
  SCHED_MODE=$mode gen_workloads ".tmp/l5-$mode.yaml" "$N" "low:30,normal:60,high:10"
  {
    echo "## L5. 같은 Workload ${N}개를 $mode 로 제출 (L1과 같은 seed)"
    echo
    t0=$(date +%s); echo "submit start $(date -u +%T)"
    kubectl create -f ".tmp/l5-$mode.yaml" >/dev/null 2>.tmp/l5.err || true
    echo "submit end $(date -u +%T) ($(( $(date +%s) - t0 ))s), errors=$(grep -c . .tmp/l5.err || true)"
    echo
    for t in 60 180 600; do
      sleep $(( t0 + t - $(date +%s) > 0 ? t0 + t - $(date +%s) : 0 ))
      echo "### 제출 시작 ${t}s 후"
      echo '```'
      measure_pods "$t0"
      echo '```'
    done
  } | tee "$OUT/l5-$mode.md"
  clean
  if [[ $mode == volcano ]]; then
    for i in $(seq -w 0 $((TEAMS-1))); do kubectl -n kwok-team-$i delete podgroups.scheduling.volcano.sh --all --wait=false >/dev/null 2>&1 || true; done
  fi
  if [[ $mode != kueue ]]; then kubectl delete -f .tmp/l5-queues.yaml --ignore-not-found >/dev/null 2>&1 || true; fi
}

case "${1:-}" in
  install|nodes|queues|l1|l2|l4|clean|destroy) "$1" ;;
  l5) shift; l5 "$@" ;;
  *) echo "usage: $0 <install|nodes|queues|l1|l2|l4|l5 <kueue|kai|volcano>|clean|destroy>"; exit 1 ;;
esac
