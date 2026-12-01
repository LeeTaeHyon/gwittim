"""수집 배치 한 번 실행: 수집 → 파이프라인 → 분석·검증 → 게시 → 사라진 공고 확인 (M1 경로, D-006).

팀장 PC에서 3시간마다 실행한다. 게시 대상(NoticeSink)은 Firestore 또는 메모리로 바꿔 끼운다.
"""
from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field
from datetime import date

from backend.analysis import build_notice, closed_by_date
from backend.analysis.external_match import find_preferred_same, same_notice
from backend.analysis.kakao_match import match_board
from backend.analysis.rules import Analyzer
from backend.collectors.common import Outcome, PipelineStore, ingest, record_probe
from backend.collectors.mjc_www.adapter import Board, collect, http_fetch, probe, view_url
from backend.publish import NoticeSink, PublishOutcome, publish
from backend.recommendation.ranking import is_stale

MAX_PROBES_PER_RUN = 20  # 사라진 공고 확인 요청 상한 (학교 서버 부담)


@dataclass
class BatchReport:
    collected: int = 0
    outcomes: dict[str, int] = field(default_factory=lambda: {o.value: 0 for o in Outcome})
    published: int = 0
    queued: int = 0
    skipped: int = 0
    probed: int = 0
    removed: int = 0
    fetch_errors: list[str] = field(default_factory=list)
    held_past: int = 0  # 알림톡: 이미 끝난 공고라 게시하지 않음
    duplicates: int = 0  # 알림톡: 게시판 공고와 같은 공고(D-025), 교외: 앞 출처와 같은 공고(D-048)라 게시하지 않음
    closed_by_date: int = 0  # 이번에 다시 만들지 않은 공고를 날짜만 따져 닫은 수 (D-074, 분석·원문 요청 없음)


def _publish(notice: dict, issues: list[str], sink: NoticeSink, report: BatchReport) -> None:
    outcome = publish(notice, issues, sink)
    if outcome is PublishOutcome.PUBLISHED:
        report.published += 1
    elif outcome is PublishOutcome.QUEUED:
        report.queued += 1
    else:
        report.skipped += 1


_ENDED = ("closed", "removed")


def _same_version(a: dict, b: dict) -> bool:
    return a.get("notice_version") == b.get("notice_version") and a.get("analysis_version") == b.get("analysis_version")


def _close_public_by_date(public: dict, sink: NoticeSink, today: date, report: BatchReport) -> bool:
    """공개본 자신의 상태·날짜로 끝났으면 상태 칸만 closed로 고친다 (D-074). 고쳤으면 True.

    open·unknown만 닫고 closed·removed는 그대로 둔다. 공개본의 칸이 모자라 판단할 수 없으면 건드리지 않는다.
    """
    try:
        closed = closed_by_date(public, today)
    except (KeyError, TypeError, ValueError):
        return False
    if closed is None:
        return False
    sink.touch_public(public["notice_id"], {"lifecycle_status": "closed", "changed_fields": ["lifecycle_status"]})
    report.closed_by_date += 1
    report.published += 1
    return True


