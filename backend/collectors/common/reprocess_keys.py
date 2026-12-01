"""선별 재처리: 키 목록의 공고만 지금 분석기로 다시 처리한다 (관심 분야 꼬리표 규칙 rule-0.18 반영용, D-063 재분석 금지의 예외 절차).

규칙 버전을 올려도 이미 게시된 공고는 다시 분석되지 않는다(교외는 새·바뀐 공고만, 학교는 목록 2페이지 안만). 이 도구는 팀장이 확인한
키만 저장된 원문 기록으로 다시 분석해 배치와 같은 경로로 게시한다. 출처 사이트에 요청하지 않고 원문 기록(pipeline/records.json)도 바꾸지 않는다.

세 단계 (모두 같은 data/local을 읽는다)

  1. 대상 고르기(읽기만): 게시 중·진행 중 공고의 저장된 원문에 지금 규칙을 다시 대어 interest_tags·related_roles·related_majors가
     달라지는 키를 고른다.
       uv run python -m backend.collectors.common.reprocess_keys --data-dir data/local --select --out <keys.txt>
  2. 미리보기(--dry-run): 키마다 지금 분석기로 다시 분석하고, 게시 대상에 쓸 일을 기록만 한다. notices.json·게시 대상은 바꾸지 않는다.
     키·버전·꼬리표·요약·지원 조건·마감·상태의 전후와 꼬리표 밖에서 바뀐 칸을 파일로 남긴다.
       uv run python -m backend.collectors.common.reprocess_keys --data-dir data/local --keys <keys.txt> --dry-run --out <preview.json>
  3. 적용(--apply): 팀장이 확인한 미리보기 파일만 받는다. 키마다 공고가 미리보기 때와 같은지 확인하고 다시 분석해서, 결과와 게시할 일이
     미리보기와 똑같을 때만 쓴다. 그 사이 공고가 바뀌었거나(마감·삭제·원문 버전·배치 재분석) 다시 분석한 결과가 다르면 쓰지 않고 보류하며
     새 차이를 결과 파일에 남긴다. 이미 적용된 키는 다시 쓰지 않는다.
       uv run python -m backend.collectors.common.reprocess_keys --data-dir data/local --apply <preview.json>

- 키 목록은 한 줄에 키 하나(빈 줄·'#' 줄 무시). 키가 100개를 넘으면 멈춘다(대량 재분석 금지). 넘기려면 --allow-over-limit.
- 경로: 명지 게시판(mjc_www_*)은 run_batch와 같은 build_notice → publish, 숭의·교외 출처는 _external_notice(끝난 공고·중복 처리 포함).
  알림톡·넘긴 글(mjc_kakao·user_share)은 다루지 않는다. 끝난 공고(closed·removed)와 게시되지 않은 공고는 대상이 아니다.
- 분석기: 배치와 같은 Gemma 보강(OllamaAnalyzer). --no-llm이면 규칙 분석만. 적용은 미리보기와 같은 분석기 버전이어야 한다.
- 게시 대상: GWITTIM_FIREBASE_PROJECT_ID가 있으면 Firestore, 없으면 메모리(로컬 사본 확인용, 아무 데도 쓰지 않음).
- **정기 배치와 동시에 돌리지 않는다.** 배치와 같은 notices.json을 읽고 쓴다. 그래서
  · data-dir에 잠금 파일(reprocess_keys.lock)을 만들어 이 도구끼리 겹치지 않게 하고,
  · data-dir에 batch.log가 있으면(= 정기 배치가 쓰는 폴더) 배치 시각(09:00·18:00 KST) 앞뒤와 마지막 배치 시작 90분 안에는 멈추고,
  · 적용 끝에 notices.json이 읽은 뒤 바뀌었으면 덮어쓰지 않고 결과를 따로 남긴 채 실패로 끝낸다.
- 결과는 한 줄 JSON과 파일. 미리보기 끝에 적용 명령을 출력한다.
"""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import re
import sys
from collections.abc import Iterable
from dataclasses import dataclass, field
from datetime import date, datetime, time, timedelta, timezone
from pathlib import Path

