# I2 slim image 비교용: DLC pytorch-training 2.5.1(cu124, 압축 10.2GB)과 같은 PyTorch/CUDA 버전만 넣은 이미지
# DLC에 들어 있는 EFA, OpenMPI, NCCL tests, 개발 도구, conda 등은 뺀다. CUDA runtime은 pip wheel(nvidia-*-cu12)로만 들어간다
# 빌드: docker build -t <ecr>/i2/pytorch-slim:2.5.1-cu124 images/pytorch-slim
FROM public.ecr.aws/docker/library/python:3.11-slim
RUN pip install --no-cache-dir torch==2.5.1 --index-url https://download.pytorch.org/whl/cu124 \
 && find /usr/local/lib/python3.11 -name '__pycache__' -prune -exec rm -rf {} +
CMD ["python", "-c", "import torch; print(torch.__version__, torch.version.cuda)"]
