#!/usr/bin/env bash
# I1: 큰 학습 이미지 다운로드 시간 측정 (fake-gpu 노드 8대, m5.xlarge, NAT gateway 1개 경유)
#
#   I1a: 노드 1대만 받을 때 (경합 없음)
#   I1b: 노드 8대가 동시에 받을 때 (gang 시작과 같은 상황)
#   I1c: 이미 받아 둔 노드에서 다시 시작 (pre-pull 효과)
#
# Pod는 nodeName으로 노드에 바로 놓는다(스케줄러 영향을 빼고 pull 시간만 보기 위해).
# 측정값: kubelet Pulled 이벤트의 "Successfully pulled image ... in X (Y including waiting)", Pod 생성 → Running 시간
#
# 노드에는 crictl이 없어서 ctr로 지운다. 이미지에는 태그 참조와 digest 참조가 있으므로 둘 다 지운다(--sync로 content GC까지 기다림).
#
# 사용법: scripts/i1-image-pull.sh [all|cold|scale|purge|clean|single <node>]
#   scale: ROLE=pull-test WAIT_LOOPS=360 STEPS="16 32 64 128 256" (infra/nodegroup-pull-test.yaml 필요)
#   measure: ROLE=i2-base IMAGE=<이미지> LABEL="제목" ./scripts/i1-image-pull.sh measure (I2: 방법별 node group 1대씩, infra/nodegroup-i2.yaml)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=results/i1-image-pull
mkdir -p "$OUT"
NS=${NS:-i1-pull}
IMAGE=${IMAGE:-public.ecr.aws/deep-learning-containers/pytorch-training:2.10.0-gpu-py313-cu130-ubuntu22.04-ec2}
ROLE=${ROLE:-fake-gpu}
WAIT_LOOPS=${WAIT_LOOPS:-180}   # run_set 대기 5초 x N
mapfile -t NODES < <(kubectl get nodes -l role=$ROLE -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | sort)

tol="[{\"key\":\"role\",\"operator\":\"Equal\",\"value\":\"$ROLE\",\"effect\":\"NoSchedule\"}]"

clean() { kubectl delete ns "$NS" --ignore-not-found --wait=true >/dev/null 2>&1 || true; }

purge() {  # 각 노드의 containerd에서 이미지를 지운다 (privileged Pod + nsenter)
  kubectl create ns "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  for n in "${NODES[@]}"; do
    local p="purge-$(echo "$n" | cut -d. -f1)"
    cat <<YAML | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: {name: $p, namespace: $NS, labels: {app: i1-purge}}
spec:
  nodeName: $n
  hostPID: true
  restartPolicy: Never
  tolerations: $tol
  containers:
  - name: c
    image: public.ecr.aws/docker/library/busybox:1.36
    securityContext: {privileged: true}
    command: ["nsenter","-t","1","-m","-u","-i","-n","-p","--","sh","-c",
      "for r in \$(ctr -n k8s.io images ls -q | grep \"${IMAGE%%:*}\"); do ctr -n k8s.io images rm --sync \$r >/dev/null 2>&1; done; sleep 3; if ctr -n k8s.io images ls -q | grep -q \"${IMAGE%%:*}\"; then echo still-present; else echo purged; fi"]
YAML
  done
  kubectl -n "$NS" wait --for=jsonpath='{.status.phase}'=Succeeded pod -l app=i1-purge --timeout=180s >/dev/null || true
  for p in $(kubectl -n "$NS" get pods -l app=i1-purge -o name); do echo "$(kubectl -n "$NS" get "$p" -o jsonpath='{.spec.nodeName}' | cut -d. -f1): $(kubectl -n "$NS" logs "$p" 2>/dev/null | tail -1)"; done
  kubectl -n "$NS" delete pods -l app=i1-purge --wait=true >/dev/null
}