from backend.analysis import build_notice
from backend.analysis.external_match import EXTERNAL_PRIORITY, find_preferred_same
from backend.analysis.rules import Analyzer, RuleBasedAnalyzer
from backend.batch import BatchReport, _external_notice, _publish
from backend.publish import NoticeSink
from backend.sources import source_config

from .store import JsonFileStore, PipelineStore

KST = timezone(timedelta(hours=9), "Asia/Seoul")
MAX_KEYS = 100
TAG_FIELDS = ("interest_tags", "related_roles", "related_majors")
# 미리보기에 전후로 보이는 칸 (키·버전·꼬리표·요약·지원 조건·마감·상태)
SHOWN_FIELDS = (
    "notice_version", "analysis_version", *TAG_FIELDS, "category", "summary", "eligibility",
    "application_start", "application_deadline", "deadline_note", "activity_period",
    "lifecycle_status", "publication_status",
)
# 원문을 다시 확인한 시각 등 실행마다 바뀌는 칸: 같은 공고인지 비교할 때 뺀다
VOLATILE = ("last_collected_at", "last_verified_at", "changed_fields")
SCHOOL_BATCH_PREFIX = "mjc_www_"  # run_batch(build_notice → publish) 경로
EXTERNAL_PATH_SOURCES = {"sewu_www_notice", *EXTERNAL_PRIORITY}  # run_external(_external_notice) 경로
LOCK_NAME = "reprocess_keys.lock"
BATCH_HOURS = (9, 18)  # scripts/run_batch.ps1 (D-006)
BATCH_BEFORE = timedelta(minutes=15)
BATCH_AFTER = timedelta(minutes=90)  # 배치 전체 상한 60분 + 여유


class ReprocessError(Exception):
    """실행 전 조건이 맞지 않아 아무것도 하지 않고 멈춤."""


# ---------- 비교 ----------

def fingerprint(notice: dict | None) -> str | None:
    if notice is None:
        return None
    body = {k: v for k, v in notice.items() if k not in VOLATILE}
    return hashlib.sha256(json.dumps(body, ensure_ascii=False, sort_keys=True).encode("utf-8")).hexdigest()


def _plain(value):
    """근거 문구만 바뀐 것은 값 변경으로 세지 않는다 (build_notice의 changed_fields와 같은 기준)."""
    if isinstance(value, dict):
        return {k: _plain(v) for k, v in value.items() if k not in ("evidence", "unrestricted_evidence")}
    if isinstance(value, list):
        return [_plain(v) for v in value]
    return value


def diff_fields(before: dict | None, after: dict | None) -> dict[str, dict]:
    before, after = before or {}, after or {}
    keys = [k for k in SHOWN_FIELDS if k in before or k in after]
    keys += sorted(k for k in set(before) | set(after) if k not in SHOWN_FIELDS and k not in VOLATILE)
    return {k: {"before": before.get(k), "after": after.get(k)} for k in keys if _plain(before.get(k)) != _plain(after.get(k))}


def _shown(notice: dict) -> dict:
    return {k: notice.get(k) for k in SHOWN_FIELDS}


def _outside_tags(changes: dict) -> list[str]:
    return [k for k in changes if k not in TAG_FIELDS and k != "analysis_version"]


# ---------- 게시 기록 ----------

@dataclass
class RecordingSink:
    """쓰기를 기록만 하는 게시 대상. 읽기는 실제 대상에서 하되, 이번에 기록한 쓰기를 먼저 반영해 보인다."""

    inner: NoticeSink
    ops: list[dict] = field(default_factory=list)
    _overlay: dict[str, dict | None] = field(default_factory=dict)

    def get_public(self, notice_id):
        if notice_id in self._overlay:
            return self._overlay[notice_id]
        return self.inner.get_public(notice_id)

    def put_public(self, notice):
        self.ops.append({"op": "put_public", "notice_id": notice["notice_id"], "notice": copy.deepcopy(notice)})
        self._overlay[notice["notice_id"]] = notice

    def delete_public(self, notice_id):
        self.ops.append({"op": "delete_public", "notice_id": notice_id})
        self._overlay[notice_id] = None

    def touch_public(self, notice_id, fields):
        self.ops.append({"op": "touch_public", "notice_id": notice_id, "fields": copy.deepcopy(fields)})
        current = self.get_public(notice_id)
        if current is not None:
            merged = {**current, **fields}
            if "poster_url" in fields and fields["poster_url"] is None:
                merged.pop("poster_url", None)
            self._overlay[notice_id] = merged

    def put_review(self, notice, issues):
        self.ops.append({"op": "put_review", "notice_id": notice["notice_id"], "notice": copy.deepcopy(notice),
                         "issues": list(issues)})

    def delete_review(self, notice_id):
        self.ops.append({"op": "delete_review", "notice_id": notice_id})


