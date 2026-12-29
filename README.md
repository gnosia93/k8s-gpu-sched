# k8s-gpu-scheduling

대규모 GPU 클러스터에서 **어떤 스케줄러(또는 조합)를 써야 하는가**를 Amazon EKS에서 직접 테스트해 정리한 저장소입니다. 비교 대상은 Kueue, Volcano, KAI Scheduler, Kueue + Volcano 조합입니다.

> [!NOTE]
> 표시: ✅ 테스트로 확인 · ⚠️ 동작하지만 한계 있음 · ❌ 안 됨 · 🧪 테스트 예정 또는 alpha · ➖ 기능은 있으나 미검증.
> 괄호 안은 테스트 ID입니다(S = Kueue, V = Volcano, K = KAI, KV = Kueue + Volcano, G = 실제 GPU, L = KWOK 대규모). 상세는 [docs/test-results.md](docs/test-results.md)에 있습니다.
> 버전: Kueue v0.21.2, Volcano v1.16.1, KAI Scheduler v0.22.0, EKS 1.35 (2026-12-29 기준 stable 최신).

## 1. 유스케이스별 추천

| # | 유스케이스 | 추천 | 대안 | 근거와 주의점 |
|---|---|---|---|---|
| 1 | **여러 팀이 GPU 풀을 나눠 쓰는 학습 클러스터**. 팀별 보장량, 남는 GPU 빌려주기, 회수, 우선순위 | **Kueue** | KAI | Kueue는 쿼터(S1), 우선순위 선점(S2), 빌려주기와 회수(S3), Fair Sharing(S4), 실행 중 우선순위 변경(S9)이 모두 설정만으로 동작합니다. KAI도 K0, K2~K4로 같은 결과를 냈습니다. Volcano는 공정 분배에서 남는 GPU가 한 팀에 몰렸습니다(V4 ⚠️). |
| 2 | **대규모 분산 학습** (Pod 여러 개가 동시에 떠야 하는 gang, rack/block 토폴로지) | **Kueue + TAS** | KAI, Kueue + Volcano | 기본 kube-scheduler는 deadlock이 났습니다(Phase 0, 5회 중 2회). Kueue는 Job 단위 admission으로 deadlock을 없앴습니다(S5a). TAS가 실제 노드 용량을 보고 노드가 모자라면 admission을 거부했고(S5b), rack/block 배치를 지켰습니다(S6, S6b). **조건이 있습니다.** Kueue를 거치지 않는 GPU Pod를 ValidatingAdmissionPolicy로 막아야 합니다(S7 ❌ → S7b ✅). |
| 3 | **GPU 노드 장애 시 gang 재스케줄링** | **Kueue + TAS** | 🧪 | Kueue는 노드가 빠지자 30초 안에 Workload 전체를 evict했습니다. 노드가 모자란 동안 재admission을 보류했고, 노드가 복구되자 다시 실행했습니다(S8). Volcano와 KAI는 N1에서 비교합니다. |
| 4 | **GPU fragmentation 방지** | 🧪 | | Kueue TAS(BestFit 배치), Volcano `binpack`, KAI bin-packing과 consolidation을 F1에서 같은 부하로 비교합니다. |
| 5 | **학습, 추론, 개발이 섞인 클러스터**. GPU 나눠 쓰기, 선점 보호 | **KAI** | Kueue + MIG | KAI만 GPU를 소수 단위로 나눠 할당했습니다(`gpu-fraction`, G3). 선점 불가 PriorityClass(100 이상)와 최소 실행 시간(`preemptMinRuntime`)도 기본 기능입니다. Kueue는 MIG 프로파일을 쿼터로 관리합니다(G4 🧪). Kueue도 alpha 기능으로 최소 실행 시간 보장과 선점 빈도 제한이 동작했습니다(S10a, S10b ✅). 다만 alpha라서 beta에서 API가 바뀔 예정입니다. |
| 6 | **이미 Volcano로 배치 작업**(Spark, MPI 등)을 운영 중 | Volcano 유지 또는 **Kueue + Volcano** 🧪 | | Volcano 단독은 Pod 단위 gang이 확실합니다(V0, V5). 다만 선점이 Pod 단위라 `backoffLimit`이 작으면 Job이 깨졌습니다(V2 ⚠️). 큐 정책을 Kueue에 맡기는 조합은 KV1~KV4에서 확인합니다. |
| 7 | **여러 클러스터나 온프레미스 GPU를 하나의 큐로 통합** | Kueue MultiKueue ➖ | | 이 저장소에서는 테스트하지 않았습니다. Volcano와 KAI에는 같은 기능이 없습니다. |
| 8 | **운영을 단순하게**. 표준 kube-scheduler 유지 | **Kueue** | | Kueue는 kube-scheduler를 바꾸지 않는 Kubernetes SIG 프로젝트입니다. Volcano와 KAI는 스케줄러를 교체합니다. |

## 2. 기능별 비교