def close_past_by_date(key: str, notices: dict[str, dict], sink: NoticeSink, today: date, report: BatchReport) -> bool:
    """이번에 다시 만들지 않은 공고를 분석·원문 요청 없이 날짜만 따져 닫는다 (D-074). 로컬 기록이 날짜로 끝났으면 True.

    로컬 기록(게시 중, 상태 open·unknown)이 오늘 기준으로 끝났을 때만 공개본을 읽는다(읽기를 늘리지 않음). 그다음은 공개본 기준이다.
    - 공개본이 없으면(처음부터 끝났거나 같은 공고라 내려간 공고) 만들지 않는다. 로컬만 closed로 둔다
    - 공개본이 있으면 공개본 자신의 상태·날짜로 판단해 상태 칸만 고친다. 로컬이 지난 버전이고 공개본이 마감 연장된 새 버전이면
      공개본은 그대로 둔다. 공개본이 removed·closed면 덮지 않는다
    - 공개본을 먼저 고치고, 원문·분석 버전이 같을 때만 로컬을 공개본 상태에 맞춘다. 공개본 쓰기가 실패하면 로컬도 그대로라
      다음 실행에서 다시 하고, 공개본만 고치고 멈췄으면 다음 실행에서 로컬이 맞춰진다
    분석 버전·요약·마감 칸·원문 확인 시각은 그대로 두고(changed_fields=["lifecycle_status"]), 닫힌 공고를 다시 열지 않는다.
    """
    notice = notices.get(key)
    if not notice or notice.get("publication_status") != "published":
        return False
    closed = closed_by_date(notice, today)
    if closed is None:
        return False
    public = sink.get_public(notice["notice_id"])
    if public is None:
        notices[key] = dict(closed, changed_fields=["lifecycle_status"])
        report.closed_by_date += 1
        report.held_past += 1
        return True
    status = "closed" if _close_public_by_date(public, sink, today, report) else public.get("lifecycle_status")
    if status in _ENDED and _same_version(notice, public):
        notices[key] = dict(notice, lifecycle_status=status, changed_fields=["lifecycle_status"])
    return True


def run_batch(
    boards: Iterable[Board],
    *,
    store: PipelineStore,
    sink: NoticeSink,
    notices: dict[str, dict],
    today: date,
    pages: int = 2,
    max_items: int | None = None,
    analyzer: Analyzer | None = None,
    fetch: Callable[[str], str] = http_fetch,
    probe_fn: Callable[[str], str] = probe,
    delay: float = 1.0,
    max_probes: int = MAX_PROBES_PER_RUN,
) -> BatchReport:
    """notices: 키 → 마지막으로 만든 Notice (변경 필드 비교·분석 재사용용). 실행 후 갱신된다."""
    report = BatchReport()
    for board in boards:
        raws, errors = collect(board, pages=pages, max_items=max_items, fetch=fetch, delay=delay)
        report.fetch_errors += errors
        report.collected += len(raws)
        seen: set[str] = set()

        for raw in raws:
            result = ingest(raw, store)
            report.outcomes[result.outcome.value] += 1
            if result.outcome is Outcome.REJECTED or result.key is None:
                continue
            seen.add(result.key)
            record = store.get(result.key)
            if record.consecutive_not_found:  # 목록에 다시 보이면 삭제 확인 횟수 초기화
                record_probe(store, result.key, "found")
                record = store.get(result.key)
            notice, issues = build_notice(record, today=today, previous=notices.get(result.key), analyzer=analyzer)
            notices[result.key] = notice
            _publish(notice, issues, sink, report)

        # 이번에 본 목록 범위 안에 있어야 할 공고가 빠졌을 때만 원문 존재를 확인한다.
        # 범위 = 마지막 목록 행(고정 공지가 아닌 가장 오래된 글)의 게시일 이후. 오래돼서 밀려난 글은 확인하지 않는다.
        if raws and raws[-1]["source_fields"].get("posted_date"):
            window_start = raws[-1]["source_fields"]["posted_date"]
            missing = [
                k
                for k, n in notices.items()
                if k.startswith(board.source_id + ":")
                and k not in seen
                and n["lifecycle_status"] != "removed"
                and (n["published"] or {}).get("date", "") >= window_start
            ]
            for key in missing[:max_probes]:
                record = store.get(key)
                if record is None:
                    continue
                raw = record.raw
                url = view_url(board, raw["source_fields"].get("bbs_mst_idx") or board.bbs_mst_idx, raw["source_notice_id"])
                report.probed += 1
                if record_probe(store, key, probe_fn(url)):
                    report.removed += 1
                    notice, issues = build_notice(store.get(key), today=today, previous=notices[key], analyzer=analyzer)
                    notices[key] = notice
                    _publish(notice, issues, sink, report)

        # 목록에서 밀려나 이번에 다시 만들지 않은 공고는 날짜만 따져 닫는다 (D-074, 네트워크·분석 없음, 분석 버전과 상관없음).
        # 목록을 못 받은 실행(받기 오류)에도 한다
        for key in [k for k in notices if k.startswith(board.source_id + ":") and k not in seen]:
            close_past_by_date(key, notices, sink, today, report)
    return report


