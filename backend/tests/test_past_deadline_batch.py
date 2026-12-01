"""배치가 이번에 다시 만들지 않은 공고도 날짜만 따져 닫는다 (D-074). 분석·원문 요청 없이, 분석 버전과 상관없이.

- 학교 게시판(run_batch): 목록에서 밀려난 open 공고
- 알림톡(run_kakao): 이번 내보내기·받은편지함에 다시 나오지 않은 공고
- 교외(analyze_queue): 대기열 밖 공고 중 분석 버전이 달라 이전 분석을 쓰지 못하는 공고
공개본이 없으면(처음부터 끝났거나 같은 공고라 내려간 공고) 다시 게시하지 않고, 같은 데이터로 다시 돌리면 더 게시하지 않는다.
공개본은 공개본 자신의 상태·날짜로 판단한다: 마감 연장된 새 버전·removed·closed를 덮거나 다시 열지 않는다.
교외 대기열 밖 같은 분석 버전 경로(_external_notice 재판정)도 같은 규칙이다.
"""
import copy
import json
from datetime import date
from pathlib import Path

import pytest

from backend.analysis import closed_by_date
from backend.analysis.rules import RuleBasedAnalyzer
from backend.batch import BatchReport, _same_version, close_past_by_date, run_batch, run_kakao
from backend.collectors.common import InMemoryStore
from backend.collectors.common.analysis_queue import AnalysisQueue, collect_to_queue
from backend.collectors.common.analyze_queue import analyze_queue
from backend.publish import InMemorySink
from backend.tests.test_analysis_queue import TODAY as Q_TODAY, CountingAnalyzer, dataset
from backend.tests.test_batch import BOARD, Site
from backend.tests.test_external_batch import TODAY as E_TODAY, _dup_setup

ROOT = Path(__file__).resolve().parents[2]
OLD = "rule-0.12"


def _notice(name):
    return json.loads((ROOT / "fixtures/valid/notice" / name).read_text(encoding="utf-8"))


# ---------- 공용 판정 ----------

def test_closed_by_date_only_closes_open_or_unknown():
    n = _notice("date_only_timezone_unknown.json")  # 마감 2026-11-02, 날짜만
    assert closed_by_date(n, date(2026, 11, 2)) is None  # 마감일 당일은 그대로
    closed = closed_by_date(n, date(2026, 11, 3))
    assert closed["lifecycle_status"] == "closed" and n["lifecycle_status"] == "open"  # 사본만 바꿈
    assert {k: v for k, v in closed.items() if k != "lifecycle_status"} == {k: v for k, v in n.items() if k != "lifecycle_status"}
    for status in ("closed", "removed"):
        assert closed_by_date(dict(n, lifecycle_status=status), date(2027, 1, 1)) is None
    reopened = dict(n, lifecycle_status="closed", application_deadline=dict(n["application_deadline"], date="2027-12-31"))
    assert closed_by_date(reopened, date(2026, 11, 3)) is None  # 다시 열지 않음
    assert closed_by_date(dict(n, application_deadline=None, lifecycle_status="unknown"), date(2027, 1, 1)) is None


# ---------- 학교 게시판 ----------

class _CountingSite(Site):
    def __init__(self, rows):
        super().__init__(rows)
        self.fetched: list[str] = []

    def fetch(self, url):
        self.fetched.append(url)
        return super().fetch(url)


def _run(site, store, sink, notices, today, analyzer=None):
    return run_batch([BOARD], store=store, sink=sink, notices=notices, today=today, pages=1,
                     fetch=site.fetch, probe_fn=site.probe, delay=0, analyzer=analyzer)


