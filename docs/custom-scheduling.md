# 스케줄러별 기본 정책과 custom scheduling 구현 방법

비교 대상 버전: Kueue v0.21.2, Volcano v1.16.1, KAI Scheduler v0.22.0, kube-scheduler(Kubernetes 1.35).
API 이름과 시그니처는 각 프로젝트의 해당 release tag 소스에서 확인했습니다. 확인하지 못한 부분은 **(미확인)** 으로 표시했습니다.

- [1. 기본 제공 정책 비교](#1-기본-제공-정책-비교)
- [2. custom scheduling을 넣는 두 가지 방법](#2-custom-scheduling을-넣는-두-가지-방법)
- [3. 방법 A: 스케줄러를 고치지 않고 operator로 (테스트 완료)](#3-방법-a-스케줄러를-고치지-않고-operator로)
- [4. 방법 B: 스케줄러 안에 plugin 넣기](#4-방법-b-스케줄러-안에-plugin-넣기)
- [5. 어떤 방법을 고를까](#5-어떤-방법을-고를까)

## 1. 기본 제공 정책 비교

표시: ✅ 기본 제공 · ⚠️ 제공하지만 제약 있음 · 🧪 alpha 또는 기본 꺼짐 · ❌ 없음. 괄호는 이 저장소의 테스트 ID입니다.

### 1-1. 큐와 우선순위

| 정책 | Kueue | Volcano | KAI Scheduler | kube-scheduler |
|---|---|---|---|---|
| 대기열 정렬 | ClusterQueue `queueingStrategy`: `BestEffortFIFO`(기본, 앞 Workload가 안 들어가면 뒤를 먼저) / `StrictFIFO`. 우선순위가 첫째 기준, 같으면 생성 시각 | tier 순서대로 plugin의 JobOrderFn을 물어 처음 나온 결과로 정렬(기본: `priority` → `gang` → `drf`…). 모두 같으면 생성 시각 | plugin priority 순서대로 JobOrderFn(기본: `priority` plugin 1700). 모두 같으면 생성 시각 | `PrioritySort`(Pod priority → 시각). QueueSort plugin은 하나만 가능 |
| 우선순위 단위 | [WorkloadPriorityClass](https://kueue.sigs.k8s.io/docs/concepts/workload_priority_class/)(Pod priority와 분리) | Kubernetes PriorityClass(PodGroup `priorityClassName`) | Kubernetes PriorityClass. 기본 4개: train 50, build-preemptible 75, build 100, inference 125. **100 이상은 선점당하지 않음(non-preemptible), 쿼터 안에서만 실행** | Pod PriorityClass |
| 실행 중 우선순위 변경 | ✅ label `kueue.x-k8s.io/priority-class` 변경 반영([S9](test-scenarios.md#s9)) | ✅ PodGroup `priorityClassName` 변경 유지([V9](test-scenarios.md#v9)) | ❌ PodGroup 변경을 pod-grouper가 되돌림([K9](test-scenarios.md#k9)) | ❌ Pod `spec.priority`는 생성 후 변경 불가 |
| 우선순위에 숫자 더하기 | 🧪 Workload `spec.priorityBoost`(feature gate `PriorityBoost`) | ❌ | ❌ | ❌ |
| 대기 시간이 길면 앞당기기 | ❌ | ✅ `sla` plugin(`sla-waiting-time`) | ❌ (미확인) | ❌ |

### 1-2. 쿼터, 공정 분배, 빌려주기

| 정책 | Kueue | Volcano | KAI Scheduler | kube-scheduler |
|---|---|---|---|---|
| 팀별 쿼터 | ✅ ClusterQueue `nominalQuota`([S1](test-scenarios.md#s1)) | ✅ Queue `deserved`/`capability`(`proportion` 또는 `capacity` plugin)([V0](test-scenarios.md#v0)) | ✅ Queue `resources.<gpu/cpu/memory>.quota`/`limit`([K0](test-scenarios.md#k0)) | ❌ (ResourceQuota는 생성만 막음) |
| 계층형 쿼터 | ✅ Cohort 트리 | ✅ `capacity` plugin `enableHierarchy` | ✅ Queue `parentQueue` | ❌ |
| 빌려주기·회수 | ✅ Cohort `borrowingLimit`/`lendingLimit`, `reclaimWithinCohort`([S3](test-scenarios.md#s3)) | ✅ `reclaim` action + Queue `reclaimable`([V3](test-scenarios.md#v3)). **기본 설정에는 reclaim action이 꺼져 있음** | ✅ `overQuotaWeight`, `reclaim` action([K3](test-scenarios.md#k3)) | ❌ |
| 공정 분배 | ✅ [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/)(`fairSharing.weight`)([S4](test-scenarios.md#s4)), Admission Fair Sharing(사용량 기반, beta) | ✅ `drf`(Dominant Resource Fairness), `proportion` weight | ✅ deserved → over-quota를 priority와 weight로 분배. 사용량 기반 시간 공정 분배(`usageDBConfig`, Prometheus 필요) | ❌ |

### 1-3. 선점

| 정책 | Kueue | Volcano | KAI Scheduler | kube-scheduler |
|---|---|---|---|---|
| 같은 큐 안 선점 | ✅ `withinClusterQueue`: `Never`/`LowerPriority`/`LowerOrNewerEqualPriority` | ⚠️ `preempt` action. **기본 설정에는 꺼져 있음.** evict가 Pod 단위([V2](test-scenarios.md#v2), [V9](test-scenarios.md#v9)) | ✅ `preempt` action, gang 단위([K2](test-scenarios.md#k2)) | ✅ `DefaultPreemption`(Pod 단위) |
| 다른 큐에서 빌려 쓴 것 회수 | ✅ `reclaimWithinCohort`: `Never`/`LowerPriority`/`Any` | ⚠️ `reclaim` action(기본 꺼짐) | ✅ `reclaim` action | ❌ |
| 빌리면서 선점 | ⚠️ `borrowWithinCohort`(`maxPriorityThreshold`). [공식 문서](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/)상 classical preemption 전용이라 Fair Sharing을 켜면 쓰지 않음. 이 저장소는 Fair Sharing과 함께 설정해서 동작을 따로 확인하지 못함 | ❌ | ❌ | ❌ |
| 최소 실행 시간 보호 | 🧪 PreemptionConfig `timeConstraints`([S10a](test-scenarios.md#s10a)) | ⚠️ `cdp` plugin(cooldown protection) | ✅ Queue `preemptMinRuntime`/`reclaimMinRuntime`, `minruntime` plugin | ❌ |
| 선점 횟수 제한 | 🧪 PreemptionLimit([S10b](test-scenarios.md#s10b)) | ❌ | ❌ | ❌ |
| 선점 대상 규칙 직접 정의 | 🧪 [PreemptionConfig](https://kueue.sigs.k8s.io/docs/concepts/preemption/configurable_preemption/)(label, priority, 범위로 후보 지정) | ⚠️ `pdb`, `conformance`(시스템 Pod 보호) | ❌ 없음. annotation `kai.scheduler/preemption-delay`는 대상 선택이 아니라 Pending Job이 evict를 일으키기 전에 기다리는 시간입니다([kai-architecture.md](kai-architecture.md#8-확장-지점)) | ⚠️ PodDisruptionBudget 존중 |

### 1-4. gang, 배치, GPU

| 정책 | Kueue | Volcano | KAI Scheduler | kube-scheduler |
|---|---|---|---|---|
| gang(all-or-nothing) | ✅ Job 단위 admission + `waitForPodsReady`([S5](test-scenarios.md#s5)) | ✅ `gang` plugin(minAvailable)([V0](test-scenarios.md#v0)) | ✅ PodGroup `minMember`([K5](test-scenarios.md#k5)) | 🧪 1.35 alpha: Workload API + `GangScheduling`(feature gate `GenericWorkload`, `GangScheduling`) |
| 토폴로지 배치(rack/block) | ✅ [TAS](https://kueue.sigs.k8s.io/docs/concepts/topology_aware_scheduling/) required/preferred/unconstrained, slice([S6](test-scenarios.md#s6)) | ✅ `network-topology-aware`(HyperNode) | ✅ annotation `kai.scheduler/topology-required-placement` 등 | ⚠️ `PodTopologySpread`, affinity(gang 개념 없음) |
| binpack / spread | ➖ 배치는 kube-scheduler나 TAS가 함 | ✅ `binpack`(GPU 지정 필요, [F1](test-scenarios.md#f1)), `nodeorder`, `resource-strategy-fit` | ✅ `placementStrategy.gpu`: binpack/spread([F1](test-scenarios.md#f1)) | ✅ `NodeResourcesFit` `MostAllocated`/`LeastAllocated`/`RequestedToCapacityRatio` |
| GPU 나눠 쓰기 | ⚠️ MIG·time-slicing resource를 쿼터로 세기만 함 | ✅ `deviceshare`(vGPU) | ✅ annotation `gpu-fraction`, `gpu-memory`([G3b](test-scenarios.md#g3b)) | ❌ |
| NUMA 인지 | ❌ | ✅ `numa-aware` | ✅ `numa` plugin(기본 목록에는 없음) | ⚠️ kubelet Topology Manager |
| 노드 장애 시 gang 재시작 | ✅ Workload 전체 evict 후 재admit([S8](test-scenarios.md#s8)) | ⚠️ 남은 Pod가 GPU를 쥐고 기다림([N1](test-scenarios.md#n1)) | ⚠️ 남은 Pod evict, batch Job은 실패([N1](test-scenarios.md#n1)) | ❌ |
| 클러스터 여러 개 | ✅ [MultiKueue](https://kueue.sigs.k8s.io/docs/concepts/multikueue/)(beta) | ❌ | ❌ | ❌ |
| 노드 자동 확보와 연동 | ✅ ProvisioningRequest AdmissionCheck | ❌ | ❌ | ❌ |

> [!NOTE]
> **Volcano 기본 설정은 선점과 회수가 꺼져 있습니다.** Helm chart의 기본 `volcano-scheduler.conf`는 `actions: "enqueue, allocate, backfill"`입니다. 선점·회수를 쓰려면 `preempt`, `reclaim`을 actions에 넣어야 합니다. 이 저장소의 Volcano 테스트는 이 둘을 넣은 설정([manifests/volcano](../manifests/volcano))으로 했습니다.

## 2. custom scheduling을 넣는 두 가지 방법

"이번 주말까지 끝내야 하는 Job을 먼저"처럼 기본 정책에 없는 규칙을 넣는 방법은 두 가지입니다.

| | 방법 A: operator (스케줄러 밖) | 방법 B: plugin (스케줄러 안) |
|---|---|---|
| 하는 일 | controller가 Job을 보고 **스케줄러가 이미 이해하는 필드**(우선순위 등)를 바꿉니다 | 스케줄러의 정렬·선점·배치 함수 자체를 바꿉니다 |
| 스케줄러 이미지 | 그대로 | **다시 빌드**(네 스케줄러 모두 기본 이미지에 plugin을 꽂는 방법이 없음) |
| 표현할 수 있는 정책 | 스케줄러가 가진 손잡이(우선순위 단계, 쿼터, admission 허용 여부)의 조합 | 무엇이든(예: 마감 시각 순서로 정렬, 마감 있는 Job은 선점 대상에서 제외) |
| 운영 부담 | 작음. 스케줄러 업그레이드와 무관 | 큼. 스케줄러 새 버전마다 다시 빌드하고 API 변경을 따라가야 함 |

## 3. 방법 A: 스케줄러를 고치지 않고 operator로

구현: [scripts/deadline-priority-controller.sh](../scripts/deadline-priority-controller.sh) (kubectl로 만든 최소 구현, Kueue·Volcano·KAI). Kueue용 Go operator 샘플: [operators/deadline-priority/](../operators/deadline-priority/) (controller-runtime, Job watch, 팀별 한도, ValidatingAdmissionPolicy, kind e2e)

사용자는 Job에 마감 시각만 적습니다.

```yaml
metadata:
  annotations:
    example.com/deadline: "2027-01-02T15:00:00Z"
```

controller는 남은 시간이 24시간 이하면 high, 72시간 이하면 normal로 정하고, **올리기만** 합니다. 스케줄러마다 바꾸는 대상이 다릅니다.

| BACKEND | 바꾸는 것 | 결과 |
|---|---|---|
| `kueue` (Kueue 단독, Kueue + Volcano, Kueue + KAI) | Job label `kueue.x-k8s.io/priority-class` | ✅ [S11](test-scenarios.md#s11): 마감 5분 남은 Job만 normal → high, 바로 같은 팀 normal Job을 선점하고 실행 |
| `volcano` | PodGroup `spec.priorityClassName` | ⚠️ [V11](test-scenarios.md#v11): 마감 5분 남은 a-urgent만 vc-low → vc-high, 75초 안에 Running. 하지만 Volcano가 a-1, a-2에서 Pod를 **하나씩만** evict해서 두 gang이 반쯤 남은 채 GPU 16장을 쥠([V9](test-scenarios.md#v9)와 같음) |
| `kai` | 변경이 되돌려지므로([K9](test-scenarios.md#k9)) **아직 Pod가 하나도 bind되지 않은 Job만** 더 높은 PriorityClass로 다시 만듦(delete → create). 실행 중인 Job은 진행 상황을 잃으므로 건너뜀 | ✅ [K11](test-scenarios.md#k11): Pending이던 a-urgent가 build(100)로 다시 만들어져 a-2의 Pod 2개를 **gang 단위로** 선점하고 실행. 실행 중이던 a-1(마감 있음)은 "이미 실행 중이라 다시 만들지 않음"으로 건너뜀. 선점된 a-2는 `backoffLimit: 0`이라 Job이 Failed로 끝남([N1](test-scenarios.md#n1)과 같은 KAI 동작) |

```bash
BACKEND=kueue   HIGH_WITHIN=86400 NORMAL_WITHIN=259200 ./scripts/deadline-priority-controller.sh
BACKEND=volcano ./scripts/deadline-priority-controller.sh   # vc-low / vc-normal / vc-high
BACKEND=kai     ./scripts/deadline-priority-controller.sh   # train / build-preemptible / build
```

로그: [S11](../results/phase1/s11-deadline-controller.md) · [V11](../results/phase2-volcano/v11-deadline-controller.md) · [K11](../results/phase2-kai/k11-deadline-controller.md)

> [!NOTE]
> KAI 방식(다시 만들기)은 **아직 시작하지 않은 Job에만** 쓸 수 있습니다. 이미 실행 중인 Job의 우선순위를 올리려면 checkpoint를 남기고 다시 시작하거나, 4장처럼 스케줄러 plugin을 넣어야 합니다.

### Kueue에서 쓸 수 있는 다른 API 수준 확장

| 확장 | 하는 일 | 쓰임 |
|---|---|---|
| [AdmissionCheck](https://kueue.sigs.k8s.io/docs/concepts/admission_check/) | 쿼터를 잡은 Workload를 외부 controller가 `Ready`/`Retry`/`Rejected`로 판정. `Retry`는 evict 후 다시 대기(`requeueAfterSeconds`로 지연), `Rejected`는 비활성화. ClusterQueue `admissionChecksStrategy`로 연결 | 예산 승인, 마감 안에 끝낼 수 있는지 판단, 외부 용량 확인. **대기열 순서는 못 바꿈** |
| WorkloadPriorityClass label 변경 | 대기 중·실행 중 Job의 우선순위 변경 | 마감 기반 승격([S11](test-scenarios.md#s11)) |
| 🧪 `spec.priorityBoost` | 우선순위에 정수를 더함(음수 가능). 정렬과 선점 후보 선택에 반영 | 단계 대신 연속값으로 마감에 가까울수록 더 올리기 |
| 🧪 [PreemptionConfig](https://kueue.sigs.k8s.io/docs/concepts/preemption/configurable_preemption/) / PreemptionLimit | 선점 후보를 label, 숫자 label 범위, 우선순위, 실행 시간으로 지정. ClusterQueue annotation `kueue.x-k8s.io/preemption-config-name`으로 연결 | 최소 실행 시간 보호([S10a](test-scenarios.md#s10a)), 선점 횟수 제한([S10b](test-scenarios.md#s10b)) |

## 4. 방법 B: 스케줄러 안에 plugin 넣기

예제는 모두 같은 정책입니다. **마감 annotation이 빠른 Job을 먼저 정렬하고, 마감이 있는 Job은 선점 대상에서 뺍니다.**

### 4-1. Volcano

- 인터페이스(`pkg/scheduler/framework/interface.go`): `Plugin { Name() string; OnSessionOpen(ssn *Session); OnSessionClose(ssn *Session) }`
- 등록: `framework.RegisterPluginBuilder(name, func(framework.Arguments) framework.Plugin)`. 기본 plugin은 `pkg/scheduler/plugins/factory.go`의 `init()`에서 등록됩니다.
- 켜기: `volcano-scheduler.conf`의 `tiers[].plugins[]`에 이름을 넣습니다. **같은 tier 안에서 앞에 둔 plugin의 결과가 먼저 적용**됩니다. `deadline`을 `priority` 앞에 두면 마감이 우선순위보다 앞서고, 뒤에 두면 같은 우선순위끼리만 마감으로 정렬합니다.
- 주요 hook(`framework/session_plugins.go`):

| 목적 | 등록 함수 | callback |
|---|---|---|
| Job 정렬 | `AddJobOrderFn` | `func(l, r interface{}) int` (음수면 l 먼저) |
| 큐 정렬 | `AddQueueOrderFn` | 같음 |
| 선점 대상 | `AddPreemptableFn` | `func(preemptor *TaskInfo, preemptees []*TaskInfo) ([]*TaskInfo, int)` |
| 회수 대상 | `AddReclaimableFn` | 같음 |
| 대기열 진입 허용 | `AddJobEnqueueableFn` | `func(interface{}) int` (투표) |
| 노드 필터 / 점수 | `AddPredicateFn` / `AddNodeOrderFn` | `func(*TaskInfo, *NodeInfo) error` / `(float64, error)` |

- 외부 plugin 로딩: `--plugins-dir` 옵션(`.so` 파일을 Go plugin으로 읽음)이 있습니다. 하지만 공식 이미지는 `SUPPORT_PLUGINS=no`(`CGO_ENABLED=0`)로 빌드돼 `.so`를 읽을 수 없습니다. `SUPPORT_PLUGINS=yes`로 이미지를 다시 빌드하고, plugin도 같은 Go 버전과 의존성으로 빌드해야 합니다. **결국 이미지는 새로 빌드합니다.**

```go
package main // go build -buildmode=plugin -o deadline.so  (또는 pkg/scheduler/plugins/factory.go에 등록)

import (
	"time"

	"volcano.sh/volcano/pkg/scheduler/api"
	"volcano.sh/volcano/pkg/scheduler/framework"
)

const key = "example.com/deadline"

type deadlinePlugin struct{ args framework.Arguments }

func New(a framework.Arguments) framework.Plugin { return &deadlinePlugin{args: a} }
func (p *deadlinePlugin) Name() string            { return "deadline" }

func deadline(j *api.JobInfo) (time.Time, bool) {
	if j.PodGroup == nil {
		return time.Time{}, false
	}
	t, err := time.Parse(time.RFC3339, j.PodGroup.Annotations[key])
	return t, err == nil
}

func (p *deadlinePlugin) OnSessionOpen(ssn *framework.Session) {
	ssn.AddJobOrderFn(p.Name(), func(l, r interface{}) int {
		lt, lok := deadline(l.(*api.JobInfo))
		rt, rok := deadline(r.(*api.JobInfo))
		switch {
		case lok && !rok:
			return -1
		case !lok && rok:
			return 1
		case !lok && !rok, lt.Equal(rt):
			return 0
		case lt.Before(rt):
			return -1
		}
		return 1
	})
	// 마감이 있는 Job의 Pod는 선점 대상에서 뺀다
	ssn.AddPreemptableFn(p.Name(), func(_ *api.TaskInfo, cands []*api.TaskInfo) ([]*api.TaskInfo, int) {
		var out []*api.TaskInfo
		for _, t := range cands {
			if j, ok := ssn.Jobs[t.Job]; ok { // (미확인) ssn.Jobs 조회 방식
				if _, has := deadline(j); has {
					continue
				}
			}
			out = append(out, t)
		}
		return out, 0 // (미확인) 반환 int의 투표 상수 의미
	})
}

func (p *deadlinePlugin) OnSessionClose(*framework.Session) {}
```

```yaml
# volcano-scheduler.conf
actions: "enqueue, allocate, preempt, reclaim, backfill"
tiers:
- plugins:
  - name: deadline      # priority보다 앞: 마감이 우선순위보다 우선
  - name: priority
  - name: gang
  - name: conformance
- plugins:
  - name: drf
  - name: predicates
  - name: capacity      # 이 저장소 설정(manifests/volcano/values.yaml). proportion과 함께 켜지 않음
  - name: nodeorder
  - name: binpack
```

### 4-2. KAI Scheduler

- 인터페이스(`pkg/scheduler/framework/interface.go`): Volcano와 같은 모양 `Plugin { Name(); OnSessionOpen(ssn); OnSessionClose(ssn) }`(둘 다 kube-batch 계열)
- 등록: `framework.RegisterPluginBuilder(name, func(framework.PluginArguments) framework.Plugin)`. 기본 plugin은 `pkg/scheduler/plugins/factory.go`의 `InitDefaultPlugins()`에서 등록됩니다.
- **외부 plugin 로딩 방법이 없습니다.** `.so` 로딩도 plugins-dir 옵션도 없습니다. fork하거나, `RegisterPluginBuilder`를 부른 뒤 KAI의 `app.RunApp()`을 호출하는 자체 `main.go`를 만들어 빌드합니다. 후자는 소스 구조상 가능하지만 문서에 있는 방법은 아닙니다(미확인).
- 켜기: `SchedulingShard` CR의 `spec.plugins.<이름>: {enabled, priority, arguments}`. **priority가 큰 plugin이 먼저** 적용됩니다. 기본 `priority` plugin이 1700이므로 마감을 우선순위보다 앞세우려면 1750처럼 더 크게 줍니다.
- 주요 hook(`framework/session_plugins.go`):

| 목적 | 등록 함수 | callback |
|---|---|---|
| Job 정렬 | `AddJobOrderFn` (이름 인자 없음) | `func(l, r interface{}) int` |
| 선점·회수 대상 거르기 | `AddPreemptVictimFilterFn` / `AddReclaimVictimFilterFn` | `func(pendingJob, victim *podgroup_info.PodGroupInfo) bool` |
| 선점 시나리오 검증 | `AddPreemptScenarioValidatorFn` | `func(ScenarioInfo) bool` |
| 노드 필터 / 점수 | `AddPredicateFn` / `AddNodeOrderFn` | `func(*PodInfo, *PodGroupInfo, *NodeInfo) error` / `func(*PodInfo, *NodeInfo) (float64, error)` |

```go
package deadline

import (
	"time"

	"github.com/kai-scheduler/KAI-scheduler/pkg/scheduler/api/podgroup_info"
	"github.com/kai-scheduler/KAI-scheduler/pkg/scheduler/framework"
)

const key = "example.com/deadline"

type plugin struct{}

func New(_ framework.PluginArguments) framework.Plugin { return &plugin{} }
func (p *plugin) Name() string                         { return "deadline" }

func dl(j *podgroup_info.PodGroupInfo) (time.Time, bool) {
	if j.PodGroup == nil {
		return time.Time{}, false
	}
	t, err := time.Parse(time.RFC3339, j.PodGroup.Annotations[key])
	return t, err == nil
}

func (p *plugin) OnSessionOpen(ssn *framework.Session) {
	ssn.AddJobOrderFn(func(l, r interface{}) int {
		lt, lok := dl(l.(*podgroup_info.PodGroupInfo))
		rt, rok := dl(r.(*podgroup_info.PodGroupInfo))
		switch {
		case lok && !rok:
			return -1
		case !lok && rok:
			return 1
		case !lok || lt.Equal(rt):
			return 0
		case lt.Before(rt):
			return -1
		}
		return 1
	})
	// 마감이 있는 Job은 선점·회수 대상에서 뺀다
	protect := func(_, victim *podgroup_info.PodGroupInfo) bool { _, has := dl(victim); return !has }
	ssn.AddPreemptVictimFilterFn(protect)
	ssn.AddReclaimVictimFilterFn(protect)
}

func (p *plugin) OnSessionClose(*framework.Session) {}

// main.go:  framework.RegisterPluginBuilder("deadline", deadline.New); app.RunApp()
```

```yaml
# SchedulingShard
spec:
  plugins:
    deadline:
      priority: 1750   # 기본 priority plugin(1700)보다 먼저
```

> [!NOTE]
> KAI의 PodGroup annotation은 pod-grouper가 Job에서 PodGroup을 만들 때 옮겨 적는 값입니다. Job에 단 `example.com/deadline`이 PodGroup에 전달되는지는 확인하지 않았습니다. 전달되지 않으면 plugin이 Pod annotation을 읽거나 pod-grouper도 함께 고쳐야 합니다.

### 4-3. kube-scheduler (Scheduling Framework)

- 공식 확장 방식입니다. [Scheduling Framework](https://kubernetes.io/docs/concepts/scheduling-eviction/scheduling-framework/) extension point: PreEnqueue, QueueSort, PreFilter, Filter, PostFilter, PreScore, Score, Reserve, Permit, PreBind, Bind, PostBind.
- 인터페이스(`k8s.io/kube-scheduler/framework`): `QueueSortPlugin { Plugin; Less(QueuedPodInfo, QueuedPodInfo) bool }`
- 빌드: `app.NewSchedulerCommand(app.WithPlugin("Deadline", deadline.New))`로 별도 스케줄러 바이너리를 만들고 `schedulerName`으로 고릅니다([scheduler-plugins](https://github.com/kubernetes-sigs/scheduler-plugins)가 이 방식).
- **제약:** QueueSort plugin은 모든 profile을 통틀어 하나만 쓸 수 있습니다. gang용 [Coscheduling](https://github.com/kubernetes-sigs/scheduler-plugins/tree/master/pkg/coscheduling) plugin이 이미 QueueSort를 쓰므로, 마감 정렬을 넣으려면 Coscheduling의 `Less`를 fork해서 합쳐야 합니다.
- 정렬 단위가 Pod라서 Job(gang) 단위 정책은 PodGroup을 직접 따라가야 합니다.

```go
package deadline

import (
	"context"
	"time"

	"k8s.io/apimachinery/pkg/runtime"
	fwk "k8s.io/kube-scheduler/framework"
)

const key = "example.com/deadline"

type Deadline struct{}

func New(_ context.Context, _ runtime.Object, _ fwk.Handle) (fwk.Plugin, error) { return &Deadline{}, nil }
func (*Deadline) Name() string                                                   { return "Deadline" }

func dl(p fwk.QueuedPodInfo) (time.Time, bool) {
	t, err := time.Parse(time.RFC3339, p.GetPodInfo().GetPod().Annotations[key]) // (미확인) 1.35 accessor 이름
	return t, err == nil
}

// Less: 마감이 빠른 Pod 먼저, 마감 없으면 Pod priority → 대기 시각
func (*Deadline) Less(a, b fwk.QueuedPodInfo) bool {
	at, aok := dl(a)
	bt, bok := dl(b)
	if aok != bok {
		return aok
	}
	if aok && !at.Equal(bt) {
		return at.Before(bt)
	}
	return a.GetTimestamp().Before(b.GetTimestamp()) // (미확인) accessor 이름
}
```

### 4-4. Kueue

**in-process plugin 인터페이스가 없습니다.** `pkg/scheduler`에 plugin registry가 없습니다. 정렬 순서(우선순위 → 생성 시각)는 코드를 고치지 않는 한 바꿀 수 없습니다. 그래서 3장의 API 수준 확장(우선순위 label, priorityBoost, AdmissionCheck, PreemptionConfig)이 사실상 유일한 방법이고, 이것만으로도 "마감 가까운 Job 먼저"는 [S11](test-scenarios.md#s11)처럼 구현됩니다.

Kueue + Volcano, Kueue + KAI 조합에서는 **정렬과 선점은 Kueue가, 노드 배치는 Volcano/KAI가** 맡습니다. 그래서 우선순위 정책은 Kueue 방식(방법 A)으로, 배치 정책(binpack, 토폴로지 점수 등)이 필요할 때만 Volcano/KAI plugin(방법 B)을 씁니다.

## 5. 어떤 방법을 고를까

| 상황 | 권장 |
|---|---|
| 우선순위 단계만 바꾸면 되는 정책(마감, VIP 팀, 야간 배치) | **방법 A.** Kueue([S11](test-scenarios.md#s11)) 또는 Volcano([V11](test-scenarios.md#v11))는 필드 변경으로 바로 됨. KAI는 Pending Job 재생성([K11](test-scenarios.md#k11)) |
| 승인, 예산, 외부 조건으로 admission을 막거나 미루기 | Kueue AdmissionCheck |
| 선점 대상을 세밀하게 정하기(최소 실행 시간, 횟수 제한, label 범위) | Kueue PreemptionConfig(alpha) 또는 KAI minruntime |
| 정렬 함수 자체를 바꿔야 함(마감 시각 순서, 비용 함수) | **방법 B.** Volcano plugin이 가장 자연스러움(tier 구조, 기본 정책도 plugin). KAI는 fork 부담. kube-scheduler는 QueueSort 하나 제약 |
| 노드 배치 규칙(점수, 필터) | Volcano/KAI plugin 또는 kube-scheduler Score/Filter plugin |