def run_kakao(
    raws: Iterable[dict],
    *,
    store: PipelineStore,
    sink: NoticeSink,
    notices: dict[str, dict],
    today: date,
    analyzer: Analyzer | None = None,
) -> BatchReport:
    """알림톡 RawNotice 처리 (D-019). 게시판과 달리 원문 페이지가 없어 사라진 공고 확인은 하지 않는다.

    대화 내보내기에는 몇 달 치 지난 알림톡이 함께 들어 있다. 끝난 공고(closed, 마감 미상으로 오래된 공고)는
    처음부터 게시하지 않는다. 한 번 게시한 공고는 끝나도 상태를 갱신해 게시한다 (앱에서 마감으로 보이게).

    게시판 공고와 짝을 찾는다 (D-025). notices에 있는 게시판 공고 기준이라 게시판 배치 뒤에 실행한다.
    같은 공고면 게시하지 않고(이미 게시했으면 내린다), 관련 게시판 공고는 related_notices로 붙인다.
    """
    report = BatchReport()
    seen: set[str] = set()
    for raw in raws:
        report.collected += 1
        result = ingest(raw, store)
        report.outcomes[result.outcome.value] += 1
        if result.outcome is Outcome.REJECTED or result.key is None:
            continue
        seen.add(result.key)
        previous = notices.get(result.key)
        notice, issues = build_notice(store.get(result.key), today=today, previous=previous, analyzer=analyzer)
        related, same = match_board(notice, store.get(result.key).raw["body_text"], notices)
        notice["related_notices"] = related
        notices[result.key] = notice
        if _past(notice, today) and (previous is None or _past(previous, today)):
            # 이미 게시한 공고는 끝났어도 공개본을 지금 분석과 맞춘다 (예: MODEL_VERSION이 바뀌어 분류가 달라짐).
            # 공개본이 없으면(처음부터 끝난 공고) 지금처럼 게시하지 않는다. 같으면 publish가 건너뛴다
            if sink.get_public(notice["notice_id"]) is None:
                report.held_past += 1
                continue
            _publish(notice, issues, sink, report)
            continue
        if same:
            report.duplicates += 1
            sink.delete_public(notice["notice_id"])
            continue
        _publish(notice, issues, sink, report)

    # 이번 내보내기·받은편지함에 다시 나오지 않은 알림톡은 날짜(마감 또는 활동 기간)만 따져 닫는다 (D-074, 분석 없음)
    for key in [k for k in notices if k.startswith(_KAKAO_PREFIX) and k not in seen]:
        close_past_by_date(key, notices, sink, today, report)
    return report


_KAKAO_PREFIX = "mjc_kakao:"


def _past(notice: dict, today: date) -> bool:
    return notice["lifecycle_status"] in ("closed", "removed") or is_stale(notice, today)