def _replay(ops: Iterable[dict], sink: NoticeSink) -> None:
    for op in ops:
        kind = op["op"]
        if kind == "put_public":
            sink.put_public(op["notice"])
        elif kind == "delete_public":
            sink.delete_public(op["notice_id"])
        elif kind == "touch_public":
            sink.touch_public(op["notice_id"], op["fields"])
        elif kind == "put_review":
            sink.put_review(op["notice"], op["issues"])
        elif kind == "delete_review":
            sink.delete_review(op["notice_id"])
        else:  # pragma: no cover - 기록하는 쪽과 같은 이름만 쓴다
            raise ValueError(kind)


def _op_shape(ops: list[dict]) -> list[list[str]]:
    """미리보기와 적용의 쓰기 비교용: 무엇을 어느 공고에. 공개본 내용은 결과 지문으로 따로 비교한다."""
    return [[op["op"], op["notice_id"]] for op in ops if op["op"] != "touch_public" or set(op["fields"]) - set(VOLATILE)]


# ---------- 대상 판단 ----------

def path_for(key: str) -> str | None:
    source_id = key.split(":", 1)[0]
    if source_id.startswith(SCHOOL_BATCH_PREFIX):
        return "school_board"
    if source_id in EXTERNAL_PATH_SOURCES:
        return "external"
    return None  # 알림톡·넘긴 글 등: 다루지 않음


def is_live(notice: dict) -> bool:
    return notice.get("publication_status") == "published" and notice.get("lifecycle_status") not in ("closed", "removed")


def _skip_reason(key: str, notices: dict, store: PipelineStore) -> str | None:
    if path_for(key) is None:
        return "unsupported_source"
    if key not in notices:
        return "not_in_notices"
    if store.get(key) is None:
        return "no_record"
    if not is_live(notices[key]):
        return "not_live"  # 끝난 공고·게시되지 않은 공고는 대상이 아님
    return None


def load_keys(path: Path) -> list[str]:
    keys: list[str] = []
    for line in Path(path).read_text(encoding="utf-8-sig").splitlines():
        line = line.strip()
        if line and not line.startswith("#") and line not in keys:
            keys.append(line)
    return keys


def check_limit(count: int, allow_over_limit: bool) -> None:
    if count > MAX_KEYS and not allow_over_limit:
        raise ReprocessError(f"키 {count}개: 상한 {MAX_KEYS}개를 넘습니다(대량 재분석 금지). 나눠 돌리거나 --allow-over-limit")


# ---------- 1. 대상 고르기 ----------

def select_candidates(notices: dict[str, dict], store: PipelineStore) -> list[dict]:
    """게시 중·진행 중 공고 중 지금 규칙의 꼬리표가 게시본과 다른 것. 읽기만 한다 (꼬리표는 규칙만으로 붙는다)."""
    rules = RuleBasedAnalyzer()
    out = []
    for key, notice in notices.items():
        if _skip_reason(key, notices, store):
            continue
        raw = store.get(key).raw
        fields = rules.analyze(raw, source_config(raw["source_id"]))
        changes = {f: {"before": notice.get(f) or [], "after": fields[f]} for f in TAG_FIELDS
                   if sorted(notice.get(f) or []) != sorted(fields[f])}
        if not changes:
            continue
        out.append({
            "key": key,
            "title": notice.get("title"),
            "analysis_version": notice.get("analysis_version"),
            "lifecycle_status": notice.get("lifecycle_status"),
            "duplicate_of": find_preferred_same(notice, notices, key),
            "changes": changes,
        })
    return out