run_set() {  # run_set <tag> <node...>
  local tag=$1; shift
  kubectl create ns "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  local t0; t0=$(date +%s)
  local y=".tmp/i1-$tag-pods.yaml"; : > "$y"
  for n in "$@"; do
    cat >> "$y" <<YAML
---
apiVersion: v1
kind: Pod
metadata: {name: $tag-$(echo "$n" | cut -d. -f1), namespace: $NS, labels: {app: i1, set: $tag}}
spec:
  nodeName: $n
  restartPolicy: Never
  tolerations: $tol
  containers:
  - name: c
    image: $IMAGE
    imagePullPolicy: IfNotPresent
    command: ["sleep","1800"]
    resources: {requests: {cpu: 100m, memory: 128Mi}}
YAML
    if [[ -n "${IMAGE2:-}" && -n "${SPLIT:-}" ]]; then cat >> "$y" <<YAML
---
apiVersion: v1
kind: Pod
metadata: {name: $tag-2-$(echo "$n" | cut -d. -f1), namespace: $NS, labels: {app: i1, set: $tag}}
spec:
  nodeName: $n
  restartPolicy: Never
  tolerations: $tol
  containers:
  - name: c
    image: $IMAGE2
    imagePullPolicy: IfNotPresent
    command: ["sleep","1800"]
    resources: {requests: {cpu: 100m, memory: 128Mi}}
YAML
    elif [[ -n "${IMAGE2:-}" ]]; then cat >> "$y" <<YAML
  - name: c2
    image: $IMAGE2
    imagePullPolicy: IfNotPresent
    command: ["sleep","1800"]
    resources: {requests: {cpu: 100m, memory: 128Mi}}
YAML
    fi
  done
  kubectl apply -f "$y" >/dev/null
  local want=$#; [[ -n "${SPLIT:-}" ]] && want=$(( $# * 2 ))   # SPLIT: 노드마다 Pod 2개(IMAGE, IMAGE2)
  for i in $(seq 1 "$WAIT_LOOPS"); do
    local r; r=$(kubectl -n "$NS" get pods -l set="$tag" --no-headers 2>/dev/null | grep -c Running || true)
    [[ "$r" -ge "$want" ]] && break; sleep 5
  done
  local t1; t1=$(date +%s)
  if [[ -n "${EXEC:-}" ]]; then  # EXEC: 컨테이너가 뜬 뒤 실행할 명령(lazy loading이면 여기서 실제로 파일을 읽는다)
    for p in $(kubectl -n "$NS" get pods -l set="$tag" -o name); do
      local e0; e0=$(date +%s.%N); kubectl -n "$NS" exec "$p" -c c -- sh -c "$EXEC" >/dev/null 2>&1 || echo "  (EXEC 실패: $p)"
      echo "- $p 컨테이너 시작 후 \`$EXEC\` 실행: **$(awk -v a="$e0" -v b="$(date +%s.%N)" 'BEGIN{printf "%.1f", b-a}')s**"
    done
  fi
  kubectl -n "$NS" get pods -l set="$tag" -o json > ".tmp/i1-$tag-pods.json"
  kubectl -n "$NS" get events -o json > ".tmp/i1-$tag-events.json"
  kubectl get nodes -o json > ".tmp/i1-$tag-nodes.json"
  python3 - ".tmp/i1-$tag-pods.json" ".tmp/i1-$tag-events.json" "$t0" "$t1" ".tmp/i1-$tag-nodes.json" <<'PY'
import json, sys, re, datetime as dt
pods = json.load(open(sys.argv[1]))["items"]; ev = json.load(open(sys.argv[2]))["items"]
t0, t1 = float(sys.argv[3]), float(sys.argv[4])
P = lambda s: dt.datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc).timestamp()
def dur(s):
    tot = 0.0
    for v, u in re.findall(r"([\d.]+)(ms|h|m|s)", s):
        tot += float(v) * {"h": 3600, "m": 60, "s": 1, "ms": 0.001}[u]
    return tot
