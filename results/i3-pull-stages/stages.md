## I3. 이미지 pull 단계별 시간

- 날짜: 2026-12-30
- 인스턴스: m6i.xlarge 4대(vCPU 4, 16GiB), AL2023(ami-0446e16b084f51877), AZ 2c, public subnet(internet gateway 경유)
- 디스크: gp3 80GB. base = 3000 IOPS / 125 MiB/s(기본값), hi = 16000 IOPS / 1000 MiB/s
- containerd 2.3.7(AL2023 dnf 패키지), `ctr -n bench`, unpigz 없음
- 이미지: private ECR로 복사한 `pytorch-training:2.5.1-gpu-py311-cu124-ubuntu22.04-ec2`(layer 43개, 압축 10.21GB, 압축 해제 20.01GB)
- 스크립트: [scripts/i3-pull-stages.sh](../../scripts/i3-pull-stages.sh), SSM Run Command로 4대에 동시에 보냄
- full과 staged는 서로 다른 인스턴스(디스크 조건은 같음)에서 동시에 잼

| 단계 | base(125 MiB/s) | hi(1000 MiB/s) |
|---|---|---|
| 1. 네트워크만(blob → /dev/null, 동시 3개) | 62.7s | 62.0s |
| 2. 다운로드 + content store에 저장(`ctr content fetch`) | 77.6s | 66.6s |
| 3. unpack(압축 해제 + snapshot에 쓰기, content는 이미 있음) | 210.5s | 171.9s |
| 4. 압축 해제만(`gzip -dc`, layer 차례로, CPU 1개) | 132.1s | 132.5s |
| 5. 디스크 쓰기만(`dd` 19,085 MiB, `oflag=direct`) | 151.6s | 62.7s |
| 2 + 3 | 288.1s | 238.5s |
| full(`ctr images pull` 한 번) | 280.9s | 231.4s |

### 원본 출력
```text
===== base-full
Success ## full / m6i.xlarge / 2.3.7+unknown / unpigz: 없음 / 04:35:49 UTC
nvme0n1  80G
full_pull_s=280.9
snapshot_disk=19G content_disk=9.6G

===== base-staged
Success ## staged / m6i.xlarge / 2.3.7+unknown / unpigz: 없음 / 04:35:49 UTC
nvme0n1  80G
layers=43 compressed_GB=10.21
1_network_only_s=62.7
2_fetch_to_content_store_s=77.6
3_unpack_s=210.5
snapshot_disk=19G
4_gunzip_only_s=132.1 uncompressed_GB=20.01
5_dd_write_s=151.6 MB=19085

===== hi-full
Success ## full / m6i.xlarge / 2.3.7+unknown / unpigz: 없음 / 04:35:50 UTC
nvme0n1  80G
full_pull_s=231.4
snapshot_disk=19G content_disk=9.6G

===== hi-staged
Success ## staged / m6i.xlarge / 2.3.7+unknown / unpigz: 없음 / 04:35:50 UTC
nvme0n1  80G
layers=43 compressed_GB=10.21
1_network_only_s=62.0
2_fetch_to_content_store_s=66.6
3_unpack_s=171.9
snapshot_disk=19G
4_gunzip_only_s=132.5 uncompressed_GB=20.01
5_dd_write_s=62.7 MB=19085

```
