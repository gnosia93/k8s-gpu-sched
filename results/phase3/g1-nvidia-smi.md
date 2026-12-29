## G1. GPU Operator + device plugin, nvidia-smi

```
NAME                                                INSTANCE    GPU   PRODUCT     MEM_MB   DRIVER
ip-192-168-163-30.ap-northeast-2.compute.internal   g6.xlarge   1     NVIDIA-L4   23034    580.196.11
ip-192-168-173-95.ap-northeast-2.compute.internal   g6.xlarge   1     NVIDIA-L4   23034    580.196.11

nvidia-smi -L (Pod 안):
GPU 0: NVIDIA L4 (UUID: GPU-2c4741aa-e5a4-6a5c-69d5-203fdae2f924)

pod node: ip-192-168-173-95.ap-northeast-2.compute.internal
```
