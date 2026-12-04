"""미성년 전용 공고 판정 (D-086, docs/minor-only-filter-spec.md 작업 1). 순수 함수.

귀띔 사용자는 대학생·대학원생·졸업생이다. 대상 항목 줄이 미성년만 말하는 공고는 지원할 수 없으므로
기본 추천·검색·비슷한 공고에서 뺀다. 판정 결과(eligibility_status)는 바꾸지 않는다.

- 대상 항목 이름('응모대상:', '참가 자격 /', '지원대상은 ')으로 시작하는 근거 줄만 본다. 우대 사항·항목 제한 없음 줄은 뺀다.
- 대상 줄 하나라도 열린 대상(대학생·일반인·누구나 등)이나 만 19세 이상까지 열린 나이가 있으면 남긴다.
- 그다음 대상 줄 하나라도 나이 상한이 만 18세 이하이거나, 미성년 낱말만 나열되면(‘기타’가 함께 있으면 제외) 미성년 전용이다.
- 애매하면 남긴다.
"""
from __future__ import annotations

import re

from backend.analysis.target import TARGET_BARE, TARGET_LABEL

_SKIP_NOTES = {"우대 사항", "항목 제한 없음"}

# 대학생·졸업생이 지원할 여지가 있는 대상 낱말. '일반'은 '일반부'(콩쿨 부문)도 열린 대상으로 본다
OPEN = re.compile(
    r"대학|전문대|재학|휴학|졸업|일반|성인|청년|직장인|시민|국민|도민|주민(?!\s*등록)|누구|제한\s*없|무관"
    r"|외국인|교직원|교사|학부모|보호자|가족|개인|팀|단체|기업|관심\s*있|희망하는|장애인|국적"
)
MINOR = re.compile(r"유치|유아|어린이|아동|초등|중학|중등|고등학|고등부|고교|청소년|[초중]\s*[·ㆍ,]\s*[중고]")
# '5세~13세', '만 7~18세', '13세 ~ 30세 이하'
_RANGE = re.compile(r"(\d+)\s*세?\s*[~\-–]\s*(?:만\s*)?(\d+)\s*세")
_UPPER = re.compile(r"(\d+)\s*세\s*(이하|미만)")
_LOWER = re.compile(r"\d+\s*세\s*이상")
ADULT_AGE = 19  # 만 19세 이상이면 대학생이 있을 수 있다


def _target_values(eligibility: dict) -> list[str]:
    values = []
    for item in [*eligibility.get("conditions", []), *eligibility.get("unresolved_conditions", [])]:
        if item.get("note") in _SKIP_NOTES:
            continue
        evidence = item.get("evidence") or ""
        m = TARGET_LABEL.match(evidence) or TARGET_BARE.match(evidence)
        if m:
            values.append(evidence[m.end():])
    return values


def _age(value: str) -> str | None:
    """'open'(만 19세 이상까지 열림), 'minor'(상한이 만 18세 이하), None(나이 없음)."""
    uppers = [int(hi) for _, hi in _RANGE.findall(value)]
    uppers += [int(n) - (1 if kind == "미만" else 0) for n, kind in _UPPER.findall(value)]
    if _LOWER.search(value) or any(u >= ADULT_AGE for u in uppers):
        return "open"
    return "minor" if uppers else None


def is_minor_only(notice: dict) -> bool:
    eligibility = notice.get("eligibility") or {}
    if eligibility.get("explicitly_unrestricted"):
        return False
    values = _target_values(eligibility)
    if any(OPEN.search(v) or _age(v) == "open" for v in values):
        return False
    return any(_age(v) == "minor" or (MINOR.search(v) and "기타" not in v) for v in values)