def test_school_notice_pushed_off_the_list_closes_without_requests():
    site = _CountingSite([("BD3", "2026-10-15"), ("BD2", "2026-10-14"), ("BD1", "2026-10-13")])
    store, sink, notices = InMemoryStore(), InMemorySink(), {}
    _run(site, store, sink, notices, date(2026, 10, 17))  # 마감 11/02, 모두 open으로 게시
    for key in ("mjc_www_notice:BD1", "mjc_www_notice:BD2"):
        notices[key]["analysis_version"] = OLD  # 예전 분석 버전
    before = {k: copy.deepcopy(notices[k]) for k in ("mjc_www_notice:BD1", "mjc_www_notice:BD2")}
    sink.delete_public(notices["mjc_www_notice:BD2"]["notice_id"])  # BD2는 공개본이 없음

    site.rows = [("BD5", "2026-11-03"), ("BD4", "2026-11-02"), ("BD3", "2026-10-15")]  # BD1·BD2가 밀려남
    site.fetched.clear()
    analyzer = CountingAnalyzer()
    report = _run(site, store, sink, notices, date(2026, 11, 3), analyzer)

    assert not any("BD1" in u or "BD2" in u for u in site.fetched)  # 원문 요청 없음
    assert "BD1" not in site.probed and "BD2" not in site.probed
    assert not {"BD1", "BD2"} & set(analyzer.calls)  # 분석 없음
    assert report.closed_by_date == 2
    b1 = notices["mjc_www_notice:BD1"]
    assert b1["lifecycle_status"] == "closed" and b1["changed_fields"] == ["lifecycle_status"]
    for field in ("analysis_version", "last_verified_at", "application_deadline", "summary"):
        assert b1[field] == before["mjc_www_notice:BD1"][field]
    public = sink.public[b1["notice_id"]]
    assert public["lifecycle_status"] == "closed" and public["changed_fields"] == ["lifecycle_status"]
    # 공개본이 없던 BD2는 닫기만 하고 게시하지 않음
    assert notices["mjc_www_notice:BD2"]["lifecycle_status"] == "closed"
    assert notices["mjc_www_notice:BD2"]["notice_id"] not in sink.public

    again = _run(site, store, sink, notices, date(2026, 11, 3), analyzer)
    assert again.closed_by_date == 0 and again.published == 0  # 같은 데이터로 다시 돌리면 더 게시하지 않음


def test_school_notice_not_yet_past_is_left_alone():
    site = _CountingSite([("BD3", "2026-10-15"), ("BD2", "2026-10-14"), ("BD1", "2026-10-13")])
    store, sink, notices = InMemoryStore(), InMemorySink(), {}
    _run(site, store, sink, notices, date(2026, 10, 17))
    before = copy.deepcopy(notices)
    site.rows = [("BD5", "2026-10-31"), ("BD4", "2026-10-30"), ("BD3", "2026-10-15")]
    report = _run(site, store, sink, notices, date(2026, 11, 2))  # 마감 당일
    assert report.closed_by_date == 0
    assert notices["mjc_www_notice:BD1"] == before["mjc_www_notice:BD1"]


# ---------- 알림톡 ----------

def _kakao(key_id, **fields):
    n = _notice("kakao_no_url.json")  # 마감 2026-11-13
    n.update(notice_id=f"n_kakao_{key_id}", **fields)
    return n


def test_kakao_notice_missing_from_export_closes_by_date():
    day = {"date": "2026-11-10", "time": None, "timezone": None, "precision": "date", "evidence": "11월 10일"}
    notices = {
        "mjc_kakao:a": _kakao("a"),  # 마감일이 지남, 공개본 있음
        "mjc_kakao:b": _kakao("b", application_deadline=None, lifecycle_status="unknown",
                              activity_period={"start": day, "end": day, "evidence": "11월 10일"}),  # 활동일이 지남
        "mjc_kakao:c": _kakao("c"),  # 게시판과 같은 공고라 내려감(공개본 없음)
    }
    sink = InMemorySink()
    for key in ("mjc_kakao:a", "mjc_kakao:b"):
        sink.put_public(copy.deepcopy(notices[key]))
    analyzer = CountingAnalyzer()
    report = run_kakao([], store=InMemoryStore(), sink=sink, notices=notices, today=date(2026, 11, 14), analyzer=analyzer)
    assert analyzer.calls == [] and report.closed_by_date == 3
    assert sink.public["n_kakao_a"]["lifecycle_status"] == "closed"
    assert sink.public["n_kakao_b"]["lifecycle_status"] == "closed"
    assert "n_kakao_c" not in sink.public  # 다시 게시하지 않음
    again = run_kakao([], store=InMemoryStore(), sink=sink, notices=notices, today=date(2026, 11, 14), analyzer=analyzer)
    assert again.closed_by_date == 0 and again.published == 0


