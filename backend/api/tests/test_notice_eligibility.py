"""GET /v1/notices/{id}/eligibility (D-073): 공고 1건의 판정만, 추천 제외 규칙 없음."""
import copy

from backend.api.tests.test_api import ALICE, BOB, assert_error, client, deps, profile_body  # noqa: F401
from backend.contracts import schema_errors


def get(client, notice_id, headers=ALICE):
    return client.get(f"/v1/notices/{notice_id}/eligibility", headers=headers)


def test_without_profile_needs_check_profile_missing(client):
    resp = get(client, "n_synthetic_0001")
    assert resp.status_code == 200
    out = resp.json()
    assert schema_errors("notice_eligibility_response", out) == []
    assert out["eligibility_status"] == "needs_check"
    assert any(c["unknown_reason"] == "profile_missing" for c in out["condition_results"])
    assert "score" not in out and "reason_codes" not in out


def test_matches_recommendation_list_for_same_notice(client):
    client.put("/v1/profile", headers=ALICE, json=profile_body())
    listed = {i["notice"]["notice_id"]: i["recommendation"] for i in client.get("/v1/recommendations", headers=ALICE).json()["items"]}
    assert listed
    for notice_id, rec in listed.items():
        out = get(client, notice_id).json()
        for key in ("notice_version", "eligibility_status", "condition_results", "ranking_version"):
            assert out[key] == rec[key], (notice_id, key)


def test_new_notice_version_gives_new_verdict(client, deps):
    client.put("/v1/profile", headers=ALICE, json=profile_body())
    before = get(client, "n_synthetic_0001").json()
    changed = copy.deepcopy(deps.notices.notices["n_synthetic_0001"])
    changed["notice_version"] = before["notice_version"] + 1
    changed["eligibility"]["conditions"][0]["value"] = "sewu"  # 학교 조건 수정
    deps.notices.notices["n_synthetic_0001"] = changed
    after = get(client, "n_synthetic_0001").json()
    assert after["notice_version"] == before["notice_version"] + 1
    assert after["condition_results"] != before["condition_results"]
    assert after["eligibility_status"] == "not_met"


def test_returns_verdict_for_notices_recommendation_excludes(client, deps):
    client.put("/v1/profile", headers=ALICE, json=profile_body())
    listed = [i["notice"]["notice_id"] for i in client.get("/v1/recommendations?limit=50", headers=ALICE).json()["items"]]
    # 다른 학교 출처(not_met, 학교 출처 숨김)
    assert "n_synthetic_0013" not in listed
    other = get(client, "n_synthetic_0013")
    assert other.status_code == 200 and other.json()["eligibility_status"] == "not_met"
    assert schema_errors("notice_eligibility_response", other.json()) == []
    # 마감된 공고(lifecycle closed)는 추천에서 빠진다
    expired = copy.deepcopy(deps.notices.notices["n_synthetic_0001"])
    expired["lifecycle_status"] = "closed"
    deps.notices.notices["n_synthetic_0001"] = expired
    assert "n_synthetic_0001" not in [i["notice"]["notice_id"] for i in client.get("/v1/recommendations?limit=50", headers=ALICE).json()["items"]]
    assert get(client, "n_synthetic_0001").status_code == 200


def test_not_found_and_auth(client):
    assert_error(get(client, "missing"), 404, "not_found")
    assert_error(get(client, "n_synthetic_0005"), 404, "not_found")  # 검토 대기는 공개본 없음
    assert_error(client.get("/v1/notices/n_synthetic_0001/eligibility"), 401, "unauthenticated")


def test_uses_own_profile_only(client):
    client.put("/v1/profile", headers=ALICE, json=profile_body())
    assert get(client, "n_synthetic_0001", BOB).json()["eligibility_status"] == "needs_check"
