# =========================================================
# Stage 1: Builder
# =========================================================
FROM python:3.12.8-alpine3.21 AS builder

WORKDIR /build

COPY requirements.txt .

RUN pip install \
    --no-cache-dir \
    --prefix=/install \
    -r requirements.txt


# =========================================================
# Stage 2: Runtime
# =========================================================
FROM python:3.12.8-alpine3.21
RUN apk upgrade --no-cache
LABEL org.opencontainers.image.title="DevOps Engineer Assessment"
LABEL org.opencontainers.image.description="FastAPI service for DevOps Engineer assessment"
LABEL org.opencontainers.image.version="1.0.0"
LABEL org.opencontainers.image.source="GitHub"

# Create non-root user
RUN addgroup -S appgroup && \
    adduser -S appuser -G appgroup

WORKDIR /app

# Copy installed Python packages from builder
COPY --from=builder /install /usr/local

# Copy application code
COPY app ./app

# Runtime configuration defaults
ENV APP_PORT=8080 \
    LOG_LEVEL=INFO \
    ENVIRONMENT=production \
    APP_VERSION=1.0.0 \
    PYTHONUNBUFFERED=1

# Run as non-root
USER appuser

EXPOSE 8080

HEALTHCHECK \
    --interval=30s \
    --timeout=5s \
    --start-period=10s \
    --retries=3 \
    CMD ["python", "-c", "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:' + os.getenv('APP_PORT', '8080') + '/health', timeout=3)"]

CMD ["python", "-m", "app.main"]