nodes = {n["metadata"]["name"]: n["metadata"]["labels"] for n in json.load(open(sys.argv[5]))["items"]}
rows = []; created = []; starts = []
for p in pods:
    name = p["metadata"]["name"]; nn = p["spec"]["nodeName"]
    created.append(P(p["metadata"]["creationTimestamp"]))
    msgs = [e["message"] for e in ev if e["involvedObject"].get("name") == name and e["reason"] == "Pulled"]
    pull = "-"
    if msgs:
        ms = [re.search(r" in ([0-9hms.]+) \(([0-9hms.]+) including waiting\)", x) for x in msgs]
        ms = [m for m in ms if m]
        m = ms[-1] if ms else None
        if m: pull = " + ".join(f"{dur(x.group(1)):.0f}s (대기 포함 {dur(x.group(2)):.0f}s)" for x in ms)
        elif "already present" in msgs[-1]: pull = "0s (already present)"
    started = None
    cs = p.get("status", {}).get("containerStatuses", [])
    sts = [c.get("state", {}).get("running", {}).get("startedAt") for c in cs]
    if cs and all(sts):  # 컨테이너가 여럿이면(IMAGE2) 마지막 컨테이너가 시작한 시각
        last = max(P(st) for st in sts); started = last - P(p["metadata"]["creationTimestamp"]); starts.append(last)
    lb = nodes.get(nn, {})
    rows.append((name, nn.split(".")[0], lb.get("node.kubernetes.io/instance-type", "?"), lb.get("topology.kubernetes.io/zone", "?")[-2:], pull, f"{started:.0f}s" if started is not None else "not running"))
def stat(v):
    v = sorted(v); q = lambda f: v[min(len(v) - 1, int(round(f * (len(v) - 1))))]
    return f"최소 {v[0]:.0f}s / p50 {q(.5):.0f}s / 평균 {sum(v)/len(v):.0f}s / p90 {q(.9):.0f}s / 최대 {v[-1]:.0f}s"
vals = [float(r[5][:-1]) for r in rows if r[5].endswith("s")]
print(f"- Pod {len(rows)}개, 컨테이너 시작 {len(vals)}개")
if vals:
    print(f"- Pod 생성 → 컨테이너 시작: **{stat(vals)}**")
    print(f"- gang 시작 시간(첫 Pod 생성 → 마지막 컨테이너 시작): **{max(starts) - min(created):.0f}s**")
    groups = {}
    for r in rows:
        if r[5].endswith("s"):
            groups.setdefault(f"{r[2]} {r[3]}", []).append(float(r[5][:-1]))
    print("\n| instance type, AZ | 노드 수 | Pod 생성 → 컨테이너 시작 |\n|---|---|---|")
    for k in sorted(groups): print(f"| {k} | {len(groups[k])} | {stat(groups[k])} |")
print("\n<details><summary>Pod별 결과</summary>\n")
print("| Pod | 노드 | instance type | AZ | 이미지 pull 시간 (kubelet 이벤트) | Pod 생성 → 컨테이너 시작 |")
print("|---|---|---|---|---|---|")
for r in sorted(rows): print("| " + " | ".join(r) + " |")
print("\n</details>")
PY
  kubectl -n "$NS" delete pods -l set="$tag" --wait=true >/dev/null
}

all() {
  {
    echo "## I1. 큰 학습 이미지 다운로드 시간 (노드 1대 vs 8대 동시 vs 미리 받아 둔 경우)"
    echo
    echo "- 이미지: \`$IMAGE\`"
    echo "- 노드: m5.xlarge 8대(AZ 2a 3대, 2b 3대, 2d 2대), EKS AL2023 기본 containerd(SOCI parallel pull 설정 안 함), registry는 public ECR, NAT gateway 1개(AZ 2a) 경유"
    echo "- Pod는 \`nodeName\`으로 노드에 바로 놓아 스케줄러 영향을 뺐다"
    echo
    echo "### 각 노드에서 이미지 삭제"
    echo '```'; purge; echo '```'
    echo
    echo "### I1a. 노드 1대만 받을 때"
    echo
    run_set i1a "${NODES[0]}"
    echo
    echo '```'; purge; echo '```'
    echo
    echo "### I1b. 노드 8대가 동시에 받을 때"
    echo
    run_set i1b "${NODES[@]}"
    echo
    echo "### I1c. 이미지를 받아 둔 노드 8대에서 다시 시작 (pre-pull 효과)"
    echo
    run_set i1c "${NODES[@]}"
  } | tee "$OUT/i1-image-pull.md"
  purge >/dev/null
  clean
}