def run_external(
    raws: Iterable[dict],
    *,
    source_id: str,
    store: PipelineStore,
    sink: NoticeSink,
    notices: dict[str, dict],
    today: date,
    analyzer: Analyzer | None = None,
) -> BatchReport:
    """교외 출처(D-038) RawNotice 처리: 파이프라인 → 분석·검증 → 게시. 게시 규칙은 명지 공고와 같다.

    검증을 통과하면 게시하고 아니면 review_pending으로 검토 대기에 둔다(publish). 이미 끝난 공고(closed, 마감 미상으로 오래된 공고)는
    처음부터 게시하지 않는다(run_kakao와 같은 규칙). 어댑터는 새 공고만 상세를 열어 RawNotice를 만들므로
    이번에 안 보인 기존 공고는 네트워크 없이 날짜만 다시 따진다(마감이 지나면 closed로 바꿔 게시). 원문 확인 시각은 바꾸지 않는다.
    목록에서 사라진 공고 확인(probe)은 하지 않는다: 목록 2페이지만 보므로 밀려난 것과 삭제를 구분할 수 없다.
    앞 출처(위비티)에 같은 공고가 있으면 게시하지 않고, 이미 게시했으면 내린다(D-048). notices는 출처끼리 함께 쓴다.
    """
    report = BatchReport()
    seen: set[str] = set()
    for raw in raws:
        report.collected += 1
        result = ingest(raw, store)
        report.outcomes[result.outcome.value] += 1
        if result.outcome is Outcome.REJECTED or result.key is None:
            continue
        seen.add(result.key)
        _external_notice(result.key, store, sink, notices, today, analyzer, report)

    prefix = source_id + ":"
    for key in [k for k in notices if k.startswith(prefix) and k not in seen]:
        if store.get(key) is not None:
            _external_notice(key, store, sink, notices, today, analyzer, report)
    return report


class _KnownPublic:
    """이미 읽은 공고 1건의 공개본을 다시 읽지 않게 하는 sink 감싸개. 다른 공고 읽기와 모든 쓰기는 그대로 넘긴다."""

    def __init__(self, sink: NoticeSink, notice_id: str, public: dict | None) -> None:
        self._sink, self._id, self._public = sink, notice_id, public

    def get_public(self, notice_id):
        return self._public if notice_id == self._id else self._sink.get_public(notice_id)

    def __getattr__(self, name):
        return getattr(self._sink, name)


def _external_notice(key, store, sink, notices, today, analyzer, report: BatchReport, *, rejudge: bool = False) -> None:
    """교외 공고 1건: build_notice → 검증 → 게시. 공개본을 먼저 쓰고 로컬 기록(notices)을 바꾼다(쓰기가 실패하면 다음 실행에서 다시 함).

    rejudge=True는 대기열 밖 날짜 재판정(분석 없이 이전 분석 재사용)이다. 새로 분석한 결과가 아니므로 (D-074)
    - 공개본이 없으면 끝난 공고를 새로 게시하지 않는다(진행 중이던 공고가 이번에 끝났어도)
    - 공개본의 원문·분석 버전이 다르면 덮지 않고 공개본 자신의 날짜로만 닫는다(로컬은 그대로)
    - 공개본이 closed·removed면 다시 열거나 다른 상태(removed → closed)로 덮지 않고 로컬을 공개본 상태에 맞춘다
    """
    previous = notices.get(key)
    notice, issues = build_notice(store.get(key), today=today, previous=previous, analyzer=analyzer)
    public = sink.get_public(notice["notice_id"])
    known = _KnownPublic(sink, notice["notice_id"], public)
    if public is None and _past(notice, today) and (rejudge or previous is None or _past(previous, today)):
        notices[key] = notice
        report.held_past += 1  # 처음부터 끝난 공고(또는 공개본이 없는 끝난 공고)는 게시하지 않는다
        return
    # 새 원문 처리는 방금 만든 공고로, 제한된 재판정은 지금 공개본 내용으로 같은 공고인지 본다(로컬이 지난 버전일 수 있음)
    if rejudge and public is not None:
        duplicate = public_duplicate_to_take_down(key, public, notices, sink)
    else:
        duplicate = duplicate_to_take_down(key, notice, notices, known)
    if duplicate:
        if public is not None:
            sink.delete_public(notice["notice_id"])
        notices[key] = notice
        report.duplicates += 1  # 남는 쪽에 같은 공고가 있음 (D-048)
        return
    if rejudge and public is not None:
        if not _same_version(public, notice):
            if not _close_public_by_date(public, sink, today, report):
                report.skipped += 1
            return
        if previous is not None and notice["publication_status"] == "published":
            notices[key] = _rejudge_public(notice, previous, public, sink, today, report)
            return
    _publish(notice, issues, known, report)
    notices[key] = notice


