"""미성년 전용 공고 판정 (D-086, docs/minor-only-filter-spec.md 작업 1). 순수 함수.

귀띔 사용자는 대학생·대학원생·졸업생이다. 대상 항목 줄이 미성년만 말하는 공고는 지원할 수 없으므로
기본 추천·검색·비슷한 공고에서 뺀다. 판정 결과(eligibility_status)는 바꾸지 않는다.

- 대상 항목 이름('응모대상:', '참가 자격 /', '지원대상은 ')으로 시작하는 근거 줄만 본다. 우대 사항·항목 제한 없음 줄은 뺀다.
- 대상 줄 하나라도 열린 대상(대학생·일반인·누구나 등)이나 만 19세 이상까지 열린 나이가 있으면 남긴다.
- '고등학교 재학생'처럼 학교급이 붙은 재학·휴학은 열린 대상이 아니라 미성년 명칭으로 읽는다.
- 그다음 대상 줄 하나라도 나이 상한이 만 18세 이하이거나('13세 이상 18세 이하'처럼 한 구간은 함께 읽는다),
  미성년 명칭과 구분자만으로 된 목록이면 미성년 전용이다. '기타'나 역할 설명('초등학생을 지도할 강사')이 남으면 목록이 아니다.
- 미성년 명칭·나이 바로 뒤에 지도·돌봄 같은 말이 오면('만 18세 이하 청소년을 지도할 강사') 그 나이·명칭은 지도 대상이라 보지 않는다.
  '만 18세 이하 청소년 봉사자'처럼 지원자를 꾸미면 그대로 본다.
- 애매하면 남긴다.
"""
from __future__ import annotations

import re

from backend.analysis.target import TARGET_BARE, TARGET_LABEL

_SKIP_NOTES = {"우대 사항", "항목 제한 없음"}

# '중·고등학교 재학생'처럼 학교급이 붙은 재학·휴학은 미성년이다. 열린 대상('재학')을 보기 전에 미성년 명칭으로 바꾼다
_MINOR_SCHOOL = r"초\s*[·ㆍ]\s*중\s*[·ㆍ]\s*고(?:등)?\s*학교|중\s*[·ㆍ]\s*고(?:등)?\s*학교|(?:초등|중|고등)\s*학교|고교"
_MINOR_ENROLLED = re.compile(rf"(?:{_MINOR_SCHOOL})\s*(?:재학|휴학)\s*(?:생|중인?)?")

# 대학생·졸업생이 지원할 여지가 있는 대상 낱말. '일반'은 '일반부'(콩쿨 부문)도 열린 대상으로 본다
OPEN = re.compile(
    r"대학|전문대|재학|휴학|졸업|일반|성인|청년|직장인|시민|국민|도민|주민(?!\s*등록)|누구|제한\s*없|무관"
    r"|외국인|교직원|교사|학부모|보호자|가족|개인|팀|단체|기업|관심\s*있|희망하는|장애인|국적"
)
# 미성년 대상 명칭. 묶음('초·중·고등학생')을 먼저 읽는다
MINOR = re.compile(
    r"초\s*[·ㆍ,]\s*중\s*[·ㆍ,]\s*고(?:등학생|등학교|교생)?|중\s*[·ㆍ,]\s*고(?:등)?\s*(?:학생|학교)"
    r"|유치원생?|유치부|유아|어린이|아동|초등학생|초등학교|초등부|초등저|초등고|초등|중학생|중학교|중등부|중등"
    r"|고등학생|고등학교|고등부|고교생|고교|청소년"
)
# 미성년 명칭 목록에 함께 나와도 대상을 바꾸지 않는 말과 구분자. 이것 말고 남는 말이 있으면('을 지도할 강사', '기타') 목록이 아니다
_FILLER = re.compile(
    r"동\s*연령대|(?:또는\s*)?이에\s*준하는\s*연령|재학생|학생|및|또는|혹은|등|부문|전국"
    r"|만?\s*\d+\s*세(?:\s*(?:이상|이하|미만))?|[\s,，、·ㆍ/()（）\[\]~\-–]"
)
# '만 13세 이상 18세 이하', '만 13세 이상 및 만 18세 이하': 한 구간의 하한·상한
_BOUNDED = re.compile(
    r"(\d+)\s*세\s*이상\s*(?:[,~\-–]|및|그리고|이고|이면서)?\s*(?:만\s*)?(\d+)\s*세\s*(이하|미만)"
)
# 미성년 명칭·나이 바로 뒤에 지도·돌봄 같은 말이 오면('청소년을 지도할 강사', '아동 돌봄 도우미') 그 나이·명칭은
# 지원자가 아니라 지도 대상을 말한다. 이런 줄은 미성년 전용으로 보지 않는다. '청소년 봉사자'처럼 명칭이 지원자를 꾸미면 해당 없음
_CARE_OBJECT = re.compile(
    rf"(?:{MINOR.pattern}|세\s*(?:이하|미만))\s*(?:을|를|의|에게|대상(?:으로)?)?\s*"
    r"(?:지도|가르치|교육|돌봄|돌보|멘토링|멘토|상담|코칭|보호|양육)"
)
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
    """'open'(만 19세 이상까지 열림), 'minor'(상한이 만 18세 이하), None(나이 없음).
    한 구간의 하한·상한('13세 이상 18세 이하')은 함께 읽고, 상한 없는 'N세 이상'만 열린 나이로 본다."""
    uppers = [int(hi) - (kind == "미만") for _, hi, kind in _BOUNDED.findall(value)]
    rest = _BOUNDED.sub(" ", value)
    uppers += [int(hi) for _, hi in _RANGE.findall(rest)]
    rest = _RANGE.sub(" ", rest)
    uppers += [int(n) - (kind == "미만") for n, kind in _UPPER.findall(rest)]
    if _LOWER.search(rest) or any(u >= ADULT_AGE for u in uppers):
        return "open"
    return "minor" if uppers else None


def _minor_list(value: str) -> bool:
    """미성년 명칭과 구분자만으로 된 목록인가. 지원자의 역할을 설명하는 문장('초등학생을 지도할 강사')은 아니다."""
    if not MINOR.search(value):
        return False
    return not _FILLER.sub("", MINOR.sub("", value))


def is_minor_only(notice: dict) -> bool:
    eligibility = notice.get("eligibility") or {}
    if eligibility.get("explicitly_unrestricted"):
        return False
    values = [_MINOR_ENROLLED.sub(" 청소년 ", v) for v in _target_values(eligibility)]
    if any(OPEN.search(v) or _age(v) == "open" for v in values):
        return False
    return any(not _CARE_OBJECT.search(v) and (_age(v) == "minor" or _minor_list(v)) for v in values)
