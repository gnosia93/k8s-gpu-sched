# 선점 정책 지원 현황과 Kueue 확장

[← README](../README.md)


### 기본 기능으로 안 되거나 제한적인 선점 관련 정책

| # | 정책 | Kueue v0.21.2 | Volcano v1.16.1 | KAI Scheduler v0.22.0 |
|---|---|---|---|---|
| 1 | 최소 실행 시간 보장 ("시작 후 30분은 선점 금지") | ❌ ClusterQueue preemption 필드에 없음 | 확인 못 함 | ✅ Queue `preemptMinRuntime`, `reclaimMinRuntime` |
| 2 | 선점 유예 (checkpoint 저장 시간 주기) | ⚠️ `terminationGracePeriodSeconds`로 SIGTERM 후 대기만 | ⚠️ 같음 | ✅ PodGroup `preemptionDelay` |
| 3 | 선점 빈도 제한 ("10분에 5회까지") | 🧪 alpha `PreemptionLimit` (`limit`, `windowSeconds`) | ❌ | 확인 못 함 |
| 4 | 선점 대상 선택 규칙 커스터마이즈 | 🧪 alpha `PreemptionConfig` (label selector, Workload 숫자 label 비교) | ❌ 플러그인 개발 필요 | ❌ |
| 5 | 데드라인/SLA 기반 선점 | ❌ | ❌ | ❌ |
| 6 | 사용량 기반 동적 우선순위 | ⚠️ Admission Fair Sharing은 순서만 바꿈 | ⚠️ proportion/DRF로 일부 | ⚠️ fairness로 일부 |
| 7 | 스케줄러 밖 Pod 단위 선점이 gang을 깨는 것 차단 | ❌ 제어 불가 (S7에서 경합 확인) | 자체 스케줄러라 해당 없음 | 자체 스케줄러라 해당 없음 |
| 8 | 일부 Pod만 선점 (Job을 줄여서 계속 실행) | 🧪 `ElasticJobsViaWorkloadSlices` 확인 필요 | 확인 못 함 | 확인 못 함 |

> [!NOTE]
> 🧪는 Kueue 0.21.2 CRD에서 확인한 **alpha API**입니다(feature gate `ConfigurablePreemptions`, `ConfigurablePreemptionLimits`, 기본 꺼짐). 동작은 S10에서 확인하고, alpha라서 이후 버전에서 바뀔 수 있습니다.

### Kueue 위에 확장으로 개발할 수 있는가

Kueue에는 kube-scheduler 같은 plugin 인터페이스가 없어서 **선점 알고리즘 자체를 바꾸려면 fork**해야 합니다. 다만 아래 확장 지점을 쓰면 **Kueue 바깥의 작은 controller**로 대부분의 정책을 만들 수 있습니다.

| 확장 지점 | 동작 | 만들 수 있는 정책 |
|---|---|---|
| Job의 `kueue.x-k8s.io/priority-class` label 변경 | Workload 우선순위가 갱신됨(`JobsWatchWorkloadPriorityClasses` 기본 켜짐) | 데드라인이 다가오면 우선순위 올리기(5), 사용량 많은 팀 내리기(6) — S9에서 확인 |
| Workload 숫자 label + `PreemptionConfig` (alpha) | controller가 붙인 숫자 label을 비교해서 선점 후보 결정 | 최소 실행 시간 보장(1), checkpoint 기반 대상 선택(4) — S10에서 확인 |
| `PreemptionLimit` (alpha) | 시간 창당 선점 횟수 제한 | 선점 빈도 제한(3) |
| AdmissionCheck + 커스텀 controller | admission 전에 외부 controller가 Ready/Retry 판단(ProvisioningRequest, MultiKueue가 이 API로 구현됨) | 예산, 승인, 데드라인 충족 가능성, 외부 용량 확인 |
| Workload `spec.active: false` | 외부에서 Workload 비활성화(evict, 재admission 금지) | 최대 실행 시간, 예산 초과 시 중단 |
| ValidatingAdmissionPolicy (Kubernetes) | Kueue를 거치지 않은 GPU Pod 생성 차단 | 스케줄러 밖 경합 예방(7) — S7b |
| jobframework / `externalFrameworks` | 자체 CRD를 Kueue Job으로 연동 | 사내 학습 플랫폼 CRD 연동 |

> [!TIP]
> **예: "시작 후 30분 선점 금지"를 Kueue에서 만들기**
> 1. controller가 Admitted Workload를 watch하다가 숫자 label `example.com/protected=1`을 붙이고, admit 30분 뒤 0으로 바꿉니다.
> 2. `PreemptionConfig` rule에서 `protected` 값을 비교해 보호 중인 Workload를 후보에서 뺍니다.
>
> PreemptionConfig가 기본 후보를 **제외**할 수 있는지, 후보를 **추가**만 하는지는 CRD 설명만으로는 분명하지 않습니다(`activationPolicy.trigger`의 `InsufficientQuota`는 추가 쪽으로 읽힘). S10에서 확인합니다.