# ---------- 2. 미리보기 ----------

def _run(key: str, *, store, rec: RecordingSink, scratch: dict, today, analyzer) -> tuple[dict, list[dict], str]:
    """배치와 같은 경로로 한 공고를 처리한다. 쓰기는 rec에 기록만 하고 scratch[key]를 새 공고로 바꾼다.
    (새 공고, 이번 키의 쓰기, 결과 이름)."""
    start = len(rec.ops)
    report = BatchReport()
    if path_for(key) == "school_board":
        notice, issues = build_notice(store.get(key), today=today, previous=scratch[key], analyzer=analyzer)
        scratch[key] = notice
        _publish(notice, issues, rec, report)
    else:
        _external_notice(key, store, rec, scratch, today, analyzer, report)
    if report.held_past:
        outcome = "held_past"
    elif report.duplicates:
        outcome = "duplicate_down"
    elif report.queued:
        outcome = "review_pending"
    elif report.published:
        outcome = "published"
    else:
        outcome = "unchanged_public"
    return scratch[key], rec.ops[start:], outcome


def _plan(key: str, *, store, sink, notices, today, analyzer) -> tuple[dict, list[dict], str]:
    """지금 상태에서 한 공고만 처리해 보고 아무것도 쓰지 않는다."""
    return _run(key, store=store, rec=RecordingSink(sink), scratch=dict(notices), today=today, analyzer=analyzer)


def preview(
    keys: list[str],
    *,
    store: PipelineStore,
    sink: NoticeSink,
    notices: dict[str, dict],
    today: date,
    analyzer: Analyzer | None,
    allow_over_limit: bool = False,
) -> dict:
    """키마다 다시 분석한 결과와 게시할 일을 기록한다. notices·sink·store는 바꾸지 않는다."""
    check_limit(len(keys), allow_over_limit)
    analyzer = analyzer or RuleBasedAnalyzer()
    entries = []
    # 적용은 키를 차례로 쓰므로 앞 키의 결과가 뒤 키의 판단(중복 공고의 남는 쪽 등)에 영향을 준다.
    # 미리보기도 같은 순서로, 앞 키의 결과와 쓰기를 반영한 모의 상태에서 계산한다 (원본은 바꾸지 않음)
    sim_notices, sim_sink = dict(notices), RecordingSink(sink)
    for key in keys:
        reason = _skip_reason(key, sim_notices, store)
        if reason:
            entries.append({"key": key, "status": "skipped", "reason": reason,
                            "title": (notices.get(key) or {}).get("title")})
            continue
        before = sim_notices[key]
        state = (dict(sim_notices), len(sim_sink.ops), dict(sim_sink._overlay))
        try:
            after, ops, outcome = _run(key, store=store, rec=sim_sink, scratch=sim_notices, today=today, analyzer=analyzer)
        except Exception as e:  # 한 건 실패로 전체를 멈추지 않는다 (모의 상태도 되돌린다)
            sim_notices.clear()
            sim_notices.update(state[0])
            del sim_sink.ops[state[1]:]
            sim_sink._overlay = state[2]
            entries.append({"key": key, "status": "failed", "error": f"{type(e).__name__}: {e}"[:300]})
            continue
        changes = diff_fields(before, after)
        entries.append({
            "key": key,
            "title": after.get("title"),
            "path": path_for(key),
            "status": "planned" if changes or _op_shape(ops) else "unchanged",
            "record_notice_version": store.get(key).notice_version,
            "before_fingerprint": fingerprint(before),
            "after_fingerprint": fingerprint(after),
            "outcome": outcome,
            "writes": _op_shape(ops),
            "before": _shown(before),
            "changes": changes,
            "tag_changes": [k for k in TAG_FIELDS if k in changes],
            "changed_outside_tags": _outside_tags(changes),
            "after": after,
        })
    return {
        "kind": "reprocess_preview",
        "created_at": datetime.now(KST).isoformat(timespec="seconds"),
        "today": today.isoformat(),
        "analyzer_version": analyzer.version,
        "max_keys": MAX_KEYS,
        "keys": keys,
        "entries": entries,
        "counts": _counts(entries),
    }


