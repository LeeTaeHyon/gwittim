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
- 지금 공개본도 본다: 공개본이 없거나(운영자가 내림·중복으로 내려감), 끝났거나(closed·removed·오늘 기준 마감 지남), 로컬과
  원문 버전·마감·모집 상태가 어긋나면(공개본이 더 최신일 수 있음) 미리보기에서 빼고 쓰지 않는다. 꼬리표만 고치는 도구라
  공고를 새로 게시·재개하거나 닫거나 내리지 않는다(닫기·중복 정리는 정기 배치, D-074·D-048): 다시 분석한 결과가 closed·removed이거나
  공개본을 내리게 되면(같은 공고의 뒤쪽, 검증 실패) 그 키도 뺀다. 꼬리표 세 칸이 그대로인 키, 로컬 기록이 다른 공고를 가리키는
  키(공고 ID가 키와 안 맞음)도 뺀다.
- 원문을 다시 받지 않으므로 포스터·원문 확인 시각·변경 이력(changed_fields)은 지금 공개본 값을 그대로 둔다(로컬도 맞추되,
  로컬 확인 시각이 더 최신이면 로컬은 되돌리지 않음). 로컬·원문 포스터가 달라도 이전 분석을 재사용하지 않고 다시 분석한다. 미리보기는 로컬 전후(changes)와
  공개본 전후(public_changes)를 함께 남기고, 공개본에서 바뀌는 칸이 로컬 전후에 없으면(원문 근거 문구까지 비교) 그 키를 뺀다.
  적용은 미리보기 항목이 키 목록과 맞고 게시 대상 이름이 같을 때만(에뮬레이터는 운영과 다른 이름). 키마다 쓰기 직전에
  날짜(자정)·배치 시간을 다시 보고, 쓰기 트랜잭션 안에서도 날짜를 다시 본다. 적용 때 다시 계산한 공개본 전후가 승인된 미리보기와 다르면 보류한다. 쓰기 트랜잭션은 공개본의 원문 확인 시각도 방금 읽은
  값 그대로일 때만 쓴다(그 사이 배치가 갱신했으면 보류). 게시가 끝난 키를 로컬만 마무리할 때도 더 최신 확인 시각은 되돌리지 않는다.
- 분석기: 배치와 같은 Gemma 보강(OllamaAnalyzer). --no-llm이면 규칙 분석만. 적용은 미리보기와 같은 분석기 버전이어야 한다.
- 게시 대상: GWITTIM_FIREBASE_PROJECT_ID가 있으면 Firestore, 없으면 메모리(로컬 사본 확인용, 게시 중인 로컬 기록을 공개본으로
  두고 시작, 아무 데도 쓰지 않음).
- **정기 배치와 동시에 돌리지 않는다.** 배치와 같은 notices.json을 읽고 쓴다. 그래서
  · data-dir의 잠금 파일(data.lock)을 scripts/run_batch.ps1과 함께 쓴다. 배치가 쥐고 있으면 시작하지 않고, 이 도구가 쥐고 있으면
    배치가 기다린다. OS 잠금이라 프로세스가 끝나면 풀린다.
  · data-dir에 batch.log가 있으면(= 정기 배치가 쓰는 폴더) 배치 시각(09:00·18:00 KST) 15분 전부터 90분 뒤까지와 마지막 배치 시작
    90분 안에는 시작하지 않고, 실행 중에도 키마다 다시 확인해 그 시간이 되면 멈춘다.
  · 적용은 키마다 notices.json을 저장하고 진행 기록(reprocess/journal-*.json)을 남긴다. notices.json이 그 사이 바뀌었으면 덮어쓰지
    않고 멈춘다. 게시 대상에 쓰다가 멈춘 키는 같은 미리보기로 다시 적용하면 같은 쓰기를 마저 하고 notices.json을 맞춘다.
  · 미리보기 때 공개본(게시 대상의 문서) 지문을 남기고, 적용 직전 공개본이 달라졌으면(수동 삭제 등) 쓰지 않고 보류한다.
- 결과 파일이 notices.json·pipeline/ 아래·입력 파일 등 원본과 겹치거나 이 도구가 만들지 않은 기존 파일이면 쓰기 전에 거부한다.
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
from collections.abc import Callable, Iterable
from dataclasses import dataclass, field
from datetime import date, datetime, time, timedelta, timezone
from pathlib import Path

from backend.analysis import build_notice, closed_by_date, notice_id_for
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
# 재처리는 원문을 다시 받지 않으므로 지금 공개본 값을 그대로 두는 칸 (공개본에만 채운 포스터·출처 스위치로 뺀 포스터(D-069),
# 원문 확인 시각, 마지막 버전의 변경 이력 changed_fields: 꼬리표 정정은 앱의 '달라진 것'에 새 변경으로 올리지 않는다)
KEEP_PUBLIC = ("poster_url", "last_collected_at", "last_verified_at", "changed_fields")
# 지문에서 빠지는 칸이라 쓰기 트랜잭션에서 방금 읽은 값 그대로인지 따로 본다
CHECK_TIMES = ("last_collected_at", "last_verified_at", "changed_fields")
SCHOOL_BATCH_PREFIX = "mjc_www_"  # run_batch(build_notice → publish) 경로
EXTERNAL_PATH_SOURCES = {"sewu_www_notice", *EXTERNAL_PRIORITY}  # run_external(_external_notice) 경로
LOCK_NAME = "data.lock"  # scripts/run_batch.ps1과 같은 잠금 파일 (OS 잠금이라 프로세스가 끝나면 풀림)
PREVIEW_FORMAT = 9  # 9: 공개본 쓰기가 없는 키는 꼬리표가 이미 맞는 것으로 보고 제외. 8: 공개본 꼬리표가 이미 새 규칙과 같으면 제외. 7: 꼬리표가 그대로인 키 제외, 키·공고 ID 일치 확인, 공개본 칸 있음·없음 구분. 6: 공고를 내리는 키 제외, changed_fields 공개본 값 유지, 원문과 포스터가 달라도 다시 분석. 5: 공개본 비교에 원문 근거 문구 포함, 적용 때 공개본 전후가 미리보기와 같아야 함. 4: 포스터·확인 시각은 공개본 값 유지, 공개본 기준 전후(public_changes), 다시 분석해 닫히는 공고 제외. 3:공개본이 없거나 끝났거나 로컬과 어긋난 공고는 미리보기에서 제외(public_hold). 2: 공개본 지문(public_fingerprint)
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


