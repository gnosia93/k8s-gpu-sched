# deadline-priority operator (샘플)

[← README](../../README.md) · [custom-scheduling.md](../../docs/custom-scheduling.md#3-방법-a-스케줄러를-고치지-않고-operator로)

Job에 **마감 시각**만 적으면, 마감이 가까워질수록 Kueue 우선순위를 올려 주는 operator입니다. [S11](../../docs/test-scenarios.md#s11)에서 쓴 쉘 스크립트([scripts/deadline-priority-controller.sh](../../scripts/deadline-priority-controller.sh))를 [controller-runtime](https://github.com/kubernetes-sigs/controller-runtime)(Go)으로 다시 만든 것입니다. 스케줄러(Kueue)는 고치지 않고, Kueue가 이미 이해하는 Job label `kueue.x-k8s.io/priority-class`만 바꿉니다.

> [!NOTE]
> **operator**: Kubernetes object를 watch하다가 원하는 상태와 다르면 API를 호출해 맞추는 프로그램(controller)입니다. 이 한 번의 비교와 수정을 **reconcile**이라고 합니다. **controller-runtime**은 Kubernetes SIG(Special Interest Group) API Machinery가 만든 Go 라이브러리로, watch·cache·work queue·leader election을 대신 해 줍니다. [Kubebuilder](https://book.kubebuilder.io/)와 Operator SDK가 이것을 씁니다.

```yaml
metadata:
  labels:
    kueue.x-k8s.io/queue-name: lq-team-a
    kueue.x-k8s.io/priority-class: normal
  annotations:
    example.com/deadline: "2027-01-02T15:00:00Z"   # 이것만 적는다
```

## 동작

| 마감까지 남은 시간 | 바꾸는 우선순위(기본값) | 다음 확인 |
|---|---|---|
| 72시간 초과 | 그대로 | 72시간 남는 시각 |
| 72시간 이하 | `normal` | 24시간 남는 시각 |
| 24시간 이하(마감이 지난 경우 포함) | `high` | 없음 |

- **올리기만 합니다.** WorkloadPriorityClass의 `value`를 비교해서 지금보다 높을 때만 바꿉니다. 모르는 우선순위 이름(예: 사용자가 직접 정한 `urgent`)이면 건드리지 않습니다.
- **polling하지 않습니다.** reconcile이 끝날 때 다음 단계 경계까지 남은 시간을 `RequeueAfter`로 돌려줍니다. 마감 5일 Job은 48시간 뒤에 한 번 다시 봅니다.
- 바꾸면 Job에 기록 annotation(`deadline-priority.example.com/raised-to`, `raised-at`)과 event(`PriorityRaised`)를 남깁니다.
- Kueue는 바뀐 우선순위로 대기 순서를 다시 정하고, 필요하면 낮은 우선순위 Job을 선점합니다([S11](../../docs/test-scenarios.md#s11)에서 확인한 동작).

## 운영에서 필요한 제한 (README의 세 가지 고려 사항)

| 고려 사항 | 이 샘플에서 | 설정 |
|---|---|---|
| watch하는 operator로 | controller-runtime manager, Job watch(마감 annotation이 있는 Job만), leader election, health probe, metric | [cmd/main.go](cmd/main.go) |
| 누가 마감을 적을 수 있는지 | ① namespace opt-in: label `deadline-priority.example.com/enabled=true`인 namespace만 처리<br>② [ValidatingAdmissionPolicy](config/validating-admission-policy.yaml): opt-in 안 된 namespace의 마감 annotation 거부, 형식 검사, 기록 annotation은 operator ServiceAccount만 쓸 수 있음<br>③ 팀(namespace)별 한도: `high`로 올린 진행 중 Job을 namespace마다 최대 N개(`--max-high-per-namespace`, 기본 2). 넘으면 올리지 않고 `NamespaceLimitReached` event를 남긴 뒤 1분마다 다시 봄 | `--require-namespace-label`, `--max-high-per-namespace` |
| 연달아 선점되지 않도록 | operator 밖, Kueue 설정으로: [PreemptionLimit](https://github.com/kubernetes-sigs/kueue/tree/main/keps/16925-preemption-limits)([S10b](../../docs/test-scenarios.md#s10b)), 최소 실행 시간 보장([S10a](../../docs/test-scenarios.md#s10a)). 둘 다 Kueue v0.21 alpha | [manifests/kueue-alpha/](../../manifests/kueue-alpha/) |

- 팀 한도를 셀 때는 cache가 아니라 API server에서 바로 읽고(`APIReader`), 자기 자신은 세지 않습니다. patch는 optimistic lock(`resourceVersion`)으로 해서, cache에 있는 Job이 오래된 것이면 conflict로 실패하고 다시 reconcile됩니다. 처음 kind 시험에서 cache만 썼을 때 방금 올린 Job을 자기 자신으로 세어 잘못된 `NamespaceLimitReached`가 나왔고, 그래서 이렇게 바꿨습니다.
- CEL(Common Expression Language)에는 현재 시각이 없어서, "마감을 너무 먼 미래로 적지 못하게" 같은 검사는 ValidatingAdmissionPolicy로 할 수 없습니다. 필요하면 operator나 validating webhook에서 합니다.

## 구조

| 파일 | 내용 |
|---|---|
| [cmd/main.go](cmd/main.go) | flag, manager(metric `:8080`, probe `:8081`, leader election) |
| [internal/controller/policy.go](internal/controller/policy.go) | 남은 시간 → 우선순위, 다음 확인 시각(순수 함수) |
| [internal/controller/job_controller.go](internal/controller/job_controller.go) | Reconcile |
| [internal/controller/job_controller_test.go](internal/controller/job_controller_test.go) | 단위 테스트(controller-runtime fake client, 시각 고정) |
| [config/rbac.yaml](config/rbac.yaml) | Job get/list/watch/patch, Namespace·WorkloadPriorityClass 읽기, event, lease |
| [config/deployment.yaml](config/deployment.yaml) | Deployment(non-root, read-only root filesystem) |
| [config/validating-admission-policy.yaml](config/validating-admission-policy.yaml) | 마감 annotation 제한 |
| [config/samples/](config/samples/) | kind용 Kueue 구성(CPU 쿼터), 예시 Job |
| [test/e2e-kind.sh](test/e2e-kind.sh) | kind e2e(end-to-end) 시험 |

Kueue Go module에 의존하지 않으려고 WorkloadPriorityClass는 unstructured(`kueue.x-k8s.io/v1beta2`)로 읽습니다. 의존성: controller-runtime v0.25.3, k8s.io/* v0.37.0, Go 1.27.

## 빌드와 배포

```bash
cd operators/deadline-priority
go test ./...                                   # 단위 테스트
docker build -t <registry>/deadline-priority:v0.1.0 .
docker push <registry>/deadline-priority:v0.1.0
# config/deployment.yaml의 image를 바꾼 뒤
kubectl apply -f config/rbac.yaml -f config/validating-admission-policy.yaml -f config/deployment.yaml
kubectl label namespace team-a deadline-priority.example.com/enabled=true
```

flag: `--high-within`(기본 24h), `--normal-within`(72h), `--high-class`(high), `--normal-class`(normal), `--require-namespace-label`(true), `--max-high-per-namespace`(2), `--leader-elect`.

## 시험 결과 (2026-12-30, kind, AWS 비용 없음)

`./test/e2e-kind.sh`: kind(Kubernetes v1.37.0) + Kueue v0.21.2 + 이 operator. GPU 대신 CPU 쿼터 2(Job 하나 1 CPU)를 썼습니다. 로그: [results/operator/e2e-kind.txt](../../results/operator/e2e-kind.txt)

| 확인 | 결과 |
|---|---|
| normal Job 2개로 쿼터를 채운 뒤 마감 5분 Job 제출 | `normal` → `high`(event "마감까지 4m59s 남아 …"), normal Job 하나가 `Preempted`, 마감 5분 Job Admitted ✅ |
| 마감 5일 Job | `normal` 그대로 ✅ |
| 팀 한도 2: 마감이 급한 Job 2개 더 제출 | 첫 번째만 `high`, 두 번째는 `normal`으로 남고 `NamespaceLimitReached` ✅ |
| opt-in 안 된 namespace에 마감 annotation | ValidatingAdmissionPolicy가 거부 ✅ |
| 형식 오류(`2027-01-02 15:00`) | 거부 ✅ |
| 사용자가 `deadline-priority.example.com/raised-to`를 직접 넣음 | 거부 ✅ |

10개 확인 모두 통과했습니다. EKS나 GPU 노드에서는 돌려 보지 않았습니다. 동작은 Job label과 Kueue에만 의존하므로 같다고 보지만, 확인한 것은 kind 결과입니다.

## 범위 밖

- 이 샘플은 Kueue용입니다. Volcano(PodGroup `priorityClassName` 변경, [V11](../../docs/test-scenarios.md#v11))와 KAI(Pending Job 다시 만들기, [K11](../../docs/test-scenarios.md#k11))는 쉘 스크립트의 `BACKEND=volcano|kai`에만 있습니다.
- 우선순위를 내리지 않습니다. 마감이 바뀌어 멀어져도 그대로입니다.
- batch/v1 Job만 봅니다. JobSet, PyTorchJob 같은 다른 workload는 `For(...)`의 type을 바꿔야 합니다.