| 필요 기능 | Kueue + TAS (+ VAP) | Kueue + Volcano | Volcano 단독 | KAI 단독 |
|---|---|---|---|---|
| gang (all-or-nothing) | ✅ Job 단위 (S5a, S5b) | 🧪 Pod 단위 (KV1, KV2) | ✅ Pod 단위 (V0, V5) | ✅ Pod 단위 (K5) |
| 다른 Pod와 경합할 때 gang 유지 | ❌ → VAP로 ✅ (S7, S7b) | 🧪 (KV2) | ➖ | ➖ |
| 팀별 쿼터 | ✅ (S1) | Kueue가 담당 | ✅ (V0) | ✅ (K0) |
| 우선순위 선점 | ✅ Job 단위 (S2) | 🧪 (KV3) | ⚠️ Pod 단위 evict (V2) | ✅ gang 단위 (K2) |
| 빌려주기와 회수 | ✅ (S3) | Kueue가 담당 | ✅ (V3) | ✅ (K3) |
| 남는 GPU 공정 분배 | ✅ (S4) | Kueue가 담당 | ⚠️ 한 팀에 몰림 (V4) | ✅ (K4) |
| 실행 중 우선순위 변경 | ✅ label 변경 (S9) | Kueue가 담당 | ➖ | ❌ |
| 최소 실행 시간 보장, 선점 빈도 제한 | ✅ 둘 다 alpha (S10a, S10b) | Kueue가 담당 (alpha) | ❌ | ✅ 최소 실행 시간만 (➖ 미검증) |
| 토폴로지 (rack/block) | ✅ (S6, S6b) | 🧪 (KV4) | ➖ HyperNode | ➖ |
| 노드 장애 후 재스케줄링 | ✅ (S8) | 🧪 | 🧪 (N1) | 🧪 (N1) |
| fragmentation 방지 | 🧪 (F1) | 🧪 | 🧪 (F1) | 🧪 (F1) |
| GPU 나눠 쓰기 | ⚠️ MIG 쿼터만 (G4 🧪) | ⚠️ | ⚠️ | ✅ fraction (G3) |
| 대규모 처리량 (노드 192대, GPU 1,536장) | 🧪 (L1, L2, L4) | | 🧪 (L5) | 🧪 (L5) |

## 3. 현재까지의 결론 (2026-12-29)

- **팀 간 쿼터, 우선순위, 빌려주기와 회수가 핵심이면 Kueue가 답입니다.** 다만 GPU flavor에 TAS를 켜야 합니다. Kueue를 거치지 않는 GPU Pod도 ValidatingAdmissionPolicy로 막아야 합니다. 이 조건에서 gang, 토폴로지, 노드 장애 대응까지 모두 확인했습니다.
- **Kueue + Volcano 조합의 이점은 생각보다 작을 수 있습니다.** Kueue + TAS가 Phase 0의 deadlock과 노드 부족 문제를 이미 admission 단계에서 막았기 때문입니다. 남는 이점은 "모든 Pod가 동시에 bind되어야 하는" 작업입니다. 대신 스케줄러가 두 개가 되는 운영 부담이 생깁니다. KV1~KV4 결과로 확정합니다.
- **KAI는 GPU 나눠 쓰기나 선점 보호가 필요할 때 가장 유력합니다.** 쿼터, 공정 분배, gang은 Kueue와 같은 수준이었습니다. 토폴로지, 노드 장애, 대규모 처리량은 아직 확인하지 않았습니다.
- **Volcano 단독**은 Pod 단위 gang은 확실합니다. 하지만 선점이 Pod 단위로 일어나고 공정 분배가 한 팀에 몰려서, 팀 간 정책이 중요한 클러스터에서는 상대적으로 불리했습니다.

### 남은 검증

| ID | 내용 | 상태 |
|---|---|---|
| KV1~KV4 | Kueue admission + Volcano Pod 단위 gang 조합 | 진행 중 |
| N1 | Volcano, KAI의 노드 장애 대응 (S8과 같은 절차) | 진행 중 |
| F1 | fragmentation: 1/2/4 GPU Job 24개(48 GPU)로 채운 뒤 남은 16 GPU에 8 GPU Job 2개가 들어가는지 (Kueue TAS / Kueue TAS 없음 / Volcano / KAI) | 진행 중 |
| L1~L5 | KWOK 가짜 노드 192대에서 처리량, 대량 선점, 대규모 TAS, 스케줄러 비교 | 예정 |
| G4 | A100 MIG (p4d 용량 부족으로 보류, 마지막에 재시도) | 보류 |

## 4. 문서 구성

| 문서 | 내용 |
|---|---|
| [docs/concepts.md](docs/concepts.md) | gang scheduling, Kueue/TAS 개념, Kueue의 한계, Kueue vs KAI 기능 점검표, 대안 스케줄러 |
| [docs/test-results.md](docs/test-results.md) | 테스트 환경과 Phase별 결과표 (Phase 0~4) |
| [docs/preemption-and-extension.md](docs/preemption-and-extension.md) | 기본 기능으로 안 되는 선점 정책, Kueue 확장 API로 만드는 방법 |
| [docs/cases-and-references.md](docs/cases-and-references.md) | LG U+ 사례, 솔루션별 도입 회사와 규모 |
| [docs/observability.md](docs/observability.md) | DCGM, eBPF 기반 GPU 관측 |
| [docs/glossary.md](docs/glossary.md) | 용어 설명 |
| [docs/test-plan.md](docs/test-plan.md) | 테스트 계획, 클러스터 구성, 비용 |
| [manifests/](manifests/), [scripts/](scripts/), [results/](results/) | 매니페스트, 실행 스크립트, 원본 로그 |
