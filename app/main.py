import json
import logging
import os
import sys
import time
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, Response
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Histogram,
    generate_latest,
)


# =========================================================
# Configuration - all values come from environment variables
# =========================================================

APP_PORT = int(os.getenv("APP_PORT", "8080"))
LOG_LEVEL = os.getenv("LOG_LEVEL", "INFO").upper()
ENVIRONMENT = os.getenv("ENVIRONMENT", "development")
APP_VERSION = os.getenv("APP_VERSION", "1.0.0")


# =========================================================
# Structured JSON logging to stdout
# =========================================================

class JsonFormatter(logging.Formatter):
    def format(self, record):
        log_data = {
            "timestamp": time.strftime(
                "%Y-%m-%dT%H:%M:%SZ",
                time.gmtime(),
            ),
            "level": record.levelname,
            "message": record.getMessage(),
            "environment": ENVIRONMENT,
            "service": "devops-task",
            "version": APP_VERSION,
        }

        return json.dumps(log_data)


logger = logging.getLogger("devops-task")
logger.setLevel(LOG_LEVEL)
logger.propagate = False

stdout_handler = logging.StreamHandler(sys.stdout)
stdout_handler.setFormatter(JsonFormatter())

logger.handlers.clear()
logger.addHandler(stdout_handler)


# =========================================================
# Prometheus Metrics
# =========================================================

REQUEST_COUNT = Counter(
    "app_http_requests_total",
    "Total HTTP requests",
    ["method", "path", "status"],
)

ERROR_COUNT = Counter(
    "app_http_errors_total",
    "Total HTTP errors",
    ["method", "path"],
)

REQUEST_LATENCY = Histogram(
    "app_http_request_duration_seconds",
    "HTTP request latency in seconds",
    ["method", "path"],
)


# =========================================================
# Application lifecycle
# =========================================================

@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info(
        f"Application starting on port {APP_PORT}"
    )

    logger.info(
        f"Environment: {ENVIRONMENT}"
    )

    logger.info(
        f"Log level: {LOG_LEVEL}"
    )

    try:
        yield

    finally:
        logger.info(
            "Application shutting down gracefully"
        )


app = FastAPI(
    title="DevOps Engineer Assessment",
    description="FastAPI service for DevOps assessment",
    version=APP_VERSION,
    lifespan=lifespan,
)


# =========================================================
# Request middleware
# =========================================================

@app.middleware("http")
async def request_middleware(
    request: Request,
    call_next,
):
    start_time = time.perf_counter()

    method = request.method
    path = request.url.path

    try:
        response = await call_next(request)

        status_code = response.status_code

        REQUEST_COUNT.labels(
            method=method,
            path=path,
            status=status_code,
        ).inc()

        if status_code >= 500:
            ERROR_COUNT.labels(
                method=method,
                path=path,
            ).inc()

        duration = time.perf_counter() - start_time

        REQUEST_LATENCY.labels(
            method=method,
            path=path,
        ).observe(duration)

        logger.info(
            json.dumps(
                {
                    "event": "http_request",
                    "method": method,
                    "path": path,
                    "status_code": status_code,
                    "duration_seconds": round(duration, 6),
                }
            )
        )

        return response

    except Exception as exc:
        duration = time.perf_counter() - start_time

        ERROR_COUNT.labels(
            method=method,
            path=path,
        ).inc()

        REQUEST_LATENCY.labels(
            method=method,
            path=path,
        ).observe(duration)

        logger.error(
            json.dumps(
                {
                    "event": "http_error",
                    "method": method,
                    "path": path,
                    "error": str(exc),
                    "duration_seconds": round(duration, 6),
                }
            )
        )

        raise


# =========================================================
# Endpoints
# =========================================================

@app.get("/")
def root():
    return {
        "message": "Hello from DevOps Task!",
        "status": "running",
        "version": APP_VERSION,
    }


@app.get("/health")
def health():
    return {
        "status": "healthy",
        "environment": ENVIRONMENT,
        "version": APP_VERSION,
    }


@app.get("/metrics")
def metrics():
    return Response(
        content=generate_latest(),
        media_type=CONTENT_TYPE_LATEST,
    )


# =========================================================
# Local execution
# =========================================================

if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        app,
        host="0.0.0.0",
        port=APP_PORT,
        log_level=LOG_LEVEL.lower(),
        access_log=False,
    )