def _counts(entries: list[dict]) -> dict:
    out: dict[str, int] = {}
    for e in entries:
        out[e["status"]] = out.get(e["status"], 0) + 1
    out["tag_changed"] = sum(bool(e.get("tag_changes")) for e in entries)
    out["changed_outside_tags"] = sum(bool(e.get("changed_outside_tags")) for e in entries)
    return out


# ---------- 3. 적용 ----------

def apply_preview(
    doc: dict,
    *,
    store: PipelineStore,
    sink: NoticeSink,
    notices: dict[str, dict],
    today: date,
    analyzer: Analyzer | None,
    allow_over_limit: bool = False,
) -> dict:
    """미리보기와 똑같이 나오는 키만 쓴다. 바뀐 키는 보류하고 새 차이를 남긴다. notices는 적용한 키만 갱신된다."""
    if doc.get("kind") != "reprocess_preview":
        raise ReprocessError("미리보기 파일이 아닙니다")
    analyzer = analyzer or RuleBasedAnalyzer()
    if doc["analyzer_version"] != analyzer.version:
        raise ReprocessError(f"분석기 버전이 미리보기({doc['analyzer_version']})와 다릅니다({analyzer.version})")
    planned = [e for e in doc["entries"] if e["status"] == "planned"]
    check_limit(len(doc["keys"]), allow_over_limit)
    results = []
    for e in planned:
        key = e["key"]
        current = notices.get(key)
        record = store.get(key)
        if current is None or record is None:
            results.append({"key": key, "status": "held", "reason": "missing"})
            continue
        if fingerprint(current) == e["after_fingerprint"]:
            results.append({"key": key, "status": "already_applied"})
            continue
        reason = None
        if fingerprint(current) != e["before_fingerprint"]:
            reason = "notice_changed_since_preview"  # 배치가 마감·삭제·재분석·포스터 등을 바꿈
        elif record.notice_version != e["record_notice_version"]:
            reason = "record_changed_since_preview"
        elif _skip_reason(key, notices, store):
            reason = _skip_reason(key, notices, store)
        if reason:
            held = {"key": key, "status": "held", "reason": reason,
                    "since_preview": diff_fields(e["before"], _shown(current))}
            if not _skip_reason(key, notices, store):
                try:  # 지금 상태로 다시 처리하면 어떻게 되는지(쓰지 않음). 팀장이 새 미리보기로 다시 확인한다
                    after, _, _ = _plan(key, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer)
                    held["new_diff"] = diff_fields(current, after)
                except Exception as ex:
                    held["new_diff_error"] = f"{type(ex).__name__}: {ex}"[:300]
            results.append(held)
            continue
        try:
            after, ops, outcome = _plan(key, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer)
        except Exception as ex:
            results.append({"key": key, "status": "failed", "error": f"{type(ex).__name__}: {ex}"[:300]})
            continue
        if fingerprint(after) != e["after_fingerprint"] or _op_shape(ops) != e["writes"]:
            results.append({"key": key, "status": "held", "reason": "result_differs_from_preview",
                            "vs_preview": diff_fields(e["after"], after), "writes_now": _op_shape(ops),
                            "writes_preview": e["writes"], "new_diff": diff_fields(current, after)})
            continue
        _replay(ops, sink)
        notices[key] = after
        results.append({"key": key, "status": "applied", "outcome": outcome})
    counts: dict[str, int] = {}
    for r in results:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    return {"kind": "reprocess_apply", "applied_at": datetime.now(KST).isoformat(timespec="seconds"),
            "today": today.isoformat(), "analyzer_version": analyzer.version, "results": results, "counts": counts}


# ---------- 동시 실행 막기 ----------

