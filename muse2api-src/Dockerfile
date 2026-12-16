FROM python:3.12-slim-bookworm

# 适配 Apple Silicon (linux/arm64) 与 x86_64 (linux/amd64)
ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    MUSE2API_HOME=/app \
    MUSE2API_HOST=0.0.0.0 \
    MUSE2API_PORT=23002 \
    MUSE2API_CHROMIUM=/usr/bin/chromium \
    MUSE2API_CDP_PORT=19210 \
    MUSE2API_PROFILE_ROOT=/app/data/profiles

ARG BUILD_SHA=
ENV MUSE2API_BUILD_SHA=$BUILD_SHA
LABEL org.opencontainers.image.revision=$BUILD_SHA

WORKDIR /app

# 安装 Chromium、ffmpeg、中文字体与运行时依赖
RUN apt-get update && apt-get install -y --no-install-recommends \
    chromium \
    ffmpeg \
    fonts-wqy-zenhei \
    fonts-freefont-ttf \
    procps \
    tini \
    curl \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# 安装 Python 依赖
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# 复制纯净源码与辅助目录
COPY admin.html app.py cdp.py config.py engine.py store.py proxy.py generation_timing.py thumbnails.py version.json ./
COPY deploy/ ./deploy/
COPY extension/ ./extension/
COPY tools/ ./tools/

# 创建持久化数据目录（账号、任务、媒体与浏览器 Profile 统一落在 /app/data）
RUN mkdir -p /app/data/media /app/data/downloads /app/data/profiles

VOLUME ["/app/data"]

EXPOSE 23002

HEALTHCHECK --interval=30s --timeout=10s --start-period=15s --retries=3 \
    CMD curl -fsS "http://127.0.0.1:${MUSE2API_PORT:-23002}/healthz" || exit 1

ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["sh", "-c", "exec python -m uvicorn app:app --host ${MUSE2API_HOST:-0.0.0.0} --port ${MUSE2API_PORT:-23002}"]