# ---------- 교외(대기열 밖, 분석 버전이 다름) ----------

def _external_seeded():
    data = dataset()
    store, sink, notices, queue = InMemoryStore(), InMemorySink(), {}, AnalysisQueue()
    for src, raws in data.items():
        collect_to_queue(raws, source_id=src, store=store, queue=queue, notices=notices)
    analyze_queue(queue, store=store, sink=sink, notices=notices, today=Q_TODAY, analyzer=CountingAnalyzer(), max_seconds=1e9)
    return store, sink, notices, queue


def test_external_old_version_past_deadline_closes_by_date_only():
    store, sink, notices, queue = _external_seeded()
    for n in notices.values():
        n["analysis_version"] = "rule-0.15+ollama:gemma4:12b"  # 예전 분석 버전
    w1 = "wevity_contest:w1"
    assert notices[w1]["lifecycle_status"] == "open" and sink.get_public(notices[w1]["notice_id"])
    loser = "linkareer_contest:l1"  # 위비티와 같은 공고라 게시하지 않은 쪽
    assert sink.get_public(notices[loser]["notice_id"]) is None
    before = copy.deepcopy(notices)

    current = CountingAnalyzer()
    report, stats = analyze_queue(queue, store=store, sink=sink, notices=notices, today=date(2027, 1, 5),
                                  analyzer=current, max_seconds=1e9)
    assert current.calls == [] and stats["processed"] == 0 and stats["rejudged"] == 0  # 분석 없음
    assert stats["date_only_closed"] > 0
    closed = notices[w1]
    assert closed["lifecycle_status"] == "closed" and closed["changed_fields"] == ["lifecycle_status"]
    for field in ("analysis_version", "last_verified_at", "application_deadline", "interest_tags", "notice_version"):
        assert closed[field] == before[w1][field]
    public = sink.get_public(closed["notice_id"])
    assert public["lifecycle_status"] == "closed" and public["changed_fields"] == ["lifecycle_status"]
    # 같은 공고라 내려간 쪽은 닫히기만 하고 다시 게시되지 않음
    assert notices[loser]["lifecycle_status"] == "closed"
    assert sink.get_public(notices[loser]["notice_id"]) is None
    assert report.duplicates == 0

    again = CountingAnalyzer()
    report2, stats2 = analyze_queue(queue, store=store, sink=sink, notices=notices, today=date(2027, 1, 5),
                                    analyzer=again, max_seconds=1e9)
    assert again.calls == [] and stats2["date_only_closed"] == 0 and report2.published == 0
    assert len(queue) == 0  # 끝난 공고는 다시 넣지 않음


def test_external_old_version_still_open_is_unchanged():
    store, sink, notices, queue = _external_seeded()
    for n in notices.values():
        n["analysis_version"] = "rule-0.15+ollama:gemma4:12b"
    before = copy.deepcopy(notices)
    current = CountingAnalyzer()
    report, stats = analyze_queue(queue, store=store, sink=sink, notices=notices, today=date(2026, 12, 18),  # 마감 당일
                                  analyzer=current, max_seconds=1e9)
    assert current.calls == [] and stats["date_only_closed"] == 0 and report.published == 0
    assert notices == before


# ---------- 공개본 기준 판단: 마감 연장된 새 버전·removed·공개본 없음·쓰기 실패 (테크윙 재현) ----------

KEY = "mjc_www_notice:1"
DAY = date(2026, 11, 3)  # 로컬 지난 버전(v1) 마감 11/02 다음 날


def _v1():
    return _notice("date_only_timezone_unknown.json")  # v1: 마감 11/02, open