def diff_fields(before: dict | None, after: dict | None, *, strict: bool = False) -> dict[str, dict]:
    """칸별 전후. strict면 원문 근거(evidence·unrestricted_evidence)만 다른 것도 변경으로 센다(공개본 덮어쓰기 확인용)."""
    before, after = before or {}, after or {}
    keys = [k for k in SHOWN_FIELDS if k in before or k in after]
    keys += sorted(k for k in set(before) | set(after) if k not in SHOWN_FIELDS and k not in VOLATILE)
    if strict:  # 칸이 없음과 null도 다르게 본다(공개본의 칸을 지우거나 새로 만드는 것도 변경)
        changed = [k for k in keys if (k in before, before.get(k)) != (k in after, after.get(k))]
    else:
        changed = [k for k in keys if _plain(before.get(k)) != _plain(after.get(k))]
    return {k: {"before": before.get(k), "after": after.get(k)} for k in changed}


def _check_times(public: dict | None) -> dict | None:
    # 칸이 없음과 null도 다르게 본다(그 사이 다른 작성자가 칸을 새로 만들었으면 감지)
    return None if public is None else {k: [k in public, public.get(k)] for k in CHECK_TIMES}


def _canon(value) -> str:
    """미리보기 파일(JSON)과 지금 계산한 값을 같은 모양으로 비교한다."""
    return json.dumps(value, ensure_ascii=False, sort_keys=True)


def _when(value: str):
    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except (AttributeError, ValueError):
        return None


def _with_newer_times(after: dict, current: dict) -> dict:
    """after의 원문 확인 시각이 current(지금 로컬)보다 오래됐으면 current 값을 둔다."""
    out = dict(after)
    for k in ("last_collected_at", "last_verified_at"):
        new, cur = _when(after.get(k)), _when(current.get(k))
        if cur is not None and (new is None or cur > new):
            out[k] = current[k]
    return out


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
    if notices[key].get("notice_id") != notice_id_for(key) or store.get(key).key != key:
        return "key_mismatch"  # 로컬 기록이 다른 공고를 가리킴: 목록 밖 공고에 쓰지 않는다
    if not is_live(notices[key]):
        return "not_live"  # 끝난 공고·게시되지 않은 공고는 대상이 아님
    return None


def public_hold(local: dict, public: dict | None, record_version, today: date) -> str | None:
    """지금 공개본이 재처리해도 되는 상태가 아니면 그 이유. 이 도구는 꼬리표를 고칠 뿐 공고를 새로 게시·재개하거나 닫지 않는다.

    - 공개본이 없음: 운영자가 내렸거나 같은 공고라 내려간 공고. 다시 게시하지 않는다
    - 공개본이 끝남(closed·removed, 또는 오늘 기준 마감이 지남): 닫기는 정기 배치(D-074)가 한다
    - 공개본이 로컬과 어긋남(원문 버전·마감·모집 상태): 공개본이 더 최신일 수 있어(마감 연장 v2 등) 로컬 기준으로 덮지 않는다
    """
    if public is None:
        return "public_missing"
    if public.get("lifecycle_status") not in ("open", "unknown"):
        return "public_ended"
    try:
        if closed_by_date(public, today) is not None:
            return "public_past_deadline"
    except (KeyError, TypeError, ValueError):
        return "public_unreadable"
    if public.get("notice_version") != local.get("notice_version") or public.get("notice_version") != record_version:
        return "public_version_mismatch"
    if _plain(public.get("application_deadline")) != _plain(local.get("application_deadline")):
        return "public_deadline_mismatch"
    if public.get("lifecycle_status") != local.get("lifecycle_status"):
        return "public_status_mismatch"
    return None


def _public_shown(public: dict | None) -> dict | None:
    if public is None:
        return None
    return {k: public.get(k) for k in ("notice_version", "analysis_version", "lifecycle_status", "application_deadline")}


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

def _keep_public(notice: dict, public: dict, *, for_public: bool = False) -> dict:
    """KEEP_PUBLIC 칸을 지금 공개본 값으로. 공개본에 없는 칸은 공개본에 쓸 때는 빼고(칸을 새로 만들지 않음),
    로컬에는 포스터만 뺀다(로컬 확인 시각·변경 이력은 로컬 값)."""
    out = dict(notice)
    for k in KEEP_PUBLIC:
        if k in public:
            out[k] = public[k]
        elif for_public or k == "poster_url":
            out.pop(k, None)
    return out


@dataclass
class Plan:
    after: dict  # 로컬에 둘 새 공고
    ops: list[dict]  # 이번 키의 쓰기
    outcome: str
    public_before: dict | None
    public_after: dict | None
    public_changes: dict  # 공개본 기준 전후 (로컬 전후인 changes와 따로 본다)


