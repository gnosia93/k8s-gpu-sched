# 선점 정책 지원 현황과 Kueue 확장

[← README](../README.md)


### 기본 기능으로 안 되거나 제한적인 선점 관련 정책

| # | 정책 | [Kueue](https://kueue.sigs.k8s.io/docs/overview/) v0.21.2 | [Volcano](https://volcano.sh/en/docs/) v1.16.1 | [KAI Scheduler](https://github.com/kai-scheduler/KAI-Scheduler) v0.22.0 |
|---|---|---|---|---|
| 1 | 최소 실행 시간 보장 ("시작 후 30분은 선점 금지") | ✅ alpha `PreemptionConfig` `timeConstraints.execution.minSeconds` ([S10a](test-scenarios.md#s10a)) | 확인 못 함 | ✅ Queue [`preemptMinRuntime`](https://github.com/kai-scheduler/KAI-Scheduler/tree/main/docs/queues), `reclaimMinRuntime` |
| 2 | 선점 유예 (checkpoint 저장 시간 주기) | ⚠️ `terminationGracePeriodSeconds`로 SIGTERM 후 대기만 | ⚠️ 같음 | ⚠️ 같음. `kai.scheduler/preemption-delay`는 선점하는 쪽(Pending Job)이 evict를 일으키기 전에 기다리는 시간이라 checkpoint 유예가 아님([kai-architecture.md](kai-architecture.md#8-확장-지점)) |
| 3 | 선점 빈도 제한 ("10분에 5회까지") | ✅ alpha `PreemptionLimit` (`limit`, `windowSeconds`) ([S10b](test-scenarios.md#s10b)) | ❌ | 확인 못 함 |
| 4 | 선점 대상 선택 규칙 커스터마이즈 | ✅ alpha `PreemptionConfig` (scope, priority, PriorityClass, label selector, 숫자 label, 실행 시간, 생성 후 경과 시간) | ❌ 플러그인 개발 필요 | ❌ |
| 5 | 데드라인/SLA 기반 선점 | ⚠️ alpha `timeConstraints.sinceCreation`(오래된 Workload 보호)으로 일부. 데드라인 자체는 controller가 label을 바꿔서([S9](test-scenarios.md#s9)) | ❌ | ❌ |
| 6 | 사용량 기반 동적 우선순위 | ⚠️ Admission [Fair Sharing](https://kueue.sigs.k8s.io/docs/concepts/fair_sharing/)은 순서만 바꿈. controller가 priority label을 바꾸면 선점에도 반영([S9](test-scenarios.md#s9) ✅) | ⚠️ proportion/DRF로 일부 | ⚠️ fairness로 일부 |
| 7 | Kueue 밖 Pod가 gang을 깨는 것 차단 | ❌ Kueue만으로는 불가([S7](test-scenarios.md#s7)). [ValidatingAdmissionPolicy](https://kubernetes.io/docs/reference/access-authn-authz/validating-admission-policy/)로 해결([S7b](test-scenarios.md#s7b) ✅) | 자체 스케줄러라 해당 없음 | 자체 스케줄러라 해당 없음 |
| 8 | 일부 Pod만 선점 (Job을 줄여서 계속 실행) | 🧪 `ElasticJobsViaWorkloadSlices` 확인 필요 | 확인 못 함 | 확인 못 함 |

> [!NOTE]
> **[S10](test-scenarios.md#s10)에서 확인한 alpha 사용 조건 (Kueue v0.21.2)**
> - helm `enableAlphaAPIs=true`(CRD(CustomResourceDefinition) 설치) + feature gate `ConfigurablePreemptions`, `ConfigurablePreemptionLimits`
> - [ClusterQueue](https://kueue.sigs.k8s.io/docs/concepts/cluster_queue/)에 annotation `kueue.x-k8s.io/preemption-config-name: <이름>` (alpha에서는 spec 필드가 아니라 annotation)
> - [PreemptionConfig](https://github.com/kubernetes-sigs/kueue/tree/main/keps/13396-configurable-preemptions) 후보는 `spec.preemption`(classical) 후보 **뒤에 추가**됩니다. 규칙만으로 보호하려면 `withinClusterQueue: Never`처럼 classical 선점을 꺼야 합니다. 그렇지 않으면 classical 선점이 보호 대상을 먼저 고를 수 있습니다.
> - [PreemptionLimit](https://github.com/kubernetes-sigs/kueue/tree/main/keps/16925-preemption-limits)은 PreemptionConfig로 생긴 선점만 셉니다. classical 선점은 제한하지 않습니다.
> - alpha라서 beta에서 spec 필드로 바뀌고 annotation은 없어질 예정입니다(KEP-13396).

### Kueue 위에 확장으로 개발할 수 있는가

Kueue에는 kube-scheduler 같은 plugin 인터페이스가 없어서 **선점 알고리즘 자체를 바꾸려면 fork**해야 합니다. 다만 아래 확장 지점을 쓰면 **Kueue 바깥의 작은 controller**로 대부분의 정책을 만들 수 있습니다.

| 확장 지점 | 동작 | 만들 수 있는 정책 |
|---|---|---|
| Job의 `kueue.x-k8s.io/priority-class` label 변경 | label은 바꿀 수 있고(mutable), 바꾸면 Kueue가 Workload 우선순위를 갱신함. Admitted Job에서도 반영됨 | 데드라인이 다가오면 우선순위 올리기(5), 사용량 많은 팀 내리기(6) — [S9](test-scenarios.md#s9)에서 확인 |
| Workload 숫자 label + `PreemptionConfig` (alpha) | controller가 붙인 숫자 label을 비교해서 선점 후보 결정 | checkpoint 기반 대상 선택(4), 작은 Workload만 선점(단편화 방지) |
| `PreemptionConfig` `timeConstraints` (alpha) | 실행 시간, 생성 후 경과 시간으로 후보 제한 | 최소 실행 시간 보장(1) — [S10a](test-scenarios.md#s10a) ✅ |
| `PreemptionLimit` (alpha) | 시간 창당 선점 횟수 제한 | 선점 빈도 제한(3) — [S10b](test-scenarios.md#s10b) ✅ |
| AdmissionCheck + 커스텀 controller | admission 전에 외부 controller가 Ready/Retry 판단(ProvisioningRequest, [MultiKueue](https://kueue.sigs.k8s.io/docs/concepts/multikueue/)가 이 API(Application Programming Interface)로 구현됨) | 예산, 승인, 데드라인 충족 가능성, 외부 용량 확인 |
| Workload `spec.active: false` | 외부에서 Workload 비활성화(evict, 재admission 금지) | 최대 실행 시간, 예산 초과 시 중단 |
| ValidatingAdmissionPolicy (Kubernetes) | Kueue를 거치지 않은 GPU(Graphics Processing Unit) Pod 생성 차단 | 스케줄러 밖 경합 예방(7) — [S7b](test-scenarios.md#s7b) |
| jobframework / `externalFrameworks` | 자체 CRD를 Kueue Job으로 연동 | 사내 학습 플랫폼 CRD 연동 |

> [!TIP]
> **"시작 후 30분은 선점 금지"를 Kueue에서 만들기 ([S10a](test-scenarios.md#s10a)에서 120초로 확인)**
> ```yaml
> apiVersion: kueue.x-k8s.io/v1alpha1
> kind: PreemptionConfig
> metadata: {name: min-exec-30m}
> spec:
>   rules:
>   - name: preempt-only-after-min-exec-time
>     activationPolicy: {trigger: InsufficientQuota}
>     candidateSelectors:
>     - scope: WithinClusterQueue
>       priority: {mode: Base, comparison: LessThan}
>       timeConstraints: {execution: {minSeconds: 1800}}
> ```
> ClusterQueue에 annotation `kueue.x-k8s.io/preemption-config-name: min-exec-30m`을 붙이고 `spec.preemption.withinClusterQueue: Never`로 둡니다. 별도 controller가 필요 없습니다.
