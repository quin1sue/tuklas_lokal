"""API tests for ``GET /api/v1/scope/check`` and the shared error envelope.

In-process ASGI requests via ``TestClient``: no network, no provider credentials.
"""

from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient

from api.main import app

OLIVAREZ_PLAZA = {"latitude": 14.1175347, "longitude": 120.9619564}
ALFONSO_CAVITE = {"latitude": 14.1380464, "longitude": 120.8554205}


@pytest.fixture
def client() -> Iterator[TestClient]:
    with TestClient(app) as test_client:
        yield test_client


def test_scope_check_reports_in_scope(client: TestClient) -> None:
    response = client.get("/api/v1/scope/check", params=OLIVAREZ_PLAZA)

    assert response.status_code == 200
    assert response.json() == {
        "in_scope": True,
        "area": "Tagaytay City",
        "attribution": "© OpenStreetMap contributors",
    }


def test_scope_check_reports_out_of_scope_as_a_normal_answer(
    client: TestClient,
) -> None:
    response = client.get("/api/v1/scope/check", params=ALFONSO_CAVITE)

    assert response.status_code == 200
    assert response.json()["in_scope"] is False


@pytest.mark.parametrize(
    "params",
    [
        {"latitude": 91, "longitude": 120.96},
        {"latitude": 14.11, "longitude": -181},
        {"longitude": 120.96},
    ],
)
def test_invalid_coordinates_use_the_error_envelope(
    client: TestClient, params: dict[str, float]
) -> None:
    response = client.get("/api/v1/scope/check", params=params)

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "invalid_request"
    assert isinstance(body["error"]["details"], list)
    assert all({"field", "message", "type"} <= set(issue) for issue in body["error"]["details"])


def test_scope_check_rejects_wrong_method(client: TestClient) -> None:
    response = client.post("/api/v1/scope/check", params=OLIVAREZ_PLAZA)

    assert response.status_code == 405
    assert response.json()["error"]["code"] == "invalid_request"


def test_error_envelope_does_not_echo_invalid_values(client: TestClient) -> None:
    response = client.get(
        "/api/v1/scope/check", params={"latitude": 143.123456, "longitude": 120.96}
    )

    assert response.status_code == 422
    assert "143.123456" not in response.text
