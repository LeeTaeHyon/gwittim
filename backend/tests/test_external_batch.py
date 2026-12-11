"""교외 출처(D-038)의 수집 → 분석 → 게시 흐름. 가짜 HTTP·메모리 저장소만 쓴다."""
from datetime import date
from pathlib import Path

from backend.batch import run_external
from backend.collectors import wevity
from backend.collectors.common import InMemoryStore
from backend.collectors.common.external import to_raw
from backend.contracts import schema_errors
from backend.publish import InMemorySink

HTML = Path(wevity.__file__).parent / "tests" / "html"
PAGES = {
    "gp=1": (HTML / "list.html").read_text(encoding="utf-8"),
    "ix=900001": (HTML / "view.html").read_text(encoding="utf-8"),
    "ix=900002": (HTML / "view_minor.html").read_text(encoding="utf-8"),
    "ix=900003": (HTML / "view_noaudience.html").read_text(encoding="utf-8"),
}
AT = "2026-11-21T03:00:00Z"
TODAY = date(2026, 11, 21)


class FakeClient:
    def fetch(self, url, kind="detail"):
        return next(html for key, html in PAGES.items() if key in url)


def run(store, sink, notices, today=TODAY, raws=None):
    if raws is None:
        raws = wevity.collect(FakeClient(), pages=1, collected_at=AT).raws
    return run_external(raws, source_id=wevity.SOURCE_ID, store=store, sink=sink, notices=notices, today=today)


def test_external_notices_flow_to_public():
    store, sink, notices = InMemoryStore(), InMemorySink(), {}
    report = run(store, sink, notices)
    assert report.collected == 2 and report.published == 2 and report.queued == 0
    assert len(sink.public) == 2
    for n in sink.public.values():
        assert schema_errors("notice", n) == []
        assert n["source_id"] == "wevity_contest" and n["source_url"].startswith("https://www.wevity.com/")
        assert n["publication_status"] == "published"
    # 같은 내용을 다시 받으면 새 버전·재게시 없이 건너뜀
    again = run(store, sink, notices)
    assert again.published == 0 and again.skipped == 2 and again.outcomes["unchanged"] == 2


def test_validation_failure_goes_to_review_pending():
    raw = to_raw(
        source_id=wevity.SOURCE_ID,
        notice_id="900050",
        url="https://www.wevity.com/?c=find&gbn=viewok&ix=900050",
        title="[합성 샘플] 날짜 순서가 거꾸로인 공고",
        body_text="응모대상: 대학생\n접수기간: 2026-12-31 ~ 2026-12-01",
        source_fields={"audience": "대학생"},
        collected_at=AT,
    )
    store, sink = InMemoryStore(), InMemorySink()
    report = run(store, sink, {}, raws=[raw])
    assert report.queued == 1 and report.published == 0
    assert not sink.public and len(sink.review) == 1
    assert sink.review[next(iter(sink.review))]["notice"]["publication_status"] == "review_pending"


def test_already_closed_notice_is_not_published():
    raw = to_raw(
        source_id=wevity.SOURCE_ID,
        notice_id="900060",
        url="https://www.wevity.com/?c=find&gbn=viewok&ix=900060",
        title="[합성 샘플] 이미 끝난 공고",
        body_text="응모대상: 대학생\n접수기간: 2026-10-01 ~ 2026-10-31",
        source_fields={"audience": "대학생"},
        collected_at=AT,
    )
    store, sink = InMemoryStore(), InMemorySink()
    report = run(store, sink, {}, raws=[raw])
    assert report.held_past == 1 and not sink.public and not sink.review


def test_published_notice_turns_closed_after_deadline_without_new_raw():
    store, sink, notices = InMemoryStore(), InMemorySink(), {}
    run(store, sink, notices)
    key = "wevity_contest:900001"
    assert notices[key]["lifecycle_status"] == "open"
    # 마감(2026-12-31) 뒤: 목록에서 안 보여 raw가 없어도 날짜만 다시 따져 closed로 게시
    report = run(store, sink, notices, today=date(2027, 1, 5), raws=[])
    assert notices[key]["lifecycle_status"] == "closed"
    assert sink.public[notices[key]["notice_id"]]["lifecycle_status"] == "closed"
    assert report.collected == 0 and report.published >= 1


