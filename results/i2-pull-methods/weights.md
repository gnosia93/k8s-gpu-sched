## I2-17. 모델 weight 10 GiB를 S3에서 읽기 (2026-12-29 20:0x~20:36 UTC)

- 데이터: `s3://i2-weights-<account>/models/demo/model-0000{1..8}-of-00008.safetensors` (1.25 GiB × 8, `/dev/urandom`으로 만든 파일)
- 노드: m6i.xlarge(AZ 2a, 네트워크 최대 12.5 Gbps), gp3 80GB 기본값
- 읽기: 8개 파일을 동시에 `cat > /dev/null` ([scripts/i2-weights.sh](../../scripts/i2-weights.sh), [manifests/i2/weights.yaml](../../manifests/i2/weights.yaml))
- IAM: EKS Pod Identity (`kube-system/s3-csi-driver-sa`, `i2-weights/weights-reader`), 정책은 bucket `s3:ListBucket` + `s3:GetObject`

```
- aws s3 cp → 노드 디스크(gp3 125 MiB/s): read_s=68 11G	/w/demo
- Mountpoint for Amazon S3, 8개 파일 동시 읽기: read_s=9 10.0G	/w/demo
- Mountpoint for Amazon S3, 다시 읽기: read_s=10 10.0G	/w/demo
- FSx for Lustre SCRATCH_2 1.2 TiB(2.15), 첫 읽기(S3에서 가져옴): read_s=63 7.4G	/w/models/demo
- FSx for Lustre, 두 번째 읽기: read_s=18 10.0G	/w/models/demo
```

- FSx 첫 읽기의 `du` 값(7.4G)은 측정 직후 FSx에 올라온 양입니다. 두 번째 읽기 뒤에는 10.0G입니다.
- 처음 만든 FSx(`--file-system-type-version` 지정 안 함)는 Lustre 2.10이었고 AL2023(kernel 6.12) 노드에서 마운트되지 않았습니다.

```
LustreError: 156-2: The client profile 'xrpjrbev-client' could not be read from the MGS.  Does that filesystem exist?
LustreError: 25172:0:(super25.c:178:lustre_fill_super()) llite: Unable to mount <unknown>: rc = -22
```

  TCP 988 연결은 열려 있었습니다(`nc -z` 성공). 그 사이 FSx 보안 그룹에 자기 자신을 허용하는 규칙(988, 1018~1023)과 클러스터 보안 그룹에 FSx 보안 그룹을 허용하는 규칙도 더했지만 2.10에서는 계속 실패했습니다. 2.15로 다시 만들자 바로 마운트됐습니다. 보안 그룹 규칙은 그대로 둔 채 바꿨으므로, 2.15에서 규칙 없이도 되는지는 확인하지 않았습니다.