def _v2(local, deadline="2026-12-10", **fields):
    """공개본: 마감을 연장한 새 원문 버전."""
    p = copy.deepcopy(local)
    p.update(notice_version=local["notice_version"] + 1,
             application_deadline=dict(local["application_deadline"], date=deadline, evidence=f"~ {deadline}"))
    p.update(fields)
    return p


def test_extended_public_version_is_not_closed_by_old_local_version():
    local = _v1()
    sink, notices, report = InMemorySink(), {KEY: copy.deepcopy(local)}, BatchReport()
    sink.put_public(_v2(local))
    public_before = copy.deepcopy(sink.public)
    assert close_past_by_date(KEY, notices, sink, DAY, report) is True  # 로컬은 날짜로 끝남(폴백 재대기열 안 함)
    assert sink.public == public_before  # 공개본 v2(12/10까지, open)는 그대로
    assert notices[KEY] == local  # 버전이 달라 로컬을 공개본에 맞추지도, 날짜로 닫지도 않음
    assert report.closed_by_date == 0 and report.published == 0


def test_other_public_version_closes_by_its_own_date_only():
    local = _v1()
    sink, notices, report = InMemorySink(), {KEY: copy.deepcopy(local)}, BatchReport()
    sink.put_public(_v2(local, deadline="2026-11-01"))  # 공개본도 끝남
    close_past_by_date(KEY, notices, sink, DAY, report)
    public = sink.public[local["notice_id"]]
    assert public["lifecycle_status"] == "closed" and public["changed_fields"] == ["lifecycle_status"]
    assert public["notice_version"] == local["notice_version"] + 1  # 공개본의 다른 칸은 그대로
    assert public["application_deadline"]["date"] == "2026-11-01"
    assert notices[KEY] == local and report.closed_by_date == 1


@pytest.mark.parametrize("same_version", [False, True])
def test_removed_public_is_not_overwritten(same_version):
    local = _v1()
    public = dict(copy.deepcopy(local), lifecycle_status="removed") if same_version else _v2(local, lifecycle_status="removed")
    sink, notices, report = InMemorySink(), {KEY: copy.deepcopy(local)}, BatchReport()
    sink.put_public(public)
    close_past_by_date(KEY, notices, sink, DAY, report)
    assert sink.public[local["notice_id"]] == public  # removed를 closed로 덮지 않음
    assert report.published == 0 and report.closed_by_date == 0
    # 같은 버전이면 로컬을 공개본(removed)에 맞추고, 다른 버전이면 로컬은 그대로
    assert notices[KEY]["lifecycle_status"] == ("removed" if same_version else "open")


def test_no_public_is_never_created():
    sink, notices, report = InMemorySink(), {KEY: _v1()}, BatchReport()
    assert close_past_by_date(KEY, notices, sink, DAY, report) is True
    assert sink.public == {} and sink.review == {}
    assert notices[KEY]["lifecycle_status"] == "closed" and report.held_past == 1 and report.published == 0


class _TouchFails(InMemorySink):
    def touch_public(self, notice_id, fields):
        raise RuntimeError("공개본 쓰기 실패")


def test_write_failure_leaves_local_open_and_rerun_closes_both():
    local = _v1()
    notices = {KEY: copy.deepcopy(local)}
    failing = _TouchFails()
    failing.put_public(copy.deepcopy(local))
    with pytest.raises(RuntimeError):
        close_past_by_date(KEY, notices, failing, DAY, BatchReport())
    assert notices[KEY] == local  # 공개본을 못 고쳤으면 로컬도 그대로라 다음 실행이 다시 함
    sink, report = InMemorySink(public=failing.public), BatchReport()
    close_past_by_date(KEY, notices, sink, DAY, report)
    assert sink.public[local["notice_id"]]["lifecycle_status"] == "closed" and notices[KEY]["lifecycle_status"] == "closed"
    assert report.published == 1


