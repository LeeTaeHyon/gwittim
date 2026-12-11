"""추천 목록 생성 (SPEC §6 추천, §7 list_recommendations). 서버 실행 환경과 무관한 순수 함수."""
from __future__ import annotations

import re
from datetime import date

from .config import (
    EXCLUDED_CATEGORIES,
    EXCLUDED_LIFECYCLE,
    EXCLUDED_PUBLICATION,
    MAJOR_PRIOR_REASON_MIN,
    MAX_LIMIT,
    RANKING_VERSION,
    STALE_UNKNOWN_DAYS,
)
from backend.analysis.external_match import EXTERNAL_PRIORITY, same_listing
from backend.sources import source_config

from .audience import is_minor_only
from .eligibility import evaluate
from .scoring import factors, score

_SUMMARY_FIELDS = (
    "notice_id",
    "notice_version",
    "title",
    "category",
    "source_url",
    "published",
    "application_deadline",
    "deadline_note",
    "lifecycle_status",
)

_FACTOR_REASONS = {"interest": "interest_match", "role": "role_match", "major": "major_match"}


def is_stale(notice: dict, today: date) -> bool:
    """마감일을 모르는 채로 게시 후 STALE_UNKNOWN_DAYS일이 지난 공고. 게시일 미상이면 판단하지 않는다."""
    published = notice["published"]
    if notice["lifecycle_status"] != "unknown" or published is None:
        return False
    return (today - date.fromisoformat(published["date"])).days > STALE_UNKNOWN_DAYS


def has_personal_input(profile: dict) -> bool:
    return bool(profile.get("interest_ids") or profile.get("target_role_ids") or profile.get("major_id"))


def is_school_notice_hidden(notice: dict, profile: dict) -> bool:
    """학교 출처(university_id가 있는 출처) 공지는 프로필 학교가 그 학교인 학생에게만 보인다.
    학교를 고르지 않았거나(null) 목록에 없는 학교(unlisted)면 교외 공고만 남는다(D-043, 2026-11-22)."""
    school = source_config(notice["source_id"]).university_id
    return school is not None and profile.get("university_id") != school


def _compact(text: str | None) -> str:
    return re.sub(r"\s+", "", text or "").lower()


def matches(notice: dict, query: str | None = None, category: str | None = None) -> bool:
    """공고 탭 검색 (D-026): 분류 코드가 같고, 검색어가 제목·요약에 들어 있다. 띄어쓰기·대소문자는 보지 않는다."""
    if category and notice["category"] != category:
        return False
    q = _compact(query)
    return not q or q in _compact(notice["title"]) or q in _compact(notice["summary"])


def _score_and_reasons(notice: dict, profile: dict, status: str, today: date) -> tuple[float | None, list[str]]:
    """추천 점수와 이유 코드. 맞춤 모드가 아니거나 점수가 없으면 개인 이유 없이 판정 이유만.
    not_met이면 판정 이유 코드도 넣지 않는다(목록은 not_met을 빼므로 해당 코드가 없다)."""
    reason_codes: list[str] = []
    item_score = None
    if has_personal_input(profile):
        values = factors(notice, profile, today)
        item_score = score(values)
        if item_score is not None:
            reason_codes += [code for name, code in _FACTOR_REASONS.items() if values[name] == 1.0]
            if (values["major_prior"] or 0) >= MAJOR_PRIOR_REASON_MIN:
                reason_codes.append("major_prior_match")
            if values["timing"] == 1.0:
                reason_codes.append("deadline_timing")
    if status == "met":
        reason_codes.append("eligibility_met")
    elif status == "needs_check":
        reason_codes.append("eligibility_needs_check")
    return item_score, reason_codes


def reason_codes_for(notice: dict, profile: dict, status: str, today: date) -> list[str]:
    """추천 목록 항목과 같은 이유 코드(1건 판정 응답에도 쓴다, 추천 제외 규칙은 보지 않음)."""
    return _score_and_reasons(notice, profile, status, today)[1]