# ---------- 교외 출처끼리 같은 공고 (D-048) ----------

from backend.analysis.external_match import find_preferred_same, same_notice  # noqa: E402
from backend.collectors import contestkorea  # noqa: E402


def _raw(source_id, nid, title, body):
    return to_raw(source_id=source_id, notice_id=nid, url=f"https://example.invalid/{source_id}/{nid}", title=title,
                  body_text=body, source_fields={"audience": "대학생"}, collected_at=AT)


def _n(title, deadline, source="contestkorea_contest", status="open"):
    return {"title": title, "source_id": source, "lifecycle_status": status,
            "application_deadline": {"date": deadline} if deadline else None}


def test_same_notice_rule():
    a = _n("제30회 보령머드축제 공식 포스터 디자인 공모전", "2026-12-18", "wevity_contest")
    assert same_notice(a, _n("[공모전] 제30회 보령머드축제 공식 포스터 디자인 공모전", "2026-12-18"))
    assert same_notice(_n("2027 광석이 다시 만나기 경연 예선 모집 공고", "2026-12-14", "wevity_contest"),
                       _n("2027 광석이 다시 만나기 경연", "2026-12-14"))  # 한쪽 제목이 통째로 들어감
    assert not same_notice(a, _n("제30회 보령머드축제 공식 포스터 디자인 공모전", "2026-12-20"))  # 마감이 다름
    assert not same_notice(_n("제3회 합성 AI 광고 공모전", "2026-11-30", "wevity_contest"),
                           _n("제3회 합성 AI 영상 공모전", "2026-11-30"))
    # 마감을 모르면 더 엄격하게
    assert same_notice(_n("합성 대학생 서포터즈 3기 모집", None, "wevity_contest"), _n("합성 대학생 서포터즈 3기 모집", None))
    assert not same_notice(_n("합성 대학생 서포터즈 3기 모집", None, "wevity_contest"), _n("합성 대학생 서포터즈 4기", None))


def test_same_notice_loose_forms_when_deadline_same():
    """D-096: 마감이 같으면 괄호 안 글자를 살린 제목·연도와 '제N차'를 뺀 제목으로도 본다."""
    assert same_notice(_n("2027년 제1차 레드버튼 보드게임 공모전", "2027-02-28"),
                       _n("2027 레드버튼 보드게임 공모전", "2027-02-28", "wevity_contest"))
    assert same_notice(_n("[세븐일레븐] 사진공모전 '너의 곁에 세븐일레븐'", "2026-12-13"),
                       _n("세븐일레븐 사진공모전 (너의 곁에 세븐일레븐)", "2026-12-13", "wevity_contest"))
    assert same_notice(_n("[김천시시설관리공단] 2026년도 재난·안전 아이디어 공모전", "2026-12-11", "linkareer_contest"),
                       _n("2026년 김천시시설관리공단 재난·안전 아이디어 공모전", "2026-12-11", "wevity_contest"))
    # 마감이 다르면 보강 규칙을 쓰지 않는다
    assert not same_notice(_n("2027년 제1차 레드버튼 보드게임 공모전", "2027-02-28"),
                           _n("2027 레드버튼 보드게임 공모전", "2027-03-31", "wevity_contest"))
    # 회사 이름만 다른 오디션, 회차(회·기)가 다른 행사는 다른 공고
    assert not same_notice(_n("2026 울림엔터테인먼트 온라인 오디션", "2026-12-31"),
                           _n("2026 MNH 엔터테인먼트 온라인 오디션", "2026-12-31"))
    assert not same_notice(_n("제5회 합성 대학생 서포터즈 모집", "2026-12-31"),
                           _n("제6회 합성 대학생 서포터즈 모집", "2026-12-31", "wevity_contest"))


