"""서버가 읽을 때 날짜로 모집 상태를 바로잡는다 (D-074). 저장된 문서는 바꾸지 않고 돌려주는 사본만 바꾼다."""
import copy
from datetime import datetime, timedelta, timezone

from fastapi.testclient import TestClient

from backend.api import CachedNoticeReader, create_app
from backend.api.deps import DateCorrectedNoticeReader, InMemoryNotices
from backend.api.tests.test_api import ALICE, client, deps, profile_body  # noqa: F401

EXTERNAL = "n_synthetic_0101"  # 위비티 공모전(학교를 고르지 않아도 보임)
KAKAO = "n_synthetic_kakao_0001"
# 고정 시계: KST 2026-10-17 12:05


def _set(deps, notice_id, **fields):
    n = copy.deepcopy(deps.notices.notices[notice_id])
    n.update(fields)
    deps.notices.notices[notice_id] = n
    return n


def _deadline(day):
    return {"date": day, "time": None, "timezone": None, "precision": "date", "evidence": day}


def _listed(client):
    return {i["notice"]["notice_id"]: i["notice"] for i in client.get("/v1/recommendations?limit=50", headers=ALICE).json()["items"]}


def test_open_with_past_deadline_reads_as_closed_everywhere(client, deps):
    assert EXTERNAL in _listed(client)  # 기준선: 마감 전에는 추천에 있음
    stored = _set(deps, EXTERNAL, application_deadline=_deadline("2026-10-16"), lifecycle_status="open")

    assert EXTERNAL not in _listed(client)  # 추천 목록에서 빠짐
    one = client.get(f"/v1/notices/{EXTERNAL}", headers=ALICE).json()
    assert one["lifecycle_status"] == "closed"
    # 마감 칸은 저장된 값 그대로(날짜만 있는 마감에 시각·시간대를 붙이지 않음), changed_fields도 그대로
    assert one["application_deadline"] == stored["application_deadline"]
    assert one["changed_fields"] == stored["changed_fields"]
    client.put(f"/v1/saved/{EXTERNAL}", headers=ALICE)
    saved = {i["notice"]["notice_id"]: i["notice"] for i in client.get("/v1/saved", headers=ALICE).json()["items"]}
    assert saved[EXTERNAL]["lifecycle_status"] == "closed"  # 저장 목록에서도
    assert client.get(f"/v1/notices/{EXTERNAL}/eligibility", headers=ALICE).status_code == 200
    assert deps.notices.notices[EXTERNAL]["lifecycle_status"] == "open"  # 저장된 문서는 그대로


def test_deadline_today_stays_open(client, deps):
    _set(deps, EXTERNAL, application_deadline=_deadline("2026-10-17"), lifecycle_status="open")
    assert _listed(client)[EXTERNAL]["lifecycle_status"] == "open"
    assert client.get(f"/v1/notices/{EXTERNAL}", headers=ALICE).json()["lifecycle_status"] == "open"


def test_timed_deadline_today_stays_open_all_day(client, deps):
    # 시각이 있는 마감도 그날까지는 open(배치와 같은 날짜 기준)
    timed = {"date": "2026-10-17", "time": "09:00", "timezone": "Asia/Seoul", "precision": "minute", "evidence": "10.17. 09:00"}
    _set(deps, EXTERNAL, application_deadline=timed, lifecycle_status="open")
    assert client.get(f"/v1/notices/{EXTERNAL}", headers=ALICE).json()["lifecycle_status"] == "open"


def test_no_deadline_unknown_and_removed_are_unchanged(client, deps):
    _set(deps, EXTERNAL, application_deadline=None, lifecycle_status="unknown")
    assert client.get(f"/v1/notices/{EXTERNAL}", headers=ALICE).json()["lifecycle_status"] == "unknown"
    _set(deps, EXTERNAL, application_deadline=_deadline("2026-10-01"), lifecycle_status="removed")
    assert client.get(f"/v1/notices/{EXTERNAL}", headers=ALICE).json()["lifecycle_status"] == "removed"


def test_closed_is_never_reopened(client, deps):
    _set(deps, EXTERNAL, application_deadline=_deadline("2026-12-31"), lifecycle_status="closed")
    assert client.get(f"/v1/notices/{EXTERNAL}", headers=ALICE).json()["lifecycle_status"] == "closed"
    assert EXTERNAL not in _listed(client)


def test_kakao_activity_day_passed_reads_as_closed(client, deps):
    day = {"date": "2026-10-16", "time": None, "timezone": None, "precision": "date", "evidence": "10월 16일"}
    _set(deps, KAKAO, application_deadline=None, lifecycle_status="unknown",
         activity_period={"start": day, "end": day, "evidence": "10월 16일"})
    assert client.get(f"/v1/notices/{KAKAO}", headers=ALICE).json()["lifecycle_status"] == "closed"


class _Clock:
    def __init__(self, at):
        self.at = at

    def now(self):
        return self.at


class _CountingNotices(InMemoryNotices):
    reads = 0

    def list_published(self):
        type(self).reads += 1
        return super().list_published()


def test_midnight_changes_status_inside_the_same_cache(deps):
    clock = _Clock(datetime(2026, 10, 17, 14, 59, tzinfo=timezone.utc))  # KST 10/17 23:59
    n = copy.deepcopy(deps.notices.notices[EXTERNAL])
    n.update(application_deadline=_deadline("2026-10-17"), lifecycle_status="open")
    inner = _CountingNotices({EXTERNAL: n})
    deps.notices = CachedNoticeReader(inner, ttl_seconds=1e9, clock=lambda: 0.0)  # 캐시는 만료되지 않음
    deps.clock = clock
    app = TestClient(create_app(deps), raise_server_exceptions=False)
    assert EXTERNAL in _listed(app)
    clock.at += timedelta(minutes=2)  # KST 10/18 00:01
    assert EXTERNAL not in _listed(app)
    assert app.get(f"/v1/notices/{EXTERNAL}", headers=ALICE).json()["lifecycle_status"] == "closed"
    assert _CountingNotices.reads == 1  # 캐시는 다시 읽지 않았는데 상태가 바뀜


def test_reader_returns_copies_and_wraps_once(deps):
    from datetime import date

    stored = _set(deps, EXTERNAL, application_deadline=_deadline("2026-10-01"), lifecycle_status="open")
    reader = DateCorrectedNoticeReader(deps.notices, lambda: date(2026, 10, 17))
    listed = {x["notice_id"]: x for x in reader.list_published()}
    assert listed[EXTERNAL]["lifecycle_status"] == "closed" and stored["lifecycle_status"] == "open"
    assert reader.notices is deps.notices.notices  # 안쪽 저장소 속성은 그대로 보임
    create_app(deps)
    create_app(deps)
    assert isinstance(deps.notices, DateCorrectedNoticeReader)
    assert not isinstance(deps.notices.inner, DateCorrectedNoticeReader)  # 두 번 감싸지 않음