single() {  # 노드 1대 단독 재측정
  { echo "### I1a 재측정: 노드 1대만 받을 때 ($1)"; echo; echo '```'; purge; echo '```'; echo; run_set i1a2 "$1"; } | tee -a "$OUT/i1-image-pull.md"
  purge >/dev/null; clean
}

cold() {  # 재측정: 한 번도 받지 않은 이미지로 8대 동시 → warm → 다른 새 이미지로 노드 1대씩
  local B=${IMAGE_B:-public.ecr.aws/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2}
  local A=${IMAGE_A:-public.ecr.aws/deep-learning-containers/pytorch-inference:2.6.0-gpu-py312-cu124-ubuntu22.04-ec2}
  local via=${VIA:-public ECR, NAT gateway 1개(AZ 2a) 경유}
  {
    echo "## I1 재측정 (cold 이미지)"
    echo
    echo "- run1의 purge가 containerd content를 지우지 못해서, 노드에 한 번도 받은 적 없는 이미지로 다시 쟀다"
    echo "- 노드: m5.xlarge 8대(AZ 2a 3대, 2b 3대, 2d 2대), gp3 80GB(3000 IOPS, 125 MiB/s), EKS AL2023 기본 containerd, 경로: $via"
    echo
    echo "### I1b. 노드 8대가 동시에 받을 때"
    echo
    echo "- 이미지: \`$B\`"
    echo
    IMAGE=$B run_set i1b "${NODES[@]}"
    echo
    echo "### I1c. 같은 노드 8대에서 다시 시작 (pre-pull 효과)"
    echo
    IMAGE=$B run_set i1c "${NODES[@]}"
    echo
    echo "### I1a. 노드 1대만 받을 때 (AZ마다 1대, 한 번에 1대씩)"
    echo
    echo "- 이미지: \`$A\` (I1b와 다른 새 이미지)"
    echo
    local picked=() z seen=""
    for n in "${NODES[@]}"; do
      z=$(kubectl get node "$n" -o jsonpath='{.metadata.labels.topology\.kubernetes\.io/zone}')
      [[ " $seen " == *" $z "* ]] && continue; seen="$seen $z"; picked+=("$n")
    done
    for n in "${picked[@]}"; do
      echo "#### $(echo "$n" | cut -d. -f1) ($(kubectl get node "$n" -o jsonpath='{.metadata.labels.topology\.kubernetes\.io/zone}'))"
      echo
      IMAGE=$A run_set "i1a-$(echo "$n" | cut -d. -f1 | tr . -)" "$n"
      echo
    done
  } | tee "$OUT/i1-image-pull-cold.md"
  clean
}

scale_ng() {  # scale_ng <N>: pull-test node group을 N대로 맞추고 Ready 노드 수를 기다린다(최대 READY_WAIT초)
  local want=$1 waited=0
  aws eks update-nodegroup-config --cluster-name k8s-gpu-sched --region ap-northeast-2 --nodegroup-name pull-test \
    --scaling-config minSize=0,maxSize=256,desiredSize="$want" >/dev/null
  while :; do
    local r; r=$(kubectl get nodes -l role=pull-test --no-headers 2>/dev/null | grep -cw Ready || true)
    local t; t=$(kubectl get nodes -l role=pull-test --no-headers 2>/dev/null | wc -l)
    if [[ "$want" -eq 0 ]]; then [[ "$t" -eq 0 ]] && break
    else [[ "$r" -ge "$want" ]] && break; fi
    (( waited >= ${READY_WAIT:-1200} )) && { echo "  (대기 ${waited}s 끝: Ready $r / 요청 $want)" >&2; break; }
    sleep 20; waited=$((waited + 20))
  done
  echo "  node group $want 요청 → Ready $(kubectl get nodes -l role=pull-test --no-headers 2>/dev/null | grep -cw Ready || true) (${waited}s)" >&2
}