def _run(key: str, *, store, rec: RecordingSink, scratch: dict, today, analyzer) -> Plan:
    """배치와 같은 경로로 한 공고를 처리한다. 쓰기는 rec에 기록만 하고 scratch[key]를 새 공고로 바꾼다.

    재처리는 원문을 다시 받지 않으므로 포스터·원문 확인 시각(KEEP_PUBLIC)은 지금 공개본 값을 그대로 둔다(공개본에만 채운
    포스터, 출처 스위치로 뺀 포스터 등). 로컬 새 공고도 같은 값으로 맞춘다."""
    start = len(rec.ops)
    nid = scratch[key]["notice_id"]
    public0 = copy.deepcopy(rec.get_public(nid))
    # build_notice는 이전 공고와 원문의 포스터가 다르면 이전 분석을 그대로 쓴다(포스터만 바뀐 재수집용). 재처리는 다시 분석해야
    # 하므로 비교용 이전 공고의 포스터를 원문 값에 맞춘다. 결과 포스터는 아래에서 공개본 값으로 둔다
    poster = store.get(key).raw["source_fields"].get("poster_url")
    if scratch[key].get("poster_url") != poster:
        prev = {k: v for k, v in scratch[key].items() if k != "poster_url"}
        scratch[key] = {**prev, "poster_url": poster} if poster else prev
    report = BatchReport()
    if path_for(key) == "school_board":
        notice, issues = build_notice(store.get(key), today=today, previous=scratch[key], analyzer=analyzer)
        scratch[key] = notice
        _publish(notice, issues, rec, report)
    else:
        _external_notice(key, store, rec, scratch, today, analyzer, report)
    ops = rec.ops[start:]
    if public0 is not None:
        scratch[key] = _keep_public(scratch[key], public0)
        kept = []
        for op in ops:
            if op["notice_id"] == nid and op["op"] == "put_public":
                op = dict(op, notice=_keep_public(op["notice"], public0, for_public=True))
            elif op["notice_id"] == nid and op["op"] == "touch_public":
                fields = {k: v for k, v in op["fields"].items() if k not in KEEP_PUBLIC}
                if not fields:
                    continue  # 포스터·확인 시각만 바꾸던 쓰기: 공개본 값을 두므로 쓰지 않음
                op = dict(op, fields=fields)
            kept.append(op)
        rec.ops[start:] = ops = kept
        from backend.publish import InMemorySink

        replay = InMemorySink()
        replay.put_public(copy.deepcopy(public0))
        _replay([op for op in ops if op["notice_id"] == nid], replay)
        rec._overlay[nid] = replay.get_public(nid)
    public1 = rec.get_public(nid)
    if report.held_past:
        outcome = "held_past"
    elif report.duplicates:
        outcome = "duplicate_down"
    elif report.queued:
        outcome = "review_pending"
    elif report.published and ops:
        outcome = "published"
    else:
        outcome = "unchanged_public"
    return Plan(scratch[key], ops, outcome, public0, copy.deepcopy(public1), diff_fields(public0, public1, strict=True))


def _plan(key: str, *, store, sink, notices, today, analyzer) -> Plan:
    """지금 상태에서 한 공고만 처리해 보고 아무것도 쓰지 않는다."""
    return _run(key, store=store, rec=RecordingSink(sink), scratch=dict(notices), today=today, analyzer=analyzer)


def plan_hold(p: Plan, before: dict) -> str | None:
    """다시 처리한 결과를 쓰면 안 되는 이유. 미리보기·적용·재개가 같은 기준을 쓴다.

    - 다시 분석했더니 공고가 끝남(closed·removed, 예: 마감 미상이던 공고에서 지난 마감을 찾음): 닫기는 정기 배치(D-074)가 한다
    - 공개본을 내리게 됨(같은 공고의 뒤쪽이라 내림 D-048, 검증 실패로 검토 대기): 꼬리표만 고치는 도구라 공고를 내리지 않는다.
      중복 판정은 남는 쪽의 지금 공개본 상태까지 보는 정기 배치가 한다
    - 공개본에서 바뀌는 칸이 로컬 전후에 없는 칸: 공개본에만 있던 차이(원문 근거 문구 포함)를 로컬 값으로 덮게 되므로 쓰지 않는다.
      둘 다 근거까지 엄격히 비교한다
    """
    if p.after.get("lifecycle_status") in ("closed", "removed"):
        return "closes_on_reanalysis"
    if any(op["op"] == "delete_public" for op in p.ops) or p.public_after is None:
        return "would_unpublish"
    shown = diff_fields(before, p.after)
    if (shown or p.ops) and not any(f in shown for f in TAG_FIELDS):
        return "no_tag_change"  # 꼬리표가 그대로인 공고는 다시 쓰지 않는다(요약·분석 버전만 바뀌는 쓰기 없음, D-075 선별 기준)
    if (shown or p.ops) and not any(f in p.public_changes for f in TAG_FIELDS):
        # 공개본 꼬리표는 이미 새 규칙과 같다(예: 앞선 실행이 공개본에 쓰고 notices.json 저장만 실패): 공개본·완료 표시·로컬 모두
        # 쓰지 않는다. 같은 미리보기로 멈춘 키는 진행 기록으로 로컬만 마무리한다
        return "public_tags_already_current"
    local = diff_fields(before, p.after, strict=True)
    if [k for k in p.public_changes if k not in local]:
        return "public_differs_outside_preview"
    return None


