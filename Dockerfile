# =============================================================================
# 多架构 Docker 构建脚本
# 构建命令：
#   docker buildx build --platform linux/amd64,linux/arm64 -t wps2docx-libre .
# =============================================================================

FROM ubuntu:22.04

LABEL maintainer="wps2docx-libre"
LABEL description="基于 LibreOffice 的 WPS 转 DOCX 无头转换服务"

# ---------- 避免 apt 交互 ----------
ENV DEBIAN_FRONTEND=noninteractive

# ---------- 安装系统依赖 ----------
RUN apt-get update && apt-get install -y --no-install-recommends \
    # LibreOffice 核心（Writer 组件已包含 .doc/.wps 支持）
    libreoffice-writer \
    # 中文字体（防止转换后中文排版乱码/方块）
    fonts-wqy-zenhei \
    fonts-wqy-microhei \
    # Python 运行环境
    python3.10 \
    python3-pip \
    # 工具（清理时用）
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# ---------- 设置 Python 软链 ----------
RUN update-alternatives --install /usr/bin/python python /usr/bin/python3.10 1

# ---------- 复制应用 ----------
WORKDIR /app
COPY requirements.txt .
RUN pip3 install --no-cache-dir -r requirements.txt

COPY main.py .

# ---------- 配置 LibreOffice 临时目录 ----------
ENV HOME=/tmp/lo-home

# ---------- 端口 ----------
# 容器内部监听 8000，宿主机映射由 docker-compose 自动分配
EXPOSE 8000

# ---------- 启动 ----------
# 容器内部默认 8000，可通过 PORT 环境变量覆盖（docker run -e PORT=9000 ...）
CMD ["sh", "-c", "python -m uvicorn main:app --host 0.0.0.0 --port ${PORT:-8000}"]