def batch_guard(data_dir: Path, now: datetime) -> None:
    """정기 배치가 쓰는 폴더(batch.log가 있음)면 배치 시각 앞뒤와 마지막 배치 시작 90분 안에는 멈춘다."""
    log = data_dir / "batch.log"
    if not log.exists():
        return
    now = now.astimezone(KST)
    for hour in BATCH_HOURS:
        start = datetime.combine(now.date(), time(hour), KST)
        if start - BATCH_BEFORE <= now < start + BATCH_AFTER:
            raise ReprocessError(f"정기 배치 시간({hour:02d}:00 KST 앞뒤)입니다. 배치가 끝난 뒤 다시 실행하세요")
    last = None
    with log.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            if m := re.match(r"=== (\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})", line):
                last = m.group(1)
    if last:
        started = datetime.fromisoformat(last).replace(tzinfo=KST)
        if now - started < BATCH_AFTER:
            raise ReprocessError(f"마지막 배치가 {last}에 시작했습니다(90분 안). 배치가 끝난 뒤 다시 실행하세요")


class DataDirLock:
    def __init__(self, data_dir: Path) -> None:
        self.path = data_dir / LOCK_NAME
        self.fd: int | None = None

    def __enter__(self):
        try:
            self.fd = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        except FileExistsError:
            raise ReprocessError(f"{self.path}가 있습니다: 다른 재처리가 실행 중이거나 비정상 종료됨(확인 뒤 지우세요)") from None
        os.write(self.fd, f"{os.getpid()} {datetime.now(KST).isoformat(timespec='seconds')}\n".encode())
        return self

    def __exit__(self, *exc):
        if self.fd is not None:
            os.close(self.fd)
        self.path.unlink(missing_ok=True)


# ---------- 실행 ----------

def _sha(path: Path) -> str | None:
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None


def _write_json(path: Path, doc) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    tmp.replace(path)


def _sink():
    project = os.environ.get("GWITTIM_FIREBASE_PROJECT_ID")
    if project:
        from backend.firebase_store import FirestoreSink, init_app

        return FirestoreSink(init_app(project)), f"firestore:{project}"
    from backend.publish import InMemorySink

    return InMemorySink(), "memory"


def _analyzer(args):
    if args.no_llm:
        return RuleBasedAnalyzer()
    from backend.analysis.llm import OllamaAnalyzer

    return OllamaAnalyzer(args.ollama_model)


def _unload(analyzer) -> bool:
    used = bool(getattr(analyzer, "llm_analyzed", 0) or getattr(analyzer, "llm_failed", 0))
    return analyzer.unload() if used else False


def _cmd(*parts: str) -> str:
    quoted = [f'"{p}"' if " " in p else p for p in parts]
    return "uv run python -m backend.collectors.common.reprocess_keys " + " ".join(quoted)