def test_public_closed_before_local_was_saved_only_local_catches_up():
    local = _v1()  # 지난 실행이 공개본만 고치고 로컬 저장 전에 멈춤
    sink, notices, report = InMemorySink(), {KEY: copy.deepcopy(local)}, BatchReport()
    sink.put_public(dict(copy.deepcopy(local), lifecycle_status="closed", changed_fields=["lifecycle_status"]))
    public_before = copy.deepcopy(sink.public)
    close_past_by_date(KEY, notices, sink, DAY, report)
    assert sink.public == public_before and report.published == 0  # 공개본은 다시 쓰지 않음
    assert notices[KEY]["lifecycle_status"] == "closed" and notices[KEY]["changed_fields"] == ["lifecycle_status"]


# ---------- 교외 대기열 밖, 분석 버전이 같음(_external_notice 재판정) ----------

PAST = date(2027, 1, 5)  # 합성 교외 공고 마감(12/18) 뒤
W1, L1 = "wevity_contest:w1", "linkareer_contest:l1"


def test_same_version_rejudge_does_not_create_public_for_ended_notice():
    store, sink, notices, queue = _external_seeded()
    assert notices[W1]["lifecycle_status"] == "open"
    sink.delete_public(notices[W1]["notice_id"])  # 진행 중이던 공고인데 공개본이 없음
    assert sink.get_public(notices[L1]["notice_id"]) is None  # 같은 공고라 게시하지 않은 쪽
    analyzer = CountingAnalyzer()
    report, stats = analyze_queue(queue, store=store, sink=sink, notices=notices, today=PAST, analyzer=analyzer,
                                  max_seconds=1e9)
    assert analyzer.calls == [] and stats["rejudged"] > 0 and stats["rejudge_skipped_needs_analysis"] == 0
    for key in (W1, L1):  # 끝난 공고를 새로 게시하지 않음(남는 쪽이 닫혀 중복 판정이 풀려도)
        assert sink.get_public(notices[key]["notice_id"]) is None
        assert notices[key]["lifecycle_status"] == "closed"
    assert report.held_past >= 2


@pytest.mark.parametrize("status,today", [("closed", Q_TODAY), ("removed", Q_TODAY), ("removed", PAST)])
def test_same_version_rejudge_never_reopens_ended_public(status, today):
    store, sink, notices, queue = _external_seeded()
    nid = notices[W1]["notice_id"]
    sink.public[nid] = ended = dict(sink.public[nid], lifecycle_status=status)  # 같은 버전, 공개본만 끝난 상태
    reports = []
    for _ in range(2):  # 같은 데이터로 두 번. 마감 전(open)이든 마감 뒤(closed)든 공개본을 덮지 않음
        report, _ = analyze_queue(queue, store=store, sink=sink, notices=notices, today=today,
                                  analyzer=CountingAnalyzer(), max_seconds=1e9)
        reports.append(report)
        assert sink.public[nid] == ended  # 다시 열지 않음(공개본을 다시 쓰지 않음)
        assert notices[W1]["lifecycle_status"] == status  # 로컬을 공개본에 맞춤
    # 첫 실행에서 남는 쪽(W1)이 끝나 같은 공고 판정이 풀린 L1이 게시될 수 있다(D-048 기존 규칙). 두 번째는 더 쓰지 않음
    assert reports[1].published == 0


@pytest.mark.parametrize("deadline,expected", [("2027-02-28", "open"), ("2026-12-01", "closed")])
def test_same_version_rejudge_does_not_overwrite_other_public_version(deadline, expected):
    store, sink, notices, queue = _external_seeded()
    nid = notices[W1]["notice_id"]
    other = copy.deepcopy(sink.public[nid])
    other.update(notice_version=other["notice_version"] + 1,
                 application_deadline=dict(other["application_deadline"], date=deadline, evidence=deadline))
    sink.public[nid] = other
    local_before = copy.deepcopy(notices[W1])
    analyze_queue(queue, store=store, sink=sink, notices=notices, today=PAST, analyzer=CountingAnalyzer(), max_seconds=1e9)
    public = sink.public[nid]
    assert public["notice_version"] == other["notice_version"]  # 다른 버전으로 덮지 않음
    assert public["application_deadline"]["date"] == deadline
    assert public["lifecycle_status"] == expected  # 공개본 자신의 날짜로만 닫음
    assert notices[W1] == local_before  # 로컬도 그대로


