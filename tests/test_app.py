from fastapi.testclient import TestClient

from app.main import app


client = TestClient(app)


def test_root_endpoint():
    response = client.get("/")

    assert response.status_code == 200

    data = response.json()

    assert data["message"] == "Hello from DevOps Task!"
    assert data["status"] == "running"
    assert "version" in data


def test_health_endpoint():
    response = client.get("/health")

    assert response.status_code == 200

    data = response.json()

    assert data["status"] == "healthy"
    assert "environment" in data
    assert "version" in data


def test_metrics_endpoint():
    response = client.get("/metrics")

    assert response.status_code == 200

    assert "app_http_requests_total" in response.text
    assert "app_http_errors_total" in response.text
    assert "app_http_request_duration_seconds" in response.text