def _now() -> datetime:
    return datetime.now(KST)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="backend.collectors.common.reprocess_keys", description="키 목록의 공고만 다시 처리")
    ap.add_argument("--data-dir", type=Path, default=Path("data/local"))
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--select", action="store_true", help="대상 고르기(읽기만): 꼬리표가 달라지는 게시 중·진행 중 공고")
    mode.add_argument("--dry-run", action="store_true", help="미리보기: --keys의 공고를 다시 분석하고 쓰지 않음")
    mode.add_argument("--apply", type=Path, metavar="PREVIEW", help="적용: 미리보기 파일과 똑같이 나오는 키만 씀")
    ap.add_argument("--keys", type=Path, help="키 목록 파일(한 줄에 하나). --dry-run에 필요")
    ap.add_argument("--out", type=Path, help="결과 파일. 기본은 <data-dir>/reprocess/ 아래 시각 이름")
    ap.add_argument("--today", type=date.fromisoformat, help="기준 날짜(YYYY-MM-DD, KST). 미리보기 재현용으로만, 적용에는 못 씀")
    ap.add_argument("--allow-over-limit", action="store_true", help=f"키 {MAX_KEYS}개 상한을 넘겨 실행")
    ap.add_argument("--ollama-model", default="gemma4:12b")
    ap.add_argument("--no-llm", action="store_true", help="규칙 분석만 사용")
    args = ap.parse_args(argv)

    if args.dry_run and not args.keys:
        ap.error("--dry-run에는 --keys가 필요합니다")
    if args.apply and args.today:
        ap.error("--today는 미리보기에만 씁니다(적용은 오늘 날짜)")

    now = _now()
    stamp = now.strftime("%Y%m%d-%H%M%S")
    data_dir: Path = args.data_dir
    notices_path = data_dir / "notices.json"
    try:
        batch_guard(data_dir, now)
        with DataDirLock(data_dir):
            loaded_sha = _sha(notices_path)
            notices = json.loads(notices_path.read_text(encoding="utf-8")) if notices_path.exists() else {}
            store = JsonFileStore(data_dir / "pipeline")
            today = args.today or now.date()

            if args.select:
                cands = select_candidates(notices, store)
                out = args.out or data_dir / "reprocess" / f"keys-{stamp}.txt"
                out.parent.mkdir(parents=True, exist_ok=True)
                out.write_text("".join(c["key"] + "\n" for c in cands), encoding="utf-8")
                detail = out.with_suffix(".candidates.json")
                _write_json(detail, {"kind": "reprocess_candidates", "created_at": now.isoformat(timespec="seconds"),
                                     "candidates": cands})
                summary = {"stage": "reprocess_select", "candidates": len(cands),
                           "after_dedup": sum(c["duplicate_of"] is None for c in cands),
                           "keys_file": str(out), "detail_file": str(detail),
                           "next": _cmd("--data-dir", str(data_dir), "--keys", str(out), "--dry-run")}
                print(json.dumps(summary, ensure_ascii=False))
                return 0

            sink, sink_name = _sink()
            analyzer = _analyzer(args)
            if args.dry_run:
                keys = load_keys(args.keys)
                doc = preview(keys, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer,
                              allow_over_limit=args.allow_over_limit)
                doc.update(data_dir=str(data_dir), sink=sink_name, notices_sha256=loaded_sha)
                out = args.out or data_dir / "reprocess" / f"preview-{stamp}.json"
                _write_json(out, doc)
                unloaded = _unload(analyzer)
                if _sha(notices_path) != loaded_sha:
                    raise ReprocessError("미리보기 중 notices.json이 바뀌었습니다(배치와 겹침). 다시 실행하세요")
                print(json.dumps({"stage": "reprocess_preview", "sink": sink_name, "analyzer": analyzer.version,
                                  "today": doc["today"], "llm_unloaded": unloaded, **doc["counts"],
                                  "preview_file": str(out),
                                  "apply": _cmd("--data-dir", str(data_dir), "--apply", str(out))}, ensure_ascii=False))
                return 0

            doc = json.loads(args.apply.read_text(encoding="utf-8"))
            # 팀장이 본 미리보기와 같은 데이터·게시 대상에만 적용한다 (메모리로 본 미리보기를 Firestore에 쓰지 않음)
            if doc.get("sink") != sink_name:
                raise ReprocessError(f"게시 대상이 미리보기({doc.get('sink')})와 다릅니다({sink_name})")
            if Path(doc.get("data_dir", "")).resolve() != data_dir.resolve():
                raise ReprocessError(f"데이터 폴더가 미리보기({doc.get('data_dir')})와 다릅니다({data_dir})")
            result = apply_preview(doc, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer,
                                   allow_over_limit=args.allow_over_limit)
            result.update(preview_file=str(args.apply), sink=sink_name)
            out = args.out or data_dir / "reprocess" / f"apply-{stamp}.json"
            unloaded = _unload(analyzer)
            if _sha(notices_path) != loaded_sha:
                # 배치가 그 사이 notices.json을 썼다: 덮어쓰지 않는다. 게시 대상에 쓴 키는 결과 파일에 있다
                result["notices_json"] = "not_saved_changed_during_run"
                _write_json(out, result)
                raise ReprocessError(f"적용 중 notices.json이 바뀌어 저장하지 않았습니다. 결과: {out}")
            if result["counts"].get("applied"):
                _write_json(notices_path, notices)
            result["notices_json"] = "saved" if result["counts"].get("applied") else "unchanged"
            _write_json(out, result)
            print(json.dumps({"stage": "reprocess_apply", "sink": sink_name, "analyzer": analyzer.version,
                              "llm_unloaded": unloaded, **result["counts"], "result_file": str(out)}, ensure_ascii=False))
            return 0
    except ReprocessError as e:
        print(json.dumps({"stage": "reprocess", "error": str(e)}, ensure_ascii=False))
        return 2


if __name__ == "__main__":
    sys.exit(main())
