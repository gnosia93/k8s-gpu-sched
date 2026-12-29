# 테스트 환경과 결과

[← README](../README.md) · 원본 로그: [results/](../results/)

## 4. 테스트 환경

- Amazon EKS 1.35, ap-northeast-2. 클러스터 정의: [infra/cluster.yaml](../infra/cluster.yaml)
- 가짜 GPU 노드(m5.xlarge에 `nvidia.com/gpu` extended resource를 patch), 실제 GPU 노드(g6.xlarge L4, p4d.24xlarge A100), KWOK 가짜 노드(대규모 테스트)
- 자세한 내용: [docs/test-plan.md](test-plan.md)

## 5. 테스트 결과

> [!NOTE]
> 판정 기호: ✅ 기대대로 동작 / ⚠️ 동작하지만 주의할 점 있음 / ❌ 기대와 다름. 테스트 환경은 [4. 테스트 환경](test-results.md#4-테스트-환경)과 같고, 가짜 GPU 노드 8대 × 8 = GPU 64장입니다.

### Phase 0. 기준선: 기본 kube-scheduler만 사용

분산 학습처럼 **모든 Pod가 모여야(rendezvous) 시작하는** Job 2개를 동시에 제출했습니다. 두 Job을 합친 요청(80장)이 클러스터(64장)보다 큽니다.

| 조건 | 시행 | deadlock | partial | clean | 결과 |
|---|---|---|---|---|---|
| Job당 Pod 5개 × GPU 8 | 5회 | 0 | 5 | 0 | ⚠️ 매번 한 Job은 실행되지만, 다른 Job이 Pod 3개로 **GPU 24장(37.5%)을 붙잡고 놂** |
| Job당 Pod 10개 × GPU 4 | 5회 | **2** | 3 | 0 | ❌ 5번 중 2번은 **GPU 64장을 모두 붙잡고 두 Job 모두 시작하지 못함**(Pod 9개/7개) |

> [!NOTE]
> **deadlock**: 두 Job 모두 Pod를 일부만 받아서 서로 상대가 GPU를 놓기를 기다리는 상태입니다. **partial**: 한 Job은 실행되지만 다른 Job이 GPU를 일부 붙잡고 기다리는 상태입니다. **clean**: 낭비 없이 한 Job만 실행되는 상태입니다.

Pod 수가 많을수록 Job controller가 Pod를 묶음 단위로 만들면서 두 Job의 Pod가 섞이고, 그래서 deadlock이 잘 생깁니다. 기본 kube-scheduler만으로는 분산 학습 Job의 GPU 낭비와 deadlock을 막을 수 없습니다. 근거: [results/phase0/](../results/phase0/)

### Phase 1. Kueue v0.21.2

큐 구성: ClusterQueue 3개(team-a 32, team-b 16, team-c 16)를 cohort `gpu-pool`로 묶음. 선점 정책은 `withinClusterQueue: LowerPriority`, `reclaimWithinCohort: Any`. 매니페스트: [manifests/kueue/](../manifests/kueue/)

| ID | 시나리오 | 기대 결과 | 실제 결과 | 판정 |
|---|---|---|---|---|
| S1 | 세 팀이 동시에 쿼터의 2배를 제출 | 팀별로 쿼터만큼만 실행 | A 32 / B 16 / C 16만 Admitted, 나머지는 `WaitingForQuota` | ✅ [로그](../results/phase1/s1-quota.md) |
| S2 | 같은 큐에서 low로 쿼터를 채운 뒤 high 제출 | low 하나가 선점되고 high 실행 | `job-a-low-1`이 `Preempted: InClusterQueue`, high Admitted. 다른 팀은 영향 없음 | ✅ [로그](../results/phase1/s2-priority-preemption.md) |
| S3 | A가 B, C의 빈 쿼터를 빌려 64장 사용 → B가 제출 | B 몫을 A에게서 회수 | A가 GPU 32장을 빌려 씀 → B 제출 후 A의 Job 하나가 `Preempted: InCohortReclamation`, B Admitted | ✅ [로그](../results/phase1/s3-borrow-reclaim.md) |
| S4 | C가 비운 16장을 A, B가 경쟁. A가 30초 먼저 대량 제출 | 먼저 온 A가 독차지하지 않고 공정하게 나눔 | 빌린 16장이 **A 8 / B 8**로 나뉨. 그 과정에서 A의 Job 하나가 `Preempted: InCohortFairSharing`. A가 끝난 뒤에는 B가 남는 GPU를 모두 사용(48장) | ✅ [로그](../results/phase1/s4-fair-sharing.md) |
| S5a | Phase 0과 같은 Job 2개(Pod 5 × GPU 8)를 Kueue로 제출 | deadlock 없이 하나씩 실행 | 하나는 Admitted(Pod 5개 모두 Running), 하나는 Pending. **GPU를 붙잡고 노는 Pod 없음** | ✅ [로그](../results/phase1/s5-gang.md) |
| S5b | 노드 1대 cordon(실제 GPU 56, 쿼터 64) 후 64장 Job 제출. TAS flavor | waitForPodsReady로 evict 후 재대기 | **TAS가 실제 노드 용량을 보고 admission 자체를 거부**("fit only 7 out of 8 pod(s)"). Pod를 만들지 않아 GPU 낭비 없음 | ✅ (기대보다 좋음) [로그](../results/phase1/s5-gang.md) |
| S5c | S5b와 같은 상황, TAS 없는 flavor | waitForPodsReady로 evict 후 재대기 | Admitted → Pod 7개 Running, 1개 Pending → 2분 뒤 `EvictedDueToPodsReadyTimeout` → Pod 삭제 후 다시 admit(requeue count=1) | ⚠️ 동작하지만 timeout까지 **GPU 56장이 놀고**, 노드가 복구되지 않으면 계속 반복 [로그](../results/phase1/s5c-wait-for-pods-ready.md) |
| S6 | TAS required=rack / block | 같은 rack / block에만 배치, 안 들어가면 Pending | Pod 2개 → 같은 rack. Pod 4개 → 같은 block. rack에 안 들어가는 Pod 3개 → `TopologyPlacementFailed`로 Pending | ✅ [로그](../results/phase1/s6-tas.md) |
| S6b | TAS preferred=rack, rack 하나를 넘는 Job | 가까운 곳에 최소한으로 나눠 배치 | Pod 3개 → block-0 안 rack 2개. Pod 5개 → block-1 전체 + 1개 | ✅ [로그](../results/phase1/s6b-tas-preferred.md) |
| S7 | GPU 64장이 빈 상태에서 Kueue Job(Pod 8 × GPU 8)을 제출하고 바로 Kueue 밖 일반 Pod(GPU 8) 생성. TAS flavor | Kueue Job이 깨지지 않음 | 3회 모두 **일반 Pod가 노드 하나를 차지해 Kueue Job은 Pod 7개 Running, 1개 Pending**. TAS는 admission 시점의 노드 상태만 봄 | ❌ [로그](../results/phase1/s7-race-non-kueue-pod.md) |
| S7b | S7 + ValidatingAdmissionPolicy (`kueue.x-k8s.io/cluster-queue-name` label이 없는 GPU Pod 거부) | 일반 Pod 거부, Kueue Pod는 정상 | 일반 Pod는 `denied request`로 생성 실패. Kueue Job Pod 8개 모두 Running(label `cq-team-a`) | ✅ [로그](../results/phase1/s7b-deny-non-kueue-gpu-pod.md) [정책](../manifests/kueue/04-deny-gpu-without-queue.yaml) |
| S8 | Pod 8 × GPU 8 Job 실행 중 노드 1대 drain(대체 자리 없음) → 90초 뒤 uncordon | Workload 전체 evict 후 노드 복구 시 재실행 | drain 30초 안에 `Evicted: NodeFailures`로 **Workload 전체 evict**(남은 Pod 7개도 정리). 노드가 모자란 동안 `TopologyPlacementFailed`로 재admission 보류. uncordon 후 다시 Admitted, 64장 사용 | ✅ [로그](../results/phase1/s8-node-failure.md) |
| S9 | 팀 A 쿼터가 찬 상태에서 Pending Job의 `kueue.x-k8s.io/priority-class` label을 high로 변경 → 이후 Admitted Job을 low로 변경 | Workload 우선순위가 바뀌고 선점에 반영 | high로 바꾸자 priority 500→1000, a-2가 `Preempted: InClusterQueue`. low로 바꾸자 1000→100, normal Job에 선점됨. 외부 controller가 label만 바꿔 동적 우선순위를 만들 수 있음 | ✅ [로그](../results/phase1/s9-priority-label-change.md) |
| S10a | alpha PreemptionConfig(`timeConstraints.execution.minSeconds: 120`) 연결, 팀 내 classical 선점은 Never. a-old(165초 실행), a-new(15초 실행)가 쿼터를 채운 상태에서 high 2개 제출 | 120초 넘은 Workload만 선점 | 첫 high → **a-old 선점**(`ConfigurablePreemption`), a-new는 보호. 두 번째 high는 Pending → a-new가 120초를 넘기자 선점되어 Admitted. 이벤트: `because of preemption config min-exec-120s rule ...` | ✅ [로그](../results/phase1/s10a-min-exec-time.md) [설정](../manifests/kueue-alpha/preemption-config.yaml) |
| S10b | S10a + alpha PreemptionLimit(Global, 300초에 1회). low 2개(둘 다 120초 이상)가 쿼터를 채운 상태에서 high 2개 동시 제출 | 첫 300초 동안 선점 1회만 | 60초 후 선점 1회(status `Global: 1`), 두 번째 high는 Pending. 330초 후 두 번째 선점, high 2개 모두 Admitted | ✅ [로그](../results/phase1/s10b-preemption-limit.md) [설정](../manifests/kueue-alpha/preemption-limit.yaml) |

**Phase 1 정리**
- Kueue는 쿼터, 우선순위 선점, cohort 빌려 쓰기와 회수, Fair Sharing을 **설정만으로** 기대대로 처리했습니다.
- **deadlock을 막는 방식은 "Job 단위 admission"입니다.** Job 전체 쿼터가 확보될 때만 Pod를 만들기 때문에 Phase 0의 deadlock과 partial이 생기지 않았습니다.
- **Kueue를 거치지 않는 GPU Pod는 gang을 깹니다(S7).** Kueue가 admission한 뒤 kube-scheduler가 bind하기 전에 다른 Pod가 자리를 가져갈 수 있습니다. GPU 노드를 Kueue 전용으로 쓰려면 **ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod를 막는 것**이 필요합니다(S7b). 정책은 Kueue가 admission 때 Pod에 붙이는 `kueue.x-k8s.io/cluster-queue-name` label을 확인합니다. `queue-name` label은 Pod에 복사되지 않으므로 이 label로 검사하면 Kueue Pod까지 막힙니다(첫 실행에서 실제로 발생). 다만 사용자가 일반 Pod에 이 label을 직접 붙이면 통과하므로, 엄격하게 하려면 Kueue가 관리하는 Pod인지(ownerReference가 Kueue 연동 Job인지, scheduling gate 등)를 추가로 확인해야 합니다.
- 쿼터는 숫자일 뿐이라 **실제 노드 상태**(cordon, 장애)와 어긋날 수 있습니다. 이때 TAS를 켠 flavor는 admission 단계에서 막아 주고, TAS가 없으면 `waitForPodsReady` timeout 동안 GPU가 놉니다. **GPU flavor에는 TAS를 켜 두는 것을 권장합니다.**

### Phase 2-1. Volcano v1.16.1

Queue 구성: team-a `deserved` 32 / team-b 16 / team-c 16, `capability` 64, `reclaimable: true`. 스케줄러 설정은 `enqueue, allocate, preempt, reclaim, backfill` action과 `priority, gang, drf, predicates, capacity, nodeorder, binpack` 플러그인입니다. Job은 Kueue 테스트와 같은 batch/v1 Job에 PodGroup(`minMember` = Pod 수)을 연결했습니다. 매니페스트: [manifests/volcano/](../manifests/volcano/)

| ID | 시나리오 (Kueue 대응) | 실제 결과 | 판정 |
|---|---|---|---|
| V0 | Phase 0 deadlock 조건 (S5a) | 3번 모두 한 Job은 Pod 10개 전부 Running, 다른 Job은 0개(`NotEnoughResources`). **GPU를 붙잡고 노는 Pod 없음** | ✅ [로그](../results/phase2-volcano/v0-gang-deadlock.md) |
| V2 | 같은 큐 우선순위 선점 (S2) | `backoffLimit: 0`: low Job 2개(32장)가 깨지고 둘 다 Failed, 16장이 놂. **`backoffLimit: 6`: low 1개(16장)만 선점되고 Pod가 다시 만들어져 대기, team-a 32/32 사용** | ⚠️ [1차](../results/phase2-volcano/v2-priority-preemption.md) / ✅ [재실행](../results/phase2-volcano-backoff6/v2-priority-preemption.md) |
| V3 | 빌려 쓰기와 회수 (S3) | `backoffLimit: 6`: B 제출 후 A가 64 → 48로 **필요한 16장만** 회수. evict를 Pod 단위로 해서 A의 Job 2개에서 Pod 1개씩 빠진 뒤 하나는 다시 모여 실행 | ✅ [로그](../results/phase2-volcano-backoff6/v3-borrow-reclaim.md) |
| V4 | 공정 분배 (S4) | 최종 A 32 / B 32. C의 빈 16장이 **전부 나중에 온 B로** 감(Kueue는 8/8). 전환 중에 GPU가 놂(30초 후 24장, 120초 후 16장) | ⚠️ [로그](../results/phase2-volcano-backoff6/v4-fair-sharing.md) |
| V5 | 노드 부족: cordon 후 64장 Job (S5b/S5c) | 8개를 다 놓을 수 없으니 **하나도 bind하지 않음**(Pending 8). uncordon 30초 후 8개 한꺼번에 Running | ✅ [로그](../results/phase2-volcano/v5-gang-node-shortage.md) |

**Volcano 정리**
- **Pod 단위 gang**이라 실제 노드 상태를 보고 배치합니다. 노드가 부족해도 일부만 뜨는 일이 없습니다(V5). Kueue는 TAS를 켜야 같은 효과가 납니다.
- 선점과 회수는 **Pod를 evict**하는 방식입니다. batch/v1 Job을 `backoffLimit: 0`으로 쓰면 선점된 Job이 바로 **Failed**가 되고, 상태가 꼬여 과잉 선점까지 일어났습니다.

> [!WARNING]
> Volcano에서 batch/v1 Job을 쓸 때는 `backoffLimit`을 넉넉히 두거나, `policies: [{event: PodEvicted, action: RestartJob}]`이 있는 **Volcano Job(vcjob)** 을 써야 선점된 작업이 다시 실행됩니다. Kueue는 선점할 때 Job을 **suspend**하고 큐로 돌려보내므로 이 문제가 없습니다.

### Phase 2-2. KAI Scheduler v0.22.0

Queue 구성: 부모 `gpu-pool` 아래 team-a `quota` 32 / team-b 16 / team-c 16, `limit` 64, `overQuotaWeight` 1. Job은 같은 batch/v1 Job에 `kai.scheduler/batch-min-member` annotation(= Pod 수)을 붙여 gang을 걸었습니다. PriorityClass는 KAI 기본값인 `train`(50)을 low/normal로, `build-preemptible`(75)을 high로 썼습니다. 모두 `backoffLimit: 6`입니다. 매니페스트: [manifests/kai/](../manifests/kai/)

> [!NOTE]
> **KAI의 preemptible 구분**: PriorityClass 값이 **100 이상이면 non-preemptible**이 됩니다. non-preemptible 작업은 선점당하지 않는 대신 자기 큐의 `quota` 안에서만 실행되고 빌려 쓰기(over-quota)를 할 수 없습니다. 기본 제공 PriorityClass는 `train`(50), `build-preemptible`(75), `build`(100), `inference`(125)입니다.

| ID | 시나리오 (Kueue 대응) | 실제 결과 | 판정 |
|---|---|---|---|
| K0 | Phase 0 deadlock 조건 (S5a) | 3번 모두 한 Job은 Pod 10개 전부 Running, 다른 Job은 0개(`OverLimit`). 낭비 없음 | ✅ [로그](../results/phase2-kai/k0-gang-deadlock.md) |
| K2 | 같은 큐 우선순위 선점 (S2) | low Job **하나의 Pod 2개를 함께** evict(필요한 16장만), team-a 32/32 유지 | ✅ [로그](../results/phase2-kai/k2-priority-preemption.md) |
| K3 | 빌려 쓰기와 회수 (S3) | A의 가장 최근 Job **하나를 통째로** 회수, 64 → 48 | ✅ [로그](../results/phase2-kai/k3-borrow-reclaim.md) |
| K4 | 공정 분배 (S4) | C의 빈 16장을 **A 8 / B 8**로 나눔(A 40, B 24). 전환 중에도 64장 모두 사용. A가 끝난 뒤 B가 48장 사용 | ✅ [로그](../results/phase2-kai/k4-fair-sharing.md) |
| K5 | 노드 부족: cordon 후 64장 Job (S5b/S5c) | "Resources were found for 7 pods while 8 are required"로 하나도 bind하지 않음. uncordon 30초 후 8개 Running | ✅ [로그](../results/phase2-kai/k5-gang-node-shortage.md) |

**KAI 정리**
- 시나리오 5개가 모두 기대대로 동작했고, **선점과 회수를 gang(Job) 단위로** 해서 가장 깔끔했습니다.
- Queue에 `preemptMinRuntime`, `reclaimMinRuntime`(최소 실행 시간을 보장한 뒤에만 선점이나 회수 허용)이 있습니다. Kueue와 Volcano에는 없는 운영 정책입니다.
- PriorityClass 100이 preemptible 여부를 가르는 기준이라, **기존 PriorityClass 체계를 그대로 가져오면** 의도치 않게 빌려 쓰기가 막힐 수 있습니다.

### Phase 2 비교: 같은 시나리오, 스케줄러별 결과

| 시나리오 | 기본 kube-scheduler | Kueue | Volcano | KAI Scheduler |
|---|---|---|---|---|
| deadlock 조건 (Pod 10 × GPU 4 Job 2개) | ❌ deadlock 2/5, partial 3/5 | ✅ Job 단위 admission | ✅ Pod 단위 gang | ✅ Pod 단위 gang |
| 같은 큐 우선순위 선점 | - | ✅ Job 1개 suspend | ✅ 필요한 만큼(`backoffLimit` > 0 필요) | ✅ Job 1개 통째로 |
| 빌려 쓰기와 회수 | - | ✅ Job 1개 suspend | ✅ 필요한 만큼, Pod 단위 evict | ✅ Job 1개 통째로 |
| 공정 분배 (빈 16장) | - | ✅ 8 / 8 | ⚠️ 0 / 16, 전환 중 GPU 놂 | ✅ 8 / 8 |
| 노드 부족 (쿼터 ≥ 실제 GPU) | - | ✅ TAS flavor는 admission 거부 / ⚠️ TAS 없으면 timeout까지 GPU 놂 | ✅ bind하지 않음 | ✅ bind하지 않음 |
| 선점된 Job 처리 | - | **suspend 후 재대기**(Job 실패 없음) | Pod evict(`backoffLimit: 0`이면 Job Failed) | Pod evict(`backoffLimit: 0`이면 Job Failed) |
| 스케줄러 형태 | - | kube-scheduler 그대로 + admission | kube-scheduler 대체 | kube-scheduler 대체 |

### Phase 3~4

실제 GPU(L4, A100 MIG)와 KWOK 대규모 테스트 결과를 이어서 채웁니다.