scale() {  # 16/32/64/128/256대: 단계마다 새 노드(이미지 없음)에서 동시에 받는다
  local IMG=${IMAGE_B:-public.ecr.aws/deep-learning-containers/pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2}
  local f=${SCALE_OUT:-$OUT/i1-image-pull-scale.md}
  local via=${VIA:-public ECR, NAT gateway 1개(AZ 2a) 경유}
  [[ -f "$f" ]] || {
    echo "## I1 확장: 노드 수를 2배씩 늘리며 동시에 받을 때 ($via)"
    echo
    echo "- 이미지: \`$IMG\` (압축 10.2GB, I1b 8대와 같은 이미지)"
    echo "- 노드: m5.xlarge / m6i.xlarge / m7i.xlarge 혼합(vCPU 4, 16GiB), AZ 2a/2b/2d, gp3 80GB(3000 IOPS, 125 MiB/s), EKS AL2023 기본 containerd, 경로: $via"
    echo "- 단계마다 node group을 0대로 줄였다가 다시 늘려 모든 노드가 처음 받는(cold) 상태에서 잰다"
    echo "- Pod는 한 번의 \`kubectl apply\`로 만들고 \`nodeName\`으로 노드에 바로 놓는다"
  } > "$f"
  for N in ${STEPS:-16 32 64 128 256}; do
    echo "=== $(date +%T) $N대" >&2
    scale_ng "$N"
    mapfile -t NODES < <(kubectl get nodes -l role=pull-test --no-headers | awk '$2=="Ready"{print $1}' | sort)
    { echo; echo "### ${N}대 요청 (Ready ${#NODES[@]}대, $(date -u +%H:%M) UTC)"; echo
      IMAGE=$IMG run_set "s$N" "${NODES[@]}"; } | tee -a "$f"
    clean
    scale_ng 0
  done
}

measure() {  # measure: ROLE의 노드 전부에서 IMAGE를 한 번 받는다. LABEL로 제목, OUTF로 결과 파일(덧붙임)
  local f=${OUTF:-$OUT/i2-pull-methods.md} label=${LABEL:-measure}
  mapfile -t NODES < <(kubectl get nodes -l role=$ROLE --no-headers | awk '$2=="Ready"{print $1}' | sort)
  [[ ${#NODES[@]} -gt 0 ]] || { echo "role=$ROLE Ready 노드 없음"; return 1; }
  local tag=$ROLE   # Pod 이름 접두어. 노드별 node group을 동시에 재도 겹치지 않게 NS도 ROLE마다 따로 쓴다
  { echo; echo "### $label ($(date -u +%H:%M) UTC)"; echo
    echo "- 이미지: \`$IMAGE\`${IMAGE2:+ + \`$IMAGE2\`}"
    echo "- 노드: $(for n in "${NODES[@]}"; do kubectl get node "$n" -o jsonpath='{.metadata.labels.node\.kubernetes\.io/instance-type} {.metadata.labels.topology\.kubernetes\.io/zone}'; echo -n ' '; done)"
    echo
    run_set "$tag" "${NODES[@]}"; } | tee -a "$f"
  clean
}

case "${1:-all}" in
  all|purge|clean|cold|scale) "${1:-all}" ;;
  measure) NS=i2-$ROLE; measure ;;
  single) single "$2" ;;
  *) echo "usage: $0 [all|purge|clean]"; exit 1 ;;
esac
