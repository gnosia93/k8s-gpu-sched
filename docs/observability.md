# GPU 관측성

[← README](../README.md)

## 2. 관측성 (Observability)

GPU(Graphics Processing Unit) 클러스터에서는 스케줄링과 별도로 GPU 사용률, 유휴 GPU, 작업별 GPU 메모리 사용량을 관측해야 합니다.

| 방법 | 내용 | 출처 |
|---|---|---|
| NVIDIA DCGM(NVIDIA Data Center GPU Manager) Exporter | GPU 사용률, 메모리, 온도 등을 Prometheus 메트릭으로 노출. [GPU Operator](https://docs.nvidia.com/datacenter/cloud-native/gpu-operator/latest/index.html)에 포함 | https://github.com/NVIDIA/dcgm-exporter |
| Parca Agent | eBPF(extended Berkeley Packet Filter) 기반 연속 프로파일러. CPU(Central Processing Unit)뿐 아니라 GPU 프로파일(커널 실행 시간, CUDA(Compute Unified Device Architecture) blocking 시간)도 지원 | https://github.com/parca-dev/parca-agent |
| AKS(Azure Kubernetes Service) GPU profiling (Preview) | Inspektor Gadget(eBPF) + NVML(NVIDIA Management Library) + Pyroscope로 CUDA 메모리 할당 추적 | https://learn.microsoft.com/en-us/azure/aks/gpu-profiling |

> [!NOTE]
> **eBPF**: 커널을 고치지 않고 커널 안에서 작은 프로그램을 안전하게 실행하는 Linux 기술입니다. 이름은 패킷 필터(Berkeley Packet Filter)에서 왔지만, 지금은 네트워크뿐 아니라 CPU 스케줄러, 시스템 콜, 커널 함수(kprobe), 사용자 프로그램 함수(uprobe), CPU 타이머(perf event)에도 붙일 수 있는 범용 장치입니다. 애플리케이션을 고치지 않고 관측할 수 있어서 프로파일링과 모니터링에 많이 씁니다.

> [!NOTE]
> **eBPF로 CPU와 GPU를 관측하는 방법**
> - **참고**: 가장 널리 알려진 eBPF 도구는 Cilium(CNI(Container Network Interface), NetworkPolicy)과 Hubble(네트워크 관측)입니다. 이 도구들은 eBPF를 **네트워크 hook**에 붙인 것이고, 같은 기술을 다른 hook에 붙이면 보안(Tetragon, Falco), CPU 프로파일링(Parca, Pyroscope), 애플리케이션 추적(Pixie, Inspektor Gadget)이 됩니다.
> - **CPU**: perf event로 1초에 수십~수백 번 실행 중인 함수의 stack trace를 모아 flame graph를 만듭니다(Parca, Pyroscope). `sched_switch` tracepoint로 CPU 대기 시간도 잽니다.
> - **GPU**: eBPF는 CPU 쪽 커널에서 돌기 때문에 **GPU 칩 내부는 직접 보지 못합니다.** 대신 uprobe를 CUDA 라이브러리(`cudaLaunchKernel`, `cudaMalloc`, `cudaMemcpy` 등)에 붙여서 **어떤 프로세스가 GPU를 어떻게 부르고 얼마나 기다리는지** 추적합니다. GPU 사용률, 메모리, 온도 같은 지표는 eBPF가 아니라 **NVML/DCGM**에서 가져옵니다. 보통 이 둘을 Pod/프로세스 단위로 합쳐서 보여 줍니다(예: AKS GPU profiling = Inspektor Gadget(eBPF) + NVML).

> [!WARNING]
> **토스 eBPF 기반 CPU/GPU 관측 사례**: 내부 메모로 전달받은 내용이지만 **공개 출처를 확인하지 못했습니다.** toss.tech, SLASH, KubeCon 발표에서 해당 내용을 찾지 못했습니다. 공개 자료로 확인된 것은 [toss/kubectl-flame](https://github.com/toss/kubectl-flame)(yahoo/kubectl-flame 포크, Go 프로파일링에 eBPF 사용, GPU 기능 없음)뿐입니다. 출처를 확인하기 전에는 외부 자료에 인용하지 않는 것이 좋습니다.