def preview(
    keys: list[str],
    *,
    store: PipelineStore,
    sink: NoticeSink,
    notices: dict[str, dict],
    today: date,
    analyzer: Analyzer | None,
    allow_over_limit: bool = False,
    checkpoint: Callable[[], None] = lambda: None,
) -> dict:
    """키마다 다시 분석한 결과와 게시할 일을 기록한다. notices·sink·store는 바꾸지 않는다.
    checkpoint는 키마다 먼저 부른다(배치 시간이 되면 ReprocessError로 멈춤)."""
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
        checkpoint()
        before = sim_notices[key]
        public = sim_sink.get_public(before["notice_id"])
        hold = public_hold(before, public, store.get(key).notice_version, today)
        if hold:  # 공개본이 없거나 끝났거나 로컬과 어긋남: 로컬 기준으로 덮지 않는다
            entries.append({"key": key, "status": "skipped", "reason": hold, "title": before.get("title"),
                            "local": _public_shown(before), "public": _public_shown(public)})
            continue
        public_before = fingerprint(public)  # 적용 때 공개본이 이대로인지 본다
        state = (dict(sim_notices), len(sim_sink.ops), dict(sim_sink._overlay))

        def rollback():  # 쓰지 않을 키는 모의 상태도 되돌린다
            sim_notices.clear()
            sim_notices.update(state[0])
            del sim_sink.ops[state[1]:]
            sim_sink._overlay = state[2]

        try:
            p = _run(key, store=store, rec=sim_sink, scratch=sim_notices, today=today, analyzer=analyzer)
        except Exception as e:  # 한 건 실패로 전체를 멈추지 않는다
            rollback()
            entries.append({"key": key, "status": "failed", "error": f"{type(e).__name__}: {e}"[:300]})
            continue
        after, ops, outcome = p.after, p.ops, p.outcome
        changes = diff_fields(before, after)
        hold = plan_hold(p, before)
        if hold:  # 다시 분석하면 공고가 닫히거나, 미리보기에 안 보이는 공개본 변경이 생김
            rollback()
            entries.append({"key": key, "status": "skipped", "reason": hold, "title": after.get("title"),
                            "changes": changes, "public_changes": p.public_changes})
            continue
        entries.append({
            "key": key,
            "title": after.get("title"),
            "path": path_for(key),
            "status": "planned" if changes or _op_shape(ops) else "unchanged",
            "record_notice_version": store.get(key).notice_version,
            "before_fingerprint": fingerprint(before),
            "public_fingerprint": public_before,
            "after_fingerprint": fingerprint(after),
            "outcome": outcome,
            "writes": _op_shape(ops),
            "before": _shown(before),
            "changes": changes,
            "public_changes": p.public_changes,
            "tag_changes": [k for k in TAG_FIELDS if k in changes],
            "changed_outside_tags": _outside_tags(changes),
            "after": after,
        })
    return {
        "kind": "reprocess_preview",
        "format": PREVIEW_FORMAT,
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

class Journal:
    """키별 적용 진행 기록 (미리보기 파일 하나에 하나).

    writing: 새 공고·쓰기 묶음·쓰기 전 공개본 지문·완료 표시 ID를 남기고 게시 대상에 쓰는 중 → written: 게시 대상에 씀
    → done: notices.json까지 저장. aborted: 공개본이 달라 쓰지 않음. 게시 대상의 쓰기와 완료 표시(reprocess_marks)는
    트랜잭션 하나라, 다음 실행은 표시가 있으면 notices.json만 마무리하고, 없으면 처음 적용과 같은 확인(지금 날짜·공개본·
    다시 분석한 결과 = 미리보기)을 거쳐서만 쓴다.
    """

    def __init__(self, path: Path | None = None) -> None:
        self.path = path
        self.entries: dict[str, dict] = {}
        if path is not None and path.exists():
            self.entries = json.loads(path.read_text(encoding="utf-8"))["entries"]

    def get(self, key: str) -> dict | None:
        return self.entries.get(key)

    def mark(self, key: str, **fields) -> None:
        before = self.entries.get(key)
        self.entries[key] = {**(before or {}), **fields}
        if self.path is not None:
            try:
                _write_json(self.path, {"kind": "reprocess_journal", "entries": self.entries})
            except OSError as ex:  # 진행 기록을 못 남기면 더 쓰지 않는다(디스크 가득 참 등). 메모리 기록도 되돌린다
                if before is None:
                    self.entries.pop(key)
                else:
                    self.entries[key] = before
                raise ReprocessError(f"진행 기록 {self.path} 저장 실패로 멈춤({type(ex).__name__}: {ex})"[:300]) from ex


def _counts_of(results: list[dict]) -> dict:
    counts: dict[str, int] = {}
    for r in results:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    return counts


def apply_preview(
    doc: dict,
    *,
    store: PipelineStore,
    sink: NoticeSink,
    notices: dict[str, dict],
    today: date,
    analyzer: Analyzer | None,
    allow_over_limit: bool = False,
    journal: Journal | None = None,
    checkpoint: Callable[[], None] = lambda: None,
    save_notices: Callable[[], None] = lambda: None,
    guard: Callable[[], None] = lambda: None,
) -> dict:
    """미리보기와 똑같이 나오는 키만 쓴다. 바뀐 키는 보류하고 새 차이를 남긴다. notices는 적용한 키만 갱신된다.

    키마다: checkpoint()(배치 시간·notices.json 변경이면 ReprocessError로 멈춤) → 확인 → 진행 기록 'writing' → 게시 대상에
    공개본 확인과 함께 한 묶음으로 쓰기 → 'written' → notices 갱신·save_notices() → 'done'. 'done'인 키만 이미 적용으로 본다. 멈추면 남은 키는 not_run으로 남기고 결과를 돌려준다(stopped에 이유).
    """
    if doc.get("kind") != "reprocess_preview":
        raise ReprocessError("미리보기 파일이 아닙니다")
    if doc.get("format") != PREVIEW_FORMAT:
        raise ReprocessError("예전 형식의 미리보기입니다. 미리보기를 다시 만드세요")
    analyzer = analyzer or RuleBasedAnalyzer()
    if doc["analyzer_version"] != analyzer.version:
        raise ReprocessError(f"분석기 버전이 미리보기({doc['analyzer_version']})와 다릅니다({analyzer.version})")
    entry_keys = [e.get("key") for e in doc["entries"]]
    if len(entry_keys) != len(set(entry_keys)) or set(entry_keys) != set(doc["keys"])             or len(doc["keys"]) != len(set(doc["keys"])):
        raise ReprocessError("미리보기의 항목이 키 목록과 맞지 않습니다(중복이거나 목록 밖 키). 미리보기를 다시 만드세요")
    check_limit(max(len(doc["keys"]), len(entry_keys)), allow_over_limit)
    journal = journal or Journal()
    pid = preview_id(doc)
    planned = [e for e in doc["entries"] if e["status"] == "planned"]
    results: list[dict] = []
    stopped = None
    for i, e in enumerate(planned):
        try:
            checkpoint()
            results.append(_apply_one(e, pid=pid, store=store, sink=sink, notices=notices, today=today,
                                      analyzer=analyzer, journal=journal, save_notices=save_notices,
                                      checkpoint=checkpoint, guard=guard))
        except (ReprocessError, OSError) as ex:  # 멈춤 조건, 그리고 파일·연결 오류(디스크 가득 참 등)는 키 하나의 실패가 아님
            stopped = str(ex) if isinstance(ex, ReprocessError) else f"{type(ex).__name__}: {ex}"[:300]
            done = {r["key"] for r in results}
            for x in planned[i:]:
                if x["key"] in done:
                    continue
                writing = (journal.get(x["key"]) or {}).get("state") in ("writing", "written")
                results.append({"key": x["key"], "status": "interrupted" if writing else "not_run"})
            break
        except Exception as ex:  # 그 밖의 한 키 오류(기록 형식 등)로 나머지 키를 멈추지 않는다
            results.append({"key": e["key"], "status": "failed", "error": f"{type(ex).__name__}: {ex}"[:300]})
    return {"kind": "reprocess_apply", "applied_at": datetime.now(KST).isoformat(timespec="seconds"),
            "today": today.isoformat(), "analyzer_version": analyzer.version, "preview_id": pid, "results": results,
            "counts": _counts_of(results), "stopped": stopped}


def preview_id(doc: dict) -> str:
    """미리보기 내용으로 정한 ID (같은 미리보기면 같은 ID). 완료 표시 문서 이름에 쓴다."""
    body = json.dumps({"entries": doc["entries"], "today": doc["today"], "analyzer": doc["analyzer_version"]},
                      ensure_ascii=False, sort_keys=True)
    return hashlib.sha256(body.encode("utf-8")).hexdigest()[:16]


def mark_id(pid: str, notice_id: str) -> str:
    return f"{pid}_{notice_id}"


def _get_mark(sink, mid: str) -> dict | None:
    if hasattr(sink, "get_reprocess_mark"):
        return sink.get_reprocess_mark(mid)
    return getattr(sink, "reprocess_marks", {}).get(mid)


def _commit(sink, notice_id: str, expected: str | None, ops: list[dict], mark: tuple[str, dict],
            times: dict | None = None, guard: Callable[[], None] = lambda: None) -> bool:
    """공개본 지문이 expected이고 (times가 있으면) 원문 확인 시각도 times 그대로일 때만 쓰기 묶음과 완료 표시를 함께 쓴다.
    Firestore는 확인·쓰기·표시가 트랜잭션 하나(사이에 내려가도 되살리지 않고, 쓰기와 표시가 따로 남지 않음). 메모리 대상
    (로컬 사본·테스트)은 한 프로세스 안이라 확인 뒤 바로 쓰고 표시는 sink.reprocess_marks에 둔다. 공개본이 달라 쓰지 않았으면 False."""
    if any(op["notice_id"] != notice_id for op in ops):
        raise ReprocessError(f"{notice_id}: 다른 공고에 쓰는 작업이 섞였습니다")

    def check(public):  # 지문은 확인 시각을 빼고 보므로 시각은 따로 본다
        guard()  # 트랜잭션 시도마다 날짜를 다시 본다(자정이 지났으면 ReprocessError로 쓰지 않고 멈춤)
        return fingerprint(public) == expected and (times is None or _check_times(public) == times)

    if hasattr(sink, "commit_notice_ops"):
        return sink.commit_notice_ops(notice_id, check, ops, mark=mark)
    if not check(sink.get_public(notice_id)):
        return False
    _replay(ops, sink)
    if not hasattr(sink, "reprocess_marks"):
        sink.reprocess_marks = {}
    sink.reprocess_marks[mark[0]] = mark[1]
    return True


def _finish_local(key: str, after: dict, *, notices, journal: Journal, save_notices) -> None:
    notices[key] = after
    save_notices()  # notices.json이 바뀌었으면 ReprocessError: 완료 표시가 있으니 다음 실행이 로컬만 마무리한다
    journal.mark(key, state="done")


def _write(key: str, after: dict, ops: list[dict], *, expected: str | None, pid: str, sink, notices,
           journal: Journal, save_notices, times: dict | None = None, guard: Callable[[], None] = lambda: None) -> bool:
    """진행 기록 'writing' → 게시 대상에 쓰기 묶음+완료 표시를 한 번에 → 'written' → notices 저장 → 'done'.
    공개본이 expected가 아니면 쓰지 않고 False(기록은 'aborted')."""
    nid = after["notice_id"]
    mid = mark_id(pid, nid)
    journal.mark(key, state="writing", after=after, ops=ops, public_before=expected, mark_id=mid)
    mark = (mid, {"preview_id": pid, "key": key, "notice_id": nid,
                  "at": datetime.now(KST).isoformat(timespec="seconds")})
    try:
        ok = _commit(sink, nid, expected, ops, mark, times, guard)
    except ReprocessError:
        raise
    except Exception as ex:  # 게시 대상 오류: 쓰였는지는 다음 실행이 완료 표시로 판단한다. 이 키에서 멈춘다
        raise ReprocessError(f"{key} 게시 중 오류로 멈춤({type(ex).__name__}: {ex})"[:300]) from ex
    if not ok:
        journal.mark(key, state="aborted")
        return False
    journal.mark(key, state="written")
    _finish_local(key, after, notices=notices, journal=journal, save_notices=save_notices)
    return True


# 재개에 필요한 칸. written은 게시 대상에 이미 썼다는 기록이라 로컬을 맞출 새 공고만 있으면 된다(예전 형식 기록 포함).
# writing은 다시 쓸지 판단해야 하므로 쓰기 묶음·쓰기 전 공개본 지문·완료 표시 ID까지 필요하다
_RESUME_FIELDS = {"written": ("after",), "writing": ("after", "ops", "public_before", "mark_id")}


def _resume(e: dict, j: dict, current: dict, record, *, pid: str, sink, notices, journal: Journal,
            save_notices) -> dict | None:
    """지난 실행이 멈춘 키. 완료 표시가 있으면(쓰기와 같은 트랜잭션) 게시는 끝났으므로 로컬만 마무리한다.
    없으면 쓰기가 안 된 것이므로 None을 돌려 처음 적용과 같은 확인(지금 날짜·공개본 상태·다시 분석한 결과 = 미리보기)을
    거치게 한다. 기록해 둔 새 공고를 그대로 쓰지 않는다(그 사이 마감이 지났으면 open으로 게시하게 됨)."""
    key = e["key"]
    missing = [f for f in _RESUME_FIELDS[j["state"]] if f not in j]
    if missing:  # 예전 형식·손상된 진행 기록: 이 키만 보류하고 다음 키로
        return {"key": key, "status": "held", "reason": "journal_entry_incomplete", "missing": missing}
    # 기록의 새 공고가 팀장이 본 미리보기 결과와 같을 때만 저장·게시한다 (손상·다른 미리보기의 기록이면 보류)
    if not isinstance(j["after"], dict) or fingerprint(j["after"]) != e["after_fingerprint"]:
        return {"key": key, "status": "held", "reason": "journal_after_mismatch"}
    local_ok = fingerprint(current) in (e["before_fingerprint"], fingerprint(j["after"]))
    if not local_ok or record.notice_version != e["record_notice_version"]:
        return {"key": key, "status": "held", "reason": "interrupted_then_changed",
                "since_preview": diff_fields(e["before"], _shown(current))}
    if j["state"] == "written" or _get_mark(sink, j["mark_id"]) is not None:
        # 그 사이 배치가 로컬 확인 시각을 새로 했을 수 있다(지문은 시각을 빼고 봄): 더 최신 시각은 되돌리지 않는다
        _finish_local(key, _with_newer_times(j["after"], current), notices=notices, journal=journal,
                      save_notices=save_notices)
        return {"key": key, "status": "resumed_local"}  # 게시 대상은 끝났고 notices.json만 맞춤
    return None  # 쓰기 전에 멈춤: 처음 적용처럼 지금 시점에서 다시 확인한다


def _apply_one(e: dict, *, pid: str, store, sink, notices, today, analyzer, journal: Journal, save_notices,
               checkpoint: Callable[[], None] = lambda: None, guard: Callable[[], None] = lambda: None) -> dict:
    key = e["key"]
    current = notices.get(key)
    record = store.get(key)
    if current is None or record is None:
        return {"key": key, "status": "held", "reason": "missing"}

    j = journal.get(key) or {}
    if j.get("state") == "done":
        return {"key": key, "status": "already_applied"}  # 이 미리보기로 게시 대상과 notices.json 모두 끝낸 키만
    resuming = j.get("state") in ("writing", "written")
    if resuming:
        r = _resume(e, j, current, record, pid=pid, sink=sink, notices=notices, journal=journal,
                    save_notices=save_notices)
        if r is not None:
            return r

    held = _check_and_write(e, current, record, pid=pid, store=store, sink=sink, notices=notices, today=today,
                            analyzer=analyzer, journal=journal, save_notices=save_notices, checkpoint=checkpoint,
                            guard=guard)
    if resuming and held["status"] == "held":
        journal.mark(key, state="aborted")  # 다시 쓰지 않음. 새 미리보기로 다시 확인한다
        held["interrupted"] = True
    elif resuming and held["status"] == "applied":
        held["status"] = "resumed"
    return held


def _check_and_write(e: dict, current: dict, record, *, pid: str, store, sink, notices, today, analyzer,
                     journal: Journal, save_notices, checkpoint: Callable[[], None] = lambda: None,
                     guard: Callable[[], None] = lambda: None) -> dict:
    """처음 적용(또는 쓰기 전에 멈춘 키의 재시도): 지금 공고·원문·공개본이 미리보기 때와 같고, 공개본이 진행 중이며,
    지금 날짜로 다시 분석한 결과·쓰기가 미리보기와 같을 때만 쓴다."""
    key = e["key"]
    public = sink.get_public(current["notice_id"])
    reason = None
    if fingerprint(current) != e["before_fingerprint"]:
        reason = "notice_changed_since_preview"  # 배치가 마감·삭제·재분석·포스터 등을 바꿈
    elif record.notice_version != e["record_notice_version"]:
        reason = "record_changed_since_preview"
    elif _skip_reason(key, notices, store):
        reason = _skip_reason(key, notices, store)
    elif fingerprint(public) != e["public_fingerprint"]:
        reason = "public_changed_since_preview"  # 게시 대상에서만 내려가거나 바뀜(수동 삭제·다른 실행)
    else:
        reason = public_hold(current, public, record.notice_version, today)  # 미리보기 뒤 마감이 지남 등
    if reason:
        held = {"key": key, "status": "held", "reason": reason,
                "since_preview": diff_fields(e["before"], _shown(current))}
        if not _skip_reason(key, notices, store):
            try:  # 지금 상태로 다시 처리하면 어떻게 되는지(쓰지 않음). 팀장이 새 미리보기로 다시 확인한다
                held["new_diff"] = diff_fields(current, _plan(key, store=store, sink=sink, notices=notices,
                                                              today=today, analyzer=analyzer).after)
            except Exception as ex:
                held["new_diff_error"] = f"{type(ex).__name__}: {ex}"[:300]
        return held
    try:
        p = _plan(key, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer)
    except Exception as ex:
        return {"key": key, "status": "failed", "error": f"{type(ex).__name__}: {ex}"[:300]}
    after, ops, outcome = p.after, p.ops, p.outcome
    hold = plan_hold(p, current)
    if hold:  # 지금 다시 분석하면 닫히거나 미리보기에 안 보이는 공개본 변경이 생김: 쓰지 않는다
        return {"key": key, "status": "held", "reason": hold, "new_diff": diff_fields(current, after),
                "public_changes": p.public_changes}
    if fingerprint(after) != e["after_fingerprint"] or _op_shape(ops) != e["writes"]:
        return {"key": key, "status": "held", "reason": "result_differs_from_preview",
                "vs_preview": diff_fields(e["after"], after), "writes_now": _op_shape(ops),
                "writes_preview": e["writes"], "new_diff": diff_fields(current, after)}
    if _canon(p.public_changes) != _canon(e.get("public_changes")):  # 팀장이 본 공개본 전후와 다르면 쓰지 않는다
        return {"key": key, "status": "held", "reason": "public_changes_differ_from_preview",
                "public_changes_now": p.public_changes, "public_changes_preview": e.get("public_changes")}
    # 재분석하는 데 시간이 걸린다: 쓰기 직전에 날짜(자정이 지나면 오늘 기준 판정이 달라짐)·배치 시간·notices.json을 다시 본다
    checkpoint()
    after = _with_newer_times(after, current)  # 로컬 확인 시각이 공개본보다 최신이면 로컬은 되돌리지 않는다(공개본 쓰기와 무관)
    # 재분석하는 동안 공개본이 바뀌었을 수 있다: 미리보기 때 공개본 그대로이고 원문 확인 시각도 방금 읽은 그대로인지
    # 쓰기와 같은 트랜잭션에서 다시 본다(그 사이 배치가 확인 시각만 갱신했으면 옛 시각으로 덮지 않음)
    if not ops:  # 공개본에 쓸 것이 없는 키는 완료 표시도 남기지 않는다(미리보기에서 빠지므로 여기 오지 않음)
        return {"key": key, "status": "held", "reason": "no_public_write"}
    if after.get("notice_id") != notice_id_for(key) or any(op["notice_id"] != after.get("notice_id") for op in ops):
        return {"key": key, "status": "held", "reason": "key_mismatch"}  # 목록의 키가 아닌 공고에 쓰지 않는다
    if not _write(key, after, ops, expected=e["public_fingerprint"], times=_check_times(p.public_before), pid=pid,
                  sink=sink, notices=notices, journal=journal, save_notices=save_notices, guard=guard):
        return {"key": key, "status": "held", "reason": "public_changed_since_preview"}
    return {"key": key, "status": "applied", "outcome": outcome}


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
    """data-dir 잠금. scripts/run_batch.ps1도 같은 파일(data.lock)을 공유 없이 열어 배치 내내 쥔다.

    파일 자체가 아니라 OS 잠금이라 프로세스가 죽으면 풀린다(남은 파일을 지울 필요 없음). 배치가 쥐고 있으면 열기부터 실패하고,
    재처리끼리는 바이트 잠금(Windows msvcrt.locking, 그 밖은 fcntl.flock)으로 막는다."""

    def __init__(self, data_dir: Path) -> None:
        self.path = data_dir / LOCK_NAME
        self.fd: int | None = None

    def __enter__(self):
        busy = ReprocessError(f"{self.path}: 정기 배치나 다른 재처리가 이 데이터 폴더를 쓰는 중입니다. 끝난 뒤 다시 실행하세요")
        try:
            fd = os.open(self.path, os.O_CREAT | os.O_RDWR)
        except PermissionError:  # 배치가 공유 없이 열고 있음
            raise busy from None
        try:
            if os.name == "nt":
                import msvcrt

                msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
            else:
                import fcntl

                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            os.close(fd)
            raise busy from None
        self.fd = fd
        return self

    def __exit__(self, *exc):
        if self.fd is not None:
            if os.name == "nt":
                import msvcrt

                os.lseek(self.fd, 0, os.SEEK_SET)
                msvcrt.locking(self.fd, msvcrt.LK_UNLCK, 1)
            os.close(self.fd)  # 파일은 지우지 않는다(배치가 같은 파일을 씀)
            self.fd = None


# ---------- 실행 ----------

def _sha(path: Path) -> str | None:
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None


def _write_json(path: Path, doc) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    tmp.replace(path)


def sink_name(project: str | None, emulator_host: str | None) -> str:
    """미리보기·적용이 같은 게시 대상인지 비교하는 이름. 에뮬레이터는 같은 프로젝트 ID여도 운영과 다른 이름이다."""
    if not project:
        return "memory"
    return f"firestore:{project}" + (f"@emulator:{emulator_host}" if emulator_host else "")


def _sink(notices: dict[str, dict]):
    project = os.environ.get("GWITTIM_FIREBASE_PROJECT_ID")
    if project:
        from backend.firebase_store import FirestoreSink, init_app

        return FirestoreSink(init_app(project)), sink_name(project, os.environ.get("FIRESTORE_EMULATOR_HOST"))
    from backend.publish import InMemorySink

    # 로컬 사본 확인용: 배치가 게시한 공고는 공개본 = 로컬 기록이므로, 게시 중인 로컬 기록을 공개본으로 둔다(아무 데도 쓰지 않음)
    sink = InMemorySink()
    for n in notices.values():
        if n.get("publication_status") == "published" and n.get("notice_id"):
            sink.put_public(copy.deepcopy(n))
    return sink, "memory"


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


# 배치·수집기가 쓰는 원본 파일: 결과 파일이 이 이름이면 거부한다 (pipeline/ 아래는 전부)
PROTECTED = ("notices.json", "notices.tmp", "analysis_queue.json", "analysis_queue.tmp", "external_excluded.json",
             "external_site_stops.json", "batch.log", LOCK_NAME)


def check_outputs(outputs: Iterable[Path], data_dir: Path, inputs: Iterable[Path] = ()) -> None:
    """결과 파일(과 쓰는 중 임시 파일)이 원본·입력 파일과 겹치거나, 이 도구가 만든 파일이 아닌 기존 파일이면 쓰기 전에 멈춘다."""
    data = data_dir.resolve()
    protected = {(data / name).resolve() for name in PROTECTED}
    taken = {Path(p).resolve() for p in inputs}
    for out in outputs:
        out = Path(out)
        for path in (out, out.with_suffix(out.suffix + ".tmp")):
            r = path.resolve()
            if r in protected or r in taken or r == data / "pipeline" or (data / "pipeline") in r.parents:
                raise ReprocessError(f"결과 파일 {path}가 원본·입력 파일과 겹칩니다. 다른 경로를 주세요")
        if out.exists():
            try:
                kind = json.loads(out.read_text(encoding="utf-8")).get("kind", "")
            except (ValueError, AttributeError, UnicodeDecodeError):
                kind = ""
            if not str(kind).startswith("reprocess_"):
                raise ReprocessError(f"결과 파일 {out}가 이미 있고 이 도구가 만든 파일이 아닙니다. 다른 경로를 주세요")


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
    inputs = [p for p in (args.keys, args.apply) if p]
    try:
        if args.select:
            out = args.out or data_dir / "reprocess" / f"keys-{stamp}.txt"
            outputs = [out, out.with_suffix(".candidates.json")]
        elif args.dry_run:
            out = args.out or data_dir / "reprocess" / f"preview-{stamp}.json"
            outputs = [out]
        else:
            out = args.out or data_dir / "reprocess" / f"apply-{stamp}.json"
            outputs = [out, _journal_path(data_dir, args.apply)]
        check_outputs(outputs, data_dir, inputs)  # 원본을 덮어쓰기 전에 거부
        batch_guard(data_dir, now)
        with DataDirLock(data_dir):
            loaded_sha = _sha(notices_path)
            expected = {"sha": loaded_sha}  # notices.json의 마지막으로 알고 있는 내용(이 도구가 쓰면 갱신)

            def checkpoint() -> None:
                at = _now()
                batch_guard(data_dir, at)  # 키마다(적용은 쓰기 직전에도) 배치 시간을 다시 본다(시작 뒤 배치 시각이 다가옴)
                day_guard(at)

            def day_guard(at: datetime | None = None) -> None:
                at = at or _now()
                if args.today is None and at.astimezone(KST).date() != now.astimezone(KST).date():
                    raise ReprocessError("실행 중 날짜가 바뀌었습니다(자정). 마감 판정이 달라지므로 멈춥니다. 다시 실행하세요")
                if _sha(notices_path) != expected["sha"]:
                    raise ReprocessError("notices.json이 실행 중 바뀌었습니다(배치·다른 실행과 겹침). 멈춥니다")

            notices = json.loads(notices_path.read_text(encoding="utf-8")) if notices_path.exists() else {}
            store = JsonFileStore(data_dir / "pipeline")
            today = args.today or now.date()

            if args.select:
                cands = select_candidates(notices, store)
                out.parent.mkdir(parents=True, exist_ok=True)
                out.write_text("".join(c["key"] + "\n" for c in cands), encoding="utf-8")
                _write_json(outputs[1], {"kind": "reprocess_candidates", "created_at": now.isoformat(timespec="seconds"),
                                         "candidates": cands})
                summary = {"stage": "reprocess_select", "candidates": len(cands),
                           "after_dedup": sum(c["duplicate_of"] is None for c in cands),
                           "keys_file": str(out), "detail_file": str(outputs[1]),
                           "next": _cmd("--data-dir", str(data_dir), "--keys", str(out), "--dry-run")}
                print(json.dumps(summary, ensure_ascii=False))
                return 0

            sink, sink_name = _sink(notices)
            analyzer = _analyzer(args)
            if args.dry_run:
                keys = load_keys(args.keys)
                try:
                    doc = preview(keys, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer,
                                  allow_over_limit=args.allow_over_limit, checkpoint=checkpoint)
                finally:
                    unloaded = _unload(analyzer)
                checkpoint()  # 끝까지 notices.json이 그대로였는지
                doc.update(data_dir=str(data_dir), sink=sink_name, notices_sha256=loaded_sha)
                _write_json(out, doc)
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

            def save_notices() -> None:  # 키마다 저장한다. 그 사이 다른 실행이 썼으면 덮어쓰지 않고 멈춘다
                if _sha(notices_path) != expected["sha"]:
                    raise ReprocessError("notices.json이 실행 중 바뀌어 저장하지 않았습니다(배치와 겹침). "
                                         "진행 기록이 남았으니 나중에 같은 미리보기로 다시 적용하세요")
                try:
                    _write_json(notices_path, notices)
                except OSError as ex:  # 디스크 가득 참 등: 키 하나의 실패가 아니라 실행 전체를 멈춘다
                    raise ReprocessError(f"notices.json 저장 실패로 멈춤({type(ex).__name__}: {ex})"[:300]) from ex
                expected["sha"] = _sha(notices_path)

            try:
                result = apply_preview(doc, store=store, sink=sink, notices=notices, today=today, analyzer=analyzer,
                                       allow_over_limit=args.allow_over_limit, journal=Journal(outputs[1]),
                                       checkpoint=checkpoint, save_notices=save_notices, guard=day_guard)
            finally:
                unloaded = _unload(analyzer)
            result.update(preview_file=str(args.apply), sink=sink_name, journal_file=str(outputs[1]))
            _write_json(out, result)
            print(json.dumps({"stage": "reprocess_apply", "sink": sink_name, "analyzer": analyzer.version,
                              "llm_unloaded": unloaded, **result["counts"], "stopped": result["stopped"],
                              "result_file": str(out)}, ensure_ascii=False))
            return 3 if result["stopped"] else 0
    except (ReprocessError, OSError) as e:  # 공용 파일 읽기·쓰기 오류도 실패 종료
        print(json.dumps({"stage": "reprocess", "error": f"{e}"[:300]}, ensure_ascii=False))
        return 2


def _journal_path(data_dir: Path, preview_path: Path) -> Path:
    """미리보기 파일 하나에 진행 기록 하나 (같은 미리보기로 다시 적용하면 이어서 한다)."""
    p = Path(preview_path)
    digest = hashlib.sha256(p.read_bytes()).hexdigest()[:16] if p.exists() else "missing"
    return data_dir / "reprocess" / f"journal-{digest}.json"


if __name__ == "__main__":
    sys.exit(main())