def recommend(
    notices: list[dict],
    profile: dict,
    *,
    today: date,
    generated_at: str,
    limit: int = 20,
    query: str | None = None,
    category: str | None = None,
) -> dict:
    """list_recommendations 응답을 만든다.

    - 학교 출처 공지는 프로필 학교가 같은 학생에게만. 학교를 고르지 않았거나 unlisted면 교외 공고만 남긴다
    - review_pending, closed, removed, not_met, 행정 공지(admin_notice), 오래된 마감 미상 공고,
      미성년 전용 공고(audience.is_minor_only, D-086)는 기본 추천에서 제외
    - 프로필에 관심사·직무·전공이 없으면 mode=latest: 점수 없이 게시일 내림차순
    - 정렬: 점수 내림차순(점수 없음은 뒤) → 게시일 내림차순(미상은 뒤) → notice_id
    - query·category가 있으면 그 공고만 (D-026). 제외 규칙과 순서는 같다
    - 교외 출처끼리 같은 공고(external_match.same_listing)는 정렬 순서에서 앞선 하나만 남긴다(D-096).
      배치(D-048)가 이미 하나만 게시하지만 판정 규칙이 바뀐 뒤 다음 배치 전까지 남은 것도 목록에 두 번 보이지 않게 한다
    - 초기에는 소량 결과를 한 번에 돌려준다 (next_cursor=None, SPEC §7)
    """
    limit = max(1, min(limit, MAX_LIMIT))
    mode = "personalized" if has_personal_input(profile) else "latest"

    items = []
    for notice in notices:
        if (
            notice["lifecycle_status"] in EXCLUDED_LIFECYCLE
            or notice["publication_status"] in EXCLUDED_PUBLICATION
            or notice["category"] in EXCLUDED_CATEGORIES
            or is_stale(notice, today)
            or is_school_notice_hidden(notice, profile)
            or is_minor_only(notice)
            or not matches(notice, query, category)
        ):
            continue
        status, condition_results = evaluate(notice["eligibility"], profile)
        if status == "not_met":
            continue

        item_score, reason_codes = _score_and_reasons(notice, profile, status, today)

        items.append(
            {
                "_notice": notice,
                "recommendation": {
                    "notice_id": notice["notice_id"],
                    "notice_version": notice["notice_version"],
                    "score": item_score,
                    "eligibility_status": status,
                    "condition_results": condition_results,
                    "reason_codes": reason_codes,
                    "generated_at": generated_at,
                    "ranking_version": RANKING_VERSION,
                },
                "notice": {k: notice[k] for k in _SUMMARY_FIELDS},
            }
        )

    items.sort(key=_sort_key)
    return {"mode": mode, "items": _drop_same_external(items, limit), "next_cursor": None, "generated_at": generated_at}


def _drop_same_external(items: list[dict], limit: int) -> list[dict]:
    """정렬된 후보에서 앞에서부터 limit개를 고르되, 이미 고른 교외 공고와 같은 교외 공고는 건너뛴다(D-096).
    대표는 정렬 순서(점수 → 게시일 → notice_id)로 앞선 쪽이다. 학교 공지·알림톡은 묶지 않는다."""
    kept: list[dict] = []
    kept_external: list[dict] = []
    for item in items:
        if len(kept) >= limit:
            break
        notice = item.pop("_notice")
        if notice["source_id"] in EXTERNAL_PRIORITY:
            if any(same_listing(notice, other) for other in kept_external):
                continue
            kept_external.append(notice)
        kept.append(item)
    for item in items:
        item.pop("_notice", None)
    return kept


def _sort_key(item: dict):
    s = item["recommendation"]["score"]
    published = item["notice"]["published"]
    ordinal = date.fromisoformat(published["date"]).toordinal() if published else 0
    return (s is None, -(s or 0), published is None, -ordinal, item["notice"]["notice_id"])