def test_same_version_rejudge_still_takes_down_published_duplicate():
    store, sink, notices, queue, first, second = _dup_setup()
    _, stats = analyze_queue(queue, store=store, sink=sink, notices=notices, today=E_TODAY, analyzer=RuleBasedAnalyzer(),
                             max_seconds=1e9)  # 같은 분석 버전: 재판정 경로
    assert stats["rejudged"] == 2 and stats["rejudge_skipped_needs_analysis"] == 0
    assert first["notice_id"] in sink.public and second["notice_id"] not in sink.public


def test_same_version_removed_public_kept_when_local_open_deadline_was_yesterday():
    # 같은 notice_version·analysis_version, 공개본 removed, 로컬 open, 마감일 어제 → 두 상태가 모두 끝났어도 removed를 closed로 덮지 않음
    store, sink, notices, queue = _external_seeded()
    nid = notices[W1]["notice_id"]
    assert notices[W1]["application_deadline"]["date"] == "2026-12-18" and notices[W1]["lifecycle_status"] == "open"
    sink.public[nid] = removed = dict(sink.public[nid], lifecycle_status="removed")
    assert _same_version(removed, notices[W1])
    analyzer = CountingAnalyzer()
    analyze_queue(AnalysisQueue(), store=store, sink=sink, notices=notices, today=date(2026, 12, 19), analyzer=analyzer,
                  max_seconds=1e9)
    assert analyzer.calls == []
    assert sink.public[nid] == removed
    assert notices[W1]["lifecycle_status"] == "removed"


# ---------- 같은 공고 내리기: 로컬은 지난 버전, 공개본은 정정된 다른 공고 ----------

def _corrected_public(sink, notices, title):
    """낮은 우선순위 L1의 공개본 v2: 원문이 정정돼 제목(과 마감)이 바뀐 공고. 로컬 L1은 W1과 제목·마감이 같은 v1."""
    nid = notices[L1]["notice_id"]
    v2 = copy.deepcopy(notices[L1])
    v2.update(notice_version=v2["notice_version"] + 1, title=title)
    if title != notices[W1]["title"]:
        v2["application_deadline"] = dict(v2["application_deadline"], date="2027-03-31", evidence="2027-03-31")
    sink.public[nid] = v2
    return nid, v2


@pytest.mark.parametrize("old_analysis", [False, True])
def test_corrected_public_of_lower_source_is_not_taken_down(old_analysis):
    store, sink, notices, queue = _external_seeded()
    assert notices[L1]["title"] == notices[W1]["title"]  # 로컬 v1은 W1과 같은 공고
    nid, v2 = _corrected_public(sink, notices, "[합성 샘플] 정정된 다른 사진 공모전 안내")
    if old_analysis:
        for n in notices.values():
            n["analysis_version"] = "rule-0.15+ollama:gemma4:12b"  # 옛 분석 버전: NeedsAnalysis 경로
    w1_public = copy.deepcopy(sink.public[notices[W1]["notice_id"]])
    report, stats = analyze_queue(AnalysisQueue(), store=store, sink=sink, notices=notices, today=Q_TODAY,
                                  analyzer=CountingAnalyzer(), max_seconds=1e9)
    assert stats["processed"] == 0
    assert stats["rejudge_skipped_needs_analysis" if old_analysis else "rejudged"] > 0
    assert sink.public[nid] == v2  # 실제로는 다른 공고라 내리지도, 지난 버전으로 덮지도 않음
    assert sink.public[notices[W1]["notice_id"]] == w1_public
    assert report.duplicates == 0


