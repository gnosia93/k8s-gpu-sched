#!/usr/bin/env bash
# I3: 이미지 pull을 단계별로 나눠 잰다 (EC2 인스턴스에서 root로 실행, SSM Run Command로 보냄)
#
#   full  : ctr images pull 한 번에 (다운로드 + 압축 해제 + 디스크 쓰기, 비교 기준)
#   staged: 같은 일을 단계별로 나눠서
#     1. 네트워크만      : layer blob을 registry에서 받아 /dev/null로 (동시 3개 = containerd 기본 max_concurrent_downloads)
#     2. 다운로드 + 저장 : ctr content fetch (압축된 blob을 content store에 씀)
#     3. unpack          : ctr images pull (content가 이미 있으므로 압축 해제 + snapshot(overlayfs)에 파일 쓰기만)
#     4. 압축 해제만     : content store의 layer blob을 gzip -dc > /dev/null (CPU만, layer를 차례로)
#     5. 디스크 쓰기만   : 압축을 푼 크기만큼 dd로 디스크에 직접 씀(oflag=direct)
#
# 사용법: IMG=<이미지> ./i3-pull-stages.sh <full|staged>
set -uo pipefail
MODE=$1; R=ap-northeast-2; NS=bench
IMG=${IMG:?IMG 필요}
REG=${IMG%%/*}; REPO_TAG=${IMG#*/}; REPO=${REPO_TAG%:*}; TAG=${REPO_TAG##*:}
now() { date +%s.%N; }
el() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.1f", b-a}'; }

if ! command -v ctr >/dev/null; then dnf install -y -q containerd jq >/dev/null; fi
command -v jq >/dev/null || dnf install -y -q jq >/dev/null
systemctl enable --now containerd >/dev/null 2>&1; sleep 2
TOKEN=$(aws ecr get-login-password --region $R)
TYPE=$(TOK=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60"); curl -s -H "X-aws-ec2-metadata-token: $TOK" http://169.254.169.254/latest/meta-data/instance-type)
echo "## $MODE / $TYPE / $(containerd --version | awk '{print $3}') / unpigz: $(command -v unpigz || echo 없음) / $(date -u +%T) UTC"
lsblk -dno NAME,SIZE | grep -v loop | paste -sd' '

if [[ $MODE == full ]]; then
  t=$(now); ctr -n $NS images pull --user "AWS:$TOKEN" "$IMG" >/dev/null; echo "full_pull_s=$(el $t)"
  echo "snapshot_disk=$(du -sh /var/lib/containerd/io.containerd.snapshotter.v1.overlayfs | cut -f1) content_disk=$(du -sh /var/lib/containerd/io.containerd.content.v1.content | cut -f1)"
  exit 0
fi

# layer 목록(manifest에서)
AUTH="Authorization: Basic $(printf 'AWS:%s' "$TOKEN" | base64 -w0)"
ACC='Accept: application/vnd.docker.distribution.manifest.v2+json, application/vnd.oci.image.manifest.v1+json'
curl -s -H "$AUTH" -H "$ACC" "https://$REG/v2/$REPO/manifests/$TAG" > /tmp/manifest.json
jq -r '.layers[] | "\(.digest) \(.size)"' /tmp/manifest.json > /tmp/layers.txt
N=$(wc -l < /tmp/layers.txt); C=$(awk '{s+=$2} END{printf "%.2f", s/1e9}' /tmp/layers.txt)
echo "layers=$N compressed_GB=$C"

# 1. 네트워크만
t=$(now)
awk '{print $1}' /tmp/layers.txt | xargs -P3 -I{} curl -s -L -o /dev/null -H "$AUTH" "https://$REG/v2/$REPO/blobs/{}"
echo "1_network_only_s=$(el $t)"

# 2. 다운로드 + 압축된 blob 저장
t=$(now); ctr -n $NS content fetch --user "AWS:$TOKEN" "$IMG" >/dev/null 2>&1; echo "2_fetch_to_content_store_s=$(el $t)"

# 3. unpack (압축 해제 + snapshot 쓰기). content가 이미 있으므로 다시 받지 않는다
sync; t=$(now); ctr -n $NS images pull --user "AWS:$TOKEN" "$IMG" >/dev/null; sync; echo "3_unpack_s=$(el $t)"
echo "snapshot_disk=$(du -sh /var/lib/containerd/io.containerd.snapshotter.v1.overlayfs | cut -f1)"

# 4. 압축 해제만 (CPU). layer를 차례로(containerd도 layer를 순서대로 적용한다)
B=/var/lib/containerd/io.containerd.content.v1.content/blobs/sha256
t=$(now); U=0
while read -r d s; do n=$(gzip -dc "$B/${d#sha256:}" | wc -c); U=$((U + n)); done < /tmp/layers.txt
echo "4_gunzip_only_s=$(el $t) uncompressed_GB=$(awk -v u=$U 'BEGIN{printf "%.2f", u/1e9}')"
if command -v unpigz >/dev/null; then
  t=$(now); while read -r d s; do unpigz -dc "$B/${d#sha256:}" > /dev/null; done < /tmp/layers.txt; echo "4b_unpigz_only_s=$(el $t)"
fi

# 5. 디스크 쓰기만 (압축을 푼 크기만큼 순차 쓰기)
MB=$((U / 1048576))
t=$(now); dd if=/dev/zero of=/var/lib/i3-dd.dat bs=1M count=$MB oflag=direct status=none; echo "5_dd_write_s=$(el $t) MB=$MB"
rm -f /var/lib/i3-dd.dat
