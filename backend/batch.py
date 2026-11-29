"""수집 배치 한 번 실행: 수집 → 파이프라인 → 분석·검증 → 게시 → 사라진 공고 확인 (M1 경로, D-006).

팀장 PC에서 3시간마다 실행한다. 게시 대상(NoticeSink)은 Firestore 또는 메모리로 바꿔 끼운다.
"""
from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field
from datetime import date

from backend.analysis import build_notice
from backend.analysis.external_match import find_preferred_same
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


def _publish(notice: dict, issues: list[str], sink: NoticeSink, report: BatchReport) -> None:
    outcome = publish(notice, issues, sink)
    if outcome is PublishOutcome.PUBLISHED:
        report.published += 1
    elif outcome is PublishOutcome.QUEUED:
        report.queued += 1
    else:
        report.skipped += 1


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
        if not raws or not raws[-1]["source_fields"].get("posted_date"):
            continue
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
    for raw in raws:
        report.collected += 1
        result = ingest(raw, store)
        report.outcomes[result.outcome.value] += 1
        if result.outcome is Outcome.REJECTED or result.key is None:
            continue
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
    return report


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


def _external_notice(key, store, sink, notices, today, analyzer, report: BatchReport) -> None:
    previous = notices.get(key)
    notice, issues = build_notice(store.get(key), today=today, previous=previous, analyzer=analyzer)
    notices[key] = notice
    if _past(notice, today) and (previous is None or _past(previous, today)) and sink.get_public(notice["notice_id"]) is None:
        report.held_past += 1  # 처음부터 끝난 공고(또는 공개본이 없는 끝난 공고)는 게시하지 않는다
        return
    if duplicate_to_take_down(key, notice, notices, sink):
        report.duplicates += 1  # 남는 쪽에 같은 공고가 있음 (D-048)
        sink.delete_public(notice["notice_id"])
        return
    _publish(notice, issues, sink, report)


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
