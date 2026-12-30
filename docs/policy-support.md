# 고객 정책별 지원 여부

[← README](../README.md)

GPU 클러스터를 운영하는 고객이 자주 요구하는 스케줄링 정책을 하나씩 놓고, **기본 기능으로 되는지, 아니면 확장(operator, plugin)이 필요한지**를 정리했습니다. 기능별 상세 비교는 [custom-scheduling.md](custom-scheduling.md#1-기본-제공-정책-비교), 선점 정책과 Kueue 확장 API는 [preemption-and-extension.md](preemption-and-extension.md), 테스트 절차는 [test-scenarios.md](test-scenarios.md)에 있습니다.

버전: Kueue v0.21.2, Volcano v1.16.1, KAI Scheduler v0.22.0.

표시
- ✅ 기본 기능으로 되고 이 저장소에서 테스트로 확인
- 🧪 alpha 기능(feature gate 필요)으로 되고 테스트로 확인
- ⚠️ 되지만 한계가 있음(칸에 이유)
- 📄 공식 문서에 기능이 있지만 이 저장소에서는 테스트하지 않음
- 🔧 기본 기능으로는 안 되고 확장이 필요(operator 또는 plugin)
- ❌ 안 됨

## 1. 쿼터와 공정 분배

| 정책 | Kueue | Volcano | KAI Scheduler | 근거 |
|---|---|---|---|---|
| 팀별 GPU 보장량 | ✅ ClusterQueue `nominalQuota` | ✅ Queue `deserved` | ✅ Queue `quota` | [S1](test-scenarios.md#s1), [V0](test-scenarios.md#v0), [K0](test-scenarios.md#k0) |
| 팀별 상한 | 📄 `borrowingLimit` | 📄 Queue `capability` | ✅ Queue `limit` | [K0](test-scenarios.md#k0) (`OverLimit`) |
| 조직 → 팀 계층 | 📄 계층형 Cohort | 📄 `capacity` plugin `enableHierarchy` | ⚠️ Queue `parentQueue`(구성에만 사용, 계층 동작은 따로 확인 안 함) | [K0](test-scenarios.md#k0)~[K5](test-scenarios.md#k5) |
| 남는 GPU를 다른 팀이 빌려 쓰기 | ✅ Cohort borrowing | ✅ Queue `deserved` 초과 사용 | ✅ over-quota | [S3](test-scenarios.md#s3), [V3](test-scenarios.md#v3), [K3](test-scenarios.md#k3) |
| 빌려준 GPU 회수 | ✅ `reclaimWithinCohort` | ⚠️ `reclaim` action(기본 설정에 없음). Pod 단위로 회수 | ✅ reclaim, Job 단위 | [S3](test-scenarios.md#s3), [V3](test-scenarios.md#v3), [K3](test-scenarios.md#k3) |
| 남는 GPU를 비율대로 나누기 | ✅ Fair Sharing `weight` | 📄 `proportion`/`drf` plugin | ✅ `overQuotaWeight` | [S4](test-scenarios.md#s4), [K4](test-scenarios.md#k4) |
| 많이 쓴 팀을 뒤로 (사용량 기반 순서) | 📄 Admission Fair Sharing(beta) | 📄 `drf` | 📄 fairness(사용 이력) | - |

## 2. 우선순위와 선점

| 정책 | Kueue | Volcano | KAI Scheduler | 근거 |
|---|---|---|---|---|
| 높은 우선순위 Job이 낮은 Job을 선점 | ✅ Job 전체를 suspend | ⚠️ `preempt` action(기본 설정에 없음). **Pod 단위 evict라 gang이 반쯤 남을 수 있음** | ✅ gang 전체 evict | [S2](test-scenarios.md#s2), [V2](test-scenarios.md#v2), [K2](test-scenarios.md#k2) |
| 실행 중(대기 중) 우선순위 변경 | ✅ Job label `kueue.x-k8s.io/priority-class` | ⚠️ PodGroup `priorityClassName` 변경은 유지되지만 선점이 Pod 단위 | ❌ PodGroup 변경을 pod-grouper가 되돌림. Pending Job을 다시 만들어야 함 | [S9](test-scenarios.md#s9), [V9](test-scenarios.md#v9), [K9](test-scenarios.md#k9) |
| **마감(데드라인/SLA)이 가까우면 우선순위 올리기** | 🔧 operator로 label 변경 → ✅ 동작 확인. **[Go operator 샘플](../operators/deadline-priority/)** | 🔧 operator로 PodGroup 변경 → ⚠️ gang이 반쯤 남음 | 🔧 operator로 Pending Job 재생성 → ✅ Pending Job만 | [S11](test-scenarios.md#s11), [V11](test-scenarios.md#v11), [K11](test-scenarios.md#k11) |
| 마감 순서로 대기열 정렬 자체를 바꾸기 | 🔧 fork 필요(plugin 인터페이스 없음) | 🔧 plugin(JobOrderFn) 개발, 스케줄러 재빌드 | 🔧 plugin 개발, 스케줄러 재빌드 | [custom-scheduling.md 4장](custom-scheduling.md#4-방법-b-스케줄러-안에-plugin-넣기)(예제 코드, 빌드는 하지 않음) |
| 오래 기다린 Job 앞당기기 | ❌ | 📄 `sla` plugin(`sla-waiting-time`) | ❌ (확인 못 함) | - |
| 사용량이 많은 팀의 우선순위 내리기 | 🔧 controller가 label 변경(S9와 같은 방법) | 🔧 PodGroup 변경 | 🔧 재생성 | [S9](test-scenarios.md#s9) (변경 반영만 확인) |
| 최소 실행 시간 보장("시작 후 30분은 선점 금지") | 🧪 PreemptionConfig `timeConstraints.execution.minSeconds` | 📄 `cdp` plugin | 📄 Queue `preemptMinRuntime`/`reclaimMinRuntime` | [S10a](test-scenarios.md#s10a) |
| 선점 빈도 제한("5분에 1회") | 🧪 PreemptionLimit | ❌ | ❌ (확인 못 함) | [S10b](test-scenarios.md#s10b) |
| 선점 대상 규칙(label, 실행 시간 등) | 🧪 PreemptionConfig | 🔧 plugin | 🔧 plugin | [preemption-and-extension.md](preemption-and-extension.md) #4 |
| 선점 전에 checkpoint 저장 시간 주기 | ⚠️ Pod `terminationGracePeriodSeconds`(SIGTERM 뒤 대기)만 | ⚠️ 같음 | ⚠️ 같음(전용 기능은 확인 못 함) | - |

## 3. gang과 배치

| 정책 | Kueue | Volcano | KAI Scheduler | 근거 |
|---|---|---|---|---|
| gang(all-or-nothing) | ✅ Job 단위 admission. TAS + `waitForPodsReady`와 함께 쓰면 실무적으로 충분 | ✅ Pod 단위 bind | ✅ Pod 단위 bind | [S5a](test-scenarios.md#s5a), [S5b](test-scenarios.md#s5b), [V5](test-scenarios.md#v5), [K5](test-scenarios.md#k5), [차이 설명](concepts.md#gang-scheduling의-job-단위와-pod-단위) |
| 다른 스케줄러의 Pod와 섞여도 gang 유지 | ❌ → ValidatingAdmissionPolicy로 Kueue 밖 GPU Pod를 막으면 ✅ | 자체 스케줄러라 해당 없음 | 자체 스케줄러라 해당 없음 | [S7](test-scenarios.md#s7), [S7b](test-scenarios.md#s7b), [KV2](test-scenarios.md#kv2) |
| 같은 rack/block에 배치 | ✅ TAS required/preferred | 📄 `network-topology-aware` | 📄 Topology | [S6](test-scenarios.md#s6), [S6b](test-scenarios.md#s6b), [L4](test-scenarios.md#l4), [KV4](test-scenarios.md#kv4) |
| GPU 단편화 줄이기(binpack) | ✅ TAS가 모아서 배치. TAS 없으면 ❌ | ✅ `binpack`(GPU resource를 지정해야 함) | ✅ `placementStrategy.gpu: binpack` | [F1](test-scenarios.md#f1) |
| 노드 장애 시 gang 다시 실행 | ✅ Workload 전체 evict 후 노드가 돌아오면 재실행 | ⚠️ 남은 Pod가 GPU를 쥔 채 기다림 | ⚠️ 남은 Pod는 정리하지만 batch/v1 Job이 Failed | [S8](test-scenarios.md#s8), [N1](test-scenarios.md#n1) |
| GPU 나눠 쓰기 | ⚠️ time-slicing·MIG resource를 쿼터로 세기만 함 | 📄 `deviceshare`(vGPU) | ✅ `gpu-fraction` annotation(메모리 격리 없음) | [G3a](test-scenarios.md#g3a), [G3b](test-scenarios.md#g3b), [G4](test-scenarios.md#g4)(보류) |

## 4. 운영

| 정책 | Kueue | Volcano | KAI Scheduler | 근거 |
|---|---|---|---|---|
| 대규모 처리량(노드 192대, Job 2,000개) | ✅ 10분 안에 99% | ✅ 10분 안에 99% | ⚠️ binder 메모리를 올린 뒤 96% | [L1](test-scenarios.md#l1), [L5](test-scenarios.md#l5) |
| 최대 실행 시간, 예산 초과 시 중단 | 🔧 controller가 Workload `spec.active: false` | 🔧 controller | 🔧 controller | 테스트 안 함([preemption-and-extension.md](preemption-and-extension.md#kueue-위에-확장으로-개발할-수-있는가)) |
| 승인·예산 확인 뒤에 실행 | 🔧 AdmissionCheck + 커스텀 controller | 🔧 | 🔧 | 테스트 안 함 |
| 클러스터 여러 개에 나눠 보내기 | 📄 MultiKueue(beta) | ❌ | ❌ | - |
| 노드 자동 확보와 연동 | 📄 ProvisioningRequest AdmissionCheck | ❌ | ❌ | - |
| 마감 annotation을 쓸 수 있는 팀 제한 | 🔧 ValidatingAdmissionPolicy + operator의 팀별 한도 | 같음 | 같음 | [operator 샘플 kind 시험](../operators/deadline-priority/README.md#시험-결과-2026-12-30-kind-aws-비용-없음) |

## 정리

- **기본 기능으로 되는 것**: 팀별 쿼터, 빌려주기와 회수, 공정 분배, 우선순위 선점, gang, 토폴로지 배치. 세 스케줄러 모두 대부분 됩니다. 차이는 **선점과 장애를 Job 단위로 처리하느냐**(Kueue·KAI는 Job 단위, Volcano는 Pod 단위)에서 납니다.
- **alpha 기능으로 되는 것(Kueue)**: 최소 실행 시간 보장, 선점 빈도 제한, 선점 대상 규칙. 운영에 쓰려면 beta로 올라갈 때 API가 바뀌는 것(annotation → spec 필드)을 감안해야 합니다.
- **확장이 필요한 것**: 마감·사용량 기반 동적 우선순위, 예산, 승인. **Kueue는 Job label 하나를 바꾸는 operator로 됩니다**([샘플](../operators/deadline-priority/)). 대기열 정렬 함수 자체를 바꾸려면 Volcano와 KAI는 plugin을 넣어 스케줄러를 다시 빌드해야 하고, Kueue는 fork해야 합니다.