def test_preferred_source_wins_regardless_of_order():
    w = _n("제30회 보령머드축제 공식 포스터 디자인 공모전", "2026-12-18", "wevity_contest")
    c = _n("제30회 보령머드축제 공식 포스터 디자인 공모전", "2026-12-18")
    notices = {"wevity_contest:1": w, "contestkorea_contest:9": c}
    assert find_preferred_same(c, notices) == "wevity_contest:1"
    assert find_preferred_same(w, notices) is None  # 위비티는 남는다
    assert find_preferred_same(c, {"wevity_contest:1": {**w, "lifecycle_status": "closed"}}) is None  # 끝난 공고와는 짝 안 함
    assert find_preferred_same({**c, "source_id": "mjc_www_notice"}, notices) is None  # 학교 공지는 대상 아님


def test_batch_skips_and_unpublishes_duplicate_from_later_source():
    store, sink, notices = InMemoryStore(), InMemorySink(), {}
    body = "응모대상: 대학생\n접수기간: 2026-11-20 ~ 2026-12-18"
    title = "[합성 샘플] 제30회 합성 축제 공식 포스터 디자인 공모전"
    # 콘테스트코리아가 먼저 게시돼 있던 상황(이 규칙 전 배치)
    run_external([_raw(contestkorea.SOURCE_ID, "c1", title, body)], source_id=contestkorea.SOURCE_ID, store=store,
                 sink=sink, notices=notices, today=TODAY)
    assert len(sink.public) == 1
    run_external([_raw(wevity.SOURCE_ID, "w1", title, body)], source_id=wevity.SOURCE_ID, store=store, sink=sink,
                 notices=notices, today=TODAY)
    report = run_external([], source_id=contestkorea.SOURCE_ID, store=store, sink=sink, notices=notices, today=TODAY)
    assert report.duplicates == 1
    assert [n["source_id"] for n in sink.public.values()] == ["wevity_contest"]


def test_same_notice_across_menus_and_sources_keeps_higher_priority():
    """D-059: 위비티 > 콘테스트코리아 > 링커리어, 같은 출처는 공모전 메뉴가 대외활동 메뉴보다 앞."""
    from backend.analysis.external_match import find_preferred_same

    def n(source, title="[합성 샘플] 전국 대학생 영상 공모전", status="active"):
        return {"source_id": source, "title": title, "application_deadline": {"date": "2026-12-31"}, "lifecycle_status": status}

    ids = ("wevity_contest", "wevity_activity", "contestkorea_contest", "linkareer_contest", "linkareer_activity")
    notices = {k: n(k) for k in ids}
    assert find_preferred_same(notices["wevity_contest"], notices) is None
    assert find_preferred_same(notices["wevity_activity"], notices) == "wevity_contest"
    assert find_preferred_same(notices["contestkorea_contest"], notices) == "wevity_contest"
    assert find_preferred_same(notices["linkareer_contest"], notices) is not None
    lk = {k: v for k, v in notices.items() if k.startswith("linkareer")}
    assert find_preferred_same(lk["linkareer_activity"], lk) == "linkareer_contest"
    assert find_preferred_same(lk["linkareer_contest"], lk) is None
    closed = {"wevity_contest": n("wevity_contest", status="closed"), "linkareer_contest": n("linkareer_contest")}
    assert find_preferred_same(closed["linkareer_contest"], closed) is None  # 끝난 공고와는 짝짓지 않음
    other = {"wevity_contest": n("wevity_contest", title="전혀 다른 제목의 공고입니다 안내"), "x": n("linkareer_contest")}
    assert find_preferred_same(other["x"], other) is None


# ---------- 같은 출처 안 중복 · 마감이 다른 같은 공고 (D-048 추가, 2026-11-29) ----------

import itertools  # noqa: E402

from backend.analysis.rules import RuleBasedAnalyzer  # noqa: E402
from backend.collectors.common.analysis_queue import AnalysisQueue, collect_to_queue  # noqa: E402
from backend.collectors.common.analyze_queue import analyze_queue  # noqa: E402


def _m(title, key_source, deadline, start="2026-11-18"):
    return {"title": title, "source_id": key_source, "lifecycle_status": "open", "notice_id": "n_" + title[:3],
            "application_start": {"date": start} if start else None,
            "application_deadline": {"date": deadline} if deadline else None}