@pytest.mark.parametrize("old_analysis", [False, True])
def test_newer_public_that_is_still_the_same_notice_is_taken_down(old_analysis):
    store, sink, notices, queue = _external_seeded()
    nid, _ = _corrected_public(sink, notices, notices[W1]["title"])  # 버전은 달라도 내용은 여전히 같은 공고
    if old_analysis:
        for n in notices.values():
            n["analysis_version"] = "rule-0.15+ollama:gemma4:12b"
    report, _ = analyze_queue(AnalysisQueue(), store=store, sink=sink, notices=notices, today=Q_TODAY,
                              analyzer=CountingAnalyzer(), max_seconds=1e9)
    assert nid not in sink.public and notices[W1]["notice_id"] in sink.public
    assert report.duplicates == 1


# ---------- 같은 버전 재판정은 문서 전체를 쓰지 않음: 공개본의 포스터·확인 시각 보존, 새 수집의 포스터 갱신은 유지 ----------

POSTER = "https://www.wevity.com/upload/contest/20261125000000_synthetic.jpg"
YESTERDAY_DEADLINE = date(2026, 12, 19)  # 합성 교외 공고 마감 12/18 다음 날


def test_same_version_rejudge_close_writes_only_status_and_keeps_public_poster():
    store, sink, notices, queue = _external_seeded()
    nid = notices[W1]["notice_id"]
    assert "poster_url" not in notices[W1] and notices[W1]["lifecycle_status"] == "open"
    # 공개본에만 새 포스터(포스터만 바뀌면 공고 버전은 그대로)와 다른 확인 시각
    sink.public[nid] = dict(sink.public[nid], poster_url=POSTER, last_verified_at="2026-11-22T00:00:00Z")
    assert _same_version(sink.public[nid], notices[W1])
    before = copy.deepcopy(sink.public[nid])
    for run in range(2):  # 같은 날 두 번
        analyzer = CountingAnalyzer()
        report, _ = analyze_queue(AnalysisQueue(), store=store, sink=sink, notices=notices, today=YESTERDAY_DEADLINE,
                                  analyzer=analyzer, max_seconds=1e9)
        public = sink.public[nid]
        assert analyzer.calls == []
        assert public["lifecycle_status"] == "closed" and public["changed_fields"] == ["lifecycle_status"]
        assert {k: v for k, v in public.items() if k not in ("lifecycle_status", "changed_fields")} == \
            {k: v for k, v in before.items() if k not in ("lifecycle_status", "changed_fields")}  # 포스터·확인 시각 등 그대로
        assert notices[W1]["lifecycle_status"] == "closed"
        if run:
            assert report.published == 0  # 두 번째는 쓰지 않음


def _recollect_w1(store, queue, notices, poster, collected_at):
    """W1 원문을 내용 그대로 다시 수집(포스터만 다름). 공고 버전이 그대로라 대기열에 넣지 않는다."""
    data = dataset()
    incoming = copy.deepcopy(data["wevity_contest"][0])
    fields = {k: v for k, v in incoming["source_fields"].items() if k != "poster_url"}
    incoming.update(source_fields=dict(fields, **({"poster_url": poster} if poster else {})), collected_at=collected_at)
    counts = collect_to_queue([incoming], source_id="wevity_contest", store=store, queue=queue, notices=notices)
    assert counts["outcomes"]["unchanged"] == 1 and len(queue) == 0


@pytest.mark.parametrize("today", [Q_TODAY, YESTERDAY_DEADLINE])
def test_new_collection_still_carries_poster_and_check_times(today):
    store, sink, notices, queue = _external_seeded()
    nid = notices[W1]["notice_id"]
    for poster, at in ((POSTER, "2026-11-25T03:00:00Z"), (None, "2026-11-26T03:00:00Z")):
        _recollect_w1(store, queue, notices, poster, at)
        analyzer = CountingAnalyzer()
        analyze_queue(queue, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer, max_seconds=1e9)
        public = sink.public[nid]
        assert analyzer.calls == []
        assert public.get("poster_url") == poster and ("poster_url" in public) == bool(poster)  # 새 수집의 포스터 갱신·삭제
        assert public["last_collected_at"] == public["last_verified_at"] == at
        assert public["lifecycle_status"] == ("open" if today == Q_TODAY else "closed")
        assert notices[W1].get("poster_url") == poster
