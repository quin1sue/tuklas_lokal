"""Tests for the application foundation and ``GET /health``.

These are integration tests: they drive a real ``FastAPI`` app through ``TestClient`` (an in-process
ASGI call), so no socket is opened, no provider is contacted, and no credential is needed.
"""

import socket
from collections.abc import Iterator

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from api import SERVICE_NAME, __version__
from api.main import app, create_app


@pytest.fixture
def client() -> Iterator[TestClient]:
    # The context manager runs the lifespan, so the boundary artifact is loaded at startup here too.
    with TestClient(app) as test_client:
        yield test_client


def test_application_can_be_instantiated() -> None:
    fresh_app = create_app()

    assert isinstance(fresh_app, FastAPI)
    assert fresh_app.title == "Tuklas Lokal API"
    assert fresh_app.version == __version__
    assert "/health" in fresh_app.openapi()["paths"]


def test_health_returns_ok(client: TestClient) -> None:
    response = client.get("/health")

    assert response.status_code == 200
    assert response.json() == {
        "status": "ok",
        "service": SERVICE_NAME,
        "version": __version__,
    }


def test_health_response_matches_declared_schema(client: TestClient) -> None:
    response = client.get("/health")
    health_schema = app.openapi()["components"]["schemas"]["HealthResponse"]

    assert set(response.json()) == set(health_schema["properties"])


def test_health_does_not_touch_the_network(
    client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    def fail_connect(*args: object, **kwargs: object) -> None:
        raise AssertionError("health check attempted a network connection")

    monkeypatch.setattr(socket.socket, "connect", fail_connect)

    response = client.get("/health")

    assert response.status_code == 200


def test_unknown_route_returns_404_in_the_error_envelope(client: TestClient) -> None:
    response = client.get("/api/v1/does-not-exist")

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "invalid_request"