def _winners(notices):
    """입력 순서를 바꿔도 같은 키들이 남아야 한다."""
    out = set()
    for order in itertools.permutations(notices):
        d = {k: dict(notices[k]) for k in order}
        out.add(frozenset(k for k, v in d.items() if find_preferred_same(v, d, k) is None))
    return out


def test_same_source_pair_keeps_lower_post_number():
    a = _m("2026 서울 야간경제 활성화 해커톤 (Dopamine Seoul 24)", "linkareer_contest", "2026-12-07")
    b = _m("2026 서울 야간경제 활성화 해커톤(Dopamine 24)", "linkareer_contest", "2026-12-07")
    notices = {"linkareer_contest:366279": b, "linkareer_contest:366175": a}
    assert find_preferred_same(b, notices, "linkareer_contest:366279") == "linkareer_contest:366175"
    assert find_preferred_same(a, notices, "linkareer_contest:366175") is None
    assert find_preferred_same(b, notices) == "linkareer_contest:366175"  # key 없이도(같은 객체 탐색)
    assert _winners(notices) == {frozenset({"linkareer_contest:366175"})}
    # 숫자가 아니면 키 문자열 순서, 자리수가 다른 번호는 숫자로 비교
    s = {"linkareer_contest:b": dict(a), "linkareer_contest:a": dict(b)}
    assert _winners(s) == {frozenset({"linkareer_contest:a"})}
    n = {"linkareer_contest:99": dict(a), "linkareer_contest:100": dict(b)}
    assert _winners(n) == {frozenset({"linkareer_contest:99"})}
    # 끝난 공고와는 짝 안 짓는다
    notices["linkareer_contest:366175"] = {**a, "lifecycle_status": "closed"}
    assert find_preferred_same(b, notices, "linkareer_contest:366279") is None


def test_different_deadline_same_title_keeps_earlier_deadline():
    t = "한국잡월드 메카이브 - 2027년 Y.Class 신규 청년작가 모집"
    lk = _m(t, "linkareer_contest", "2026-12-18", "2026-11-27")
    tg = _m(t, "thinkgood_contest", "2026-12-28", "2026-11-27")
    notices = {"linkareer_contest:367617": lk, "thinkgood_contest:113279": tg}
    assert same_notice(lk, tg)
    assert _winners(notices) == {frozenset({"linkareer_contest:367617"})}
    # 늦은 마감이 앞 출처여도 이른 마감이 남는다
    wv = _m(t, "wevity_contest", "2026-12-28", "2026-11-27")
    notices = {"wevity_contest:1": wv, "linkareer_contest:367617": lk}
    assert _winners(notices) == {frozenset({"linkareer_contest:367617"})}
    # 마감이 같으면 출처 순서
    same = {"wevity_contest:1": {**wv, "application_deadline": {"date": "2026-12-18"}}, "linkareer_contest:367617": lk}
    assert _winners(same) == {frozenset({"wevity_contest:1"})}


def test_different_deadline_exception_is_narrow():
    t = "한국잡월드 메카이브 - 2027년 Y.Class 신규 청년작가 모집"
    a = _m(t, "linkareer_contest", "2026-12-18", "2026-11-27")
    assert not same_notice(a, _m(t, "thinkgood_contest", "2026-12-28", None))  # 시작일 없음
    assert not same_notice(_m(t, "linkareer_contest", "2026-12-18", None), _m(t, "thinkgood_contest", "2026-12-28", None))
    assert not same_notice(a, _m(t, "thinkgood_contest", "2026-12-28", "2026-11-28"))  # 시작일 다름
    assert not same_notice(a, _m(t + "2", "thinkgood_contest", "2026-12-28", "2026-11-27"))  # 제목 한 글자 다름
    short = "합성 공모전 모집"  # 정규화 후 12자 미만
    assert len(short.replace(" ", "")) < 12
    assert not same_notice(_m(short, "linkareer_contest", "2026-12-18"), _m(short, "thinkgood_contest", "2026-12-28"))