_CARRIED = ("last_collected_at", "last_verified_at", "poster_url")  # 원문을 다시 수집하면 공고 버전 없이 바뀌는 칸 (D-006·D-069)


def _rejudge_public(notice: dict, previous: dict, public: dict, sink: NoticeSink, today: date, report: BatchReport) -> dict:
    """제한된 재판정(같은 원문·분석 버전)에서 공개본을 문서 전체가 아니라 필요한 칸만 고친다 (D-074). 로컬에 둘 공고를 돌려준다.

    - 상태: 공개본 자신의 상태·날짜로 판단해 open·unknown이 끝났으면 lifecycle_status=closed와 changed_fields만 쓴다.
      closed·removed는 다시 열거나 덮지 않는다(원문 기록이 삭제 확정이면 removed)
    - 포스터·확인 시각: 이번 수집으로 원문 기록이 바뀐 칸(로컬 기록 대비)만 넘긴다. 공개본에만 있는 값(포스터 채우기 등)은 그대로
    로컬은 공개본 상태에 맞춘다.
    """
    updates = {k: notice.get(k) for k in _CARRIED if notice.get(k) != previous.get(k) and notice.get(k) != public.get(k)}
    before = public.get("lifecycle_status")
    status = before
    if notice["lifecycle_status"] == "removed":
        status = "removed"
    elif before in ("open", "unknown"):
        try:
            if closed_by_date(public, today) is not None:
                status = "closed"
        except (KeyError, TypeError, ValueError):
            pass
    if status != before:
        updates.update(lifecycle_status=status, changed_fields=["lifecycle_status"])
    if updates:
        sink.touch_public(public["notice_id"], updates)  # None인 poster_url은 칸 삭제
        report.published += 1
        report.closed_by_date += status == "closed" and status != before
    else:
        report.skipped += 1
    if status == notice["lifecycle_status"]:
        return notice
    return dict(notice, lifecycle_status=status, changed_fields=["lifecycle_status"])


def duplicate_to_take_down(key: str, notice: dict, notices: dict[str, dict], sink) -> bool:
    """notice가 같은 공고의 뒤쪽이라 게시하지 않거나 내려야 하면 True (D-048, 2026-11-29 보강).

    이미 게시된 뒤쪽은 남는 쪽이 게시돼 있을 때만 내린다(둘 다 안 보이는 순간을 만들지 않음). 게시 전인 뒤쪽은 그대로 게시하지 않는다.
    """
    winner = find_preferred_same(notice, notices, key)
    if winner is None:
        return False
    if sink.get_public(notice["notice_id"]) is None:
        return True
    return sink.get_public(notices[winner]["notice_id"]) is not None


def public_duplicate_to_take_down(key: str, public: dict, notices: dict[str, dict], sink) -> bool:
    """제한된 날짜 재판정(분석 없음)에서 공개본을 내려야 하면 True (D-048·D-074).

    로컬 기록이 아니라 지금 공개본 내용으로 본다. 로컬이 지난 버전이면 공개본은 제목·마감이 정정된 다른 공고일 수 있다.
    공개본이 남는 쪽(로컬 기록으로 찾음)의 공개본과도 같은 공고이고 남는 쪽 공개본이 진행 중으로 게시돼 있을 때만 내린다.
    판단할 수 없으면(칸이 모자람) 내리지 않는다.
    """
    try:
        winner = find_preferred_same(public, notices, key)
        if winner is None:
            return False
        winner_public = sink.get_public(notices[winner]["notice_id"])
        return (winner_public is not None and winner_public.get("lifecycle_status") not in _ENDED
                and same_notice(public, winner_public))
    except (KeyError, TypeError, ValueError, AttributeError):
        return False