def _dup_setup(winner_public=True):
    body = "응모대상: 대학생\n접수기간: 2026-11-18 ~ 2026-12-07"
    store, sink, notices, queue = InMemoryStore(), InMemorySink(), {}, AnalysisQueue()
    raws = [
        _raw("linkareer_contest", "366175", "[합성 샘플] 서울 야간경제 활성화 해커톤 (Dopamine Seoul 24)", body),
        _raw("linkareer_contest", "366279", "[합성 샘플] 서울 야간경제 활성화 해커톤(Dopamine 24)", body),
    ]
    collect_to_queue(raws, source_id="linkareer_contest", store=store, queue=queue, notices=notices)
    analyze_queue(queue, store=store, sink=sink, notices=notices, today=TODAY, analyzer=RuleBasedAnalyzer(), max_seconds=1e9)
    first, second = notices["linkareer_contest:366175"], notices["linkareer_contest:366279"]
    assert list(sink.public) == [first["notice_id"]]  # 새 규칙으로는 처음부터 하나만
    sink.public[second["notice_id"]] = {**second}  # 규칙 전에 이미 게시돼 있던 상황
    if not winner_public:
        del sink.public[first["notice_id"]]
    return store, sink, notices, queue, first, second


class _OtherVersion(RuleBasedAnalyzer):
    version = "other-version"

    def analyze(self, raw, source):  # pragma: no cover - 호출되면 안 됨
        raise AssertionError("재분석 금지")


def test_rejudge_path_takes_down_published_duplicate_even_if_needs_analysis():
    store, sink, notices, queue, first, second = _dup_setup()
    _, stats = analyze_queue(queue, store=store, sink=sink, notices=notices, today=TODAY, analyzer=_OtherVersion(),
                             max_seconds=1e9)
    assert stats["rejudge_skipped_needs_analysis"] == 2
    assert first["notice_id"] in sink.public and second["notice_id"] not in sink.public


def test_rejudge_path_keeps_duplicate_while_winner_not_published():
    store, sink, notices, queue, first, second = _dup_setup(winner_public=False)
    analyze_queue(queue, store=store, sink=sink, notices=notices, today=TODAY, analyzer=_OtherVersion(), max_seconds=1e9)
    assert second["notice_id"] in sink.public and first["notice_id"] not in sink.public


def test_same_source_regional_lead_bracket_not_merged():
    base = "한국학생리서치센터 학생평가단 평가위원 1기 모집"
    n = {"linkareer_activity:367528": _m(base, "linkareer_activity", "2026-12-31"),
         "linkareer_activity:367626": _m("[서울] " + base, "linkareer_activity", "2026-12-31"),
         "linkareer_activity:367627": _m("[경상권] " + base, "linkareer_activity", "2026-12-31")}
    for k, v in n.items():
        assert find_preferred_same(v, n, k) is None
    # 같은 머리말이면 묶는다
    n["linkareer_activity:367700"] = _m("[서울] " + base, "linkareer_activity", "2026-12-31")
    assert find_preferred_same(n["linkareer_activity:367700"], n, "linkareer_activity:367700") == "linkareer_activity:367626"


def test_same_source_status_lead_is_merged():
    """'[마감임박]'만 붙여 다시 올린 같은 행사는 원글(글 번호가 이른 쪽)만 남긴다(11/30 링커리어 실제 제목)."""
    first = "AI/ML 엔지니어가 궁금하다면? 대기업 현직자에게 직접 물어보세요! IT직무프리뷰 시즌2 모집!(~12/2)"
    again = "[마감임박] AI/ML 엔지니어가 궁금하다면? 대기업 현직자에게 직접 물어보세요! (~12/2)"
    n = {"linkareer_activity:367437": _m(first, "linkareer_activity", "2026-12-02"),
         "linkareer_activity:367833": _m(again, "linkareer_activity", "2026-12-02")}
    assert find_preferred_same(n["linkareer_activity:367833"], n, "linkareer_activity:367833") == "linkareer_activity:367437"
    assert find_preferred_same(n["linkareer_activity:367437"], n, "linkareer_activity:367437") is None
    # 지역 머리말은 여전히 가른다
    n["linkareer_activity:367900"] = _m("[서울] " + first, "linkareer_activity", "2026-12-02")
    assert find_preferred_same(n["linkareer_activity:367900"], n, "linkareer_activity:367900") is None
