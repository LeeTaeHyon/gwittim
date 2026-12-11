"""교외 출처끼리 같은 공고 찾기 (D-048).

위비티와 콘테스트코리아(D-059 이후 링커리어 포함)에 같은 공모전이 함께 올라와 앱에 두 번 보였다(2026-11-23 첫 교외 배치: 50건 중 2쌍).
두 사이트 모두 주최 측 공고를 옮겨 싣는 곳이라 제목과 접수 마감이 같다.

- 같은 공고: 접수 마감 날짜가 같고 제목이 거의 같다(머리말 괄호·기호를 뺀 글자 2-gram 겹침 0.85 이상, 또는 한쪽 제목이 다른 쪽에 통째로 들어감).
  마감을 한쪽이라도 모르면 더 엄격하게 0.9 이상
- 남길 쪽은 출처 순서로 정한다(EXTERNAL_PRIORITY 앞쪽). 배치 순서에 따라 남는 쪽이 바뀌지 않게 하기 위함
- 같은 출처 안의 두 글도 같은 공고로 본다(2026-11-29). 남는 쪽은 원문 글 번호(키의 ':' 뒤)가 작은 쪽, 숫자가 아니면 키 문자열 순서.
  단 제목 맨 앞 [머리말]이 서로 다르면(없는 것 포함) 다른 공고로 본다(지역별 모집 [서울]·[경상권] 오탐 방지)
- 예외(2026-11-29): 마감이 서로 달라도 정규화 제목이 완전히 같고(12자 이상) 접수 시작 날짜가 둘 다 있고 같으면 같은 공고.
  이때는 마감이 이른 쪽을 남긴다(늦은 마감을 보여 주면 학생이 놓칠 수 있음). 마감 날짜는 남는 공고의 것을 그대로 쓴다
- 보강(2026-12-11, D-096): 마감 날짜가 같으면 머리말 괄호 안 글자를 살린 제목과 연도·'제N차'를 뺀 제목으로도 본다.
  '[세븐일레븐] 사진공모전 '너의 곁에…'' ↔ '세븐일레븐 사진공모전 (너의 곁에…)', '2027년 제1차 레드버튼 보드게임 공모전' ↔ '2027 레드버튼 보드게임 공모전'.
  같은 기준(완전히 같음·8자 이상 통째로 들어감·2-gram 0.85)을 쓰므로 회사 이름만 다른 오디션 같은 공고는 묶지 않는다
- 끝난 공고(closed·removed)와는 짝을 짓지 않는다. 앞 출처 공고가 끝나면 뒤 출처 공고가 다시 보일 수 있다
- 학교 공지·알림톡과의 짝은 보지 않는다(학교 공지는 알림톡 짝 D-025가 따로 있음)
"""
from __future__ import annotations

import re

# 앞쪽이 남는다. 위비티를 1차 출처로 정했다(D-038). 순서는 위비티 > 콘테스트코리아 > 링커리어 > 씽굿 > 올콘 (D-059).
# 같은 출처의 공모전·대외활동 메뉴에 같은 공고가 함께 올라오면 공모전 메뉴 쪽을 남긴다
EXTERNAL_PRIORITY = (
    "wevity_contest",
    "wevity_activity",
    "contestkorea_contest",
    "linkareer_contest",
    "linkareer_activity",
    "thinkgood_contest",
    "allcon_contest",
)
SAME_TITLE = 0.85  # 0.7은 한 낱말만 다른 다른 공모전(광고·영상)을 같은 공고로 봄
SAME_TITLE_NO_DEADLINE = 0.9
_BRACKETS = re.compile(r"\[[^\]]*\]|\([^)]*\)|【[^】]*】|<[^>]*>")
_NOT_TEXT = re.compile(r"[^0-9a-z가-힣]")
_MIN_CONTAINED = 8  # 통째로 들어감을 볼 때 짧은 제목의 최소 글자 수


def _norm(title: str) -> str:
    return _NOT_TEXT.sub("", _BRACKETS.sub(" ", title or "").lower())


def _dice(a: str, b: str) -> float:
    ga = {a[i:i + 2] for i in range(len(a) - 1)}
    gb = {b[i:i + 2] for i in range(len(b) - 1)}
    return 2 * len(ga & gb) / (len(ga) + len(gb)) if ga and gb else 0.0


def _deadline(notice: dict) -> str | None:
    return (notice.get("application_deadline") or {}).get("date")


_MIN_EXACT = 12  # 마감이 달라도 같은 공고로 볼 때 정규화 제목의 최소 글자 수


def _start(notice: dict) -> str | None:
    return (notice.get("application_start") or {}).get("date")


def _deadline_differs(a: dict, b: dict) -> bool:
    da, db = _deadline(a), _deadline(b)
    return bool(da and db and da != db)


def _same_despite_deadline(ta: str, tb: str, a: dict, b: dict) -> bool:
    """마감이 다른 같은 공고: 제목이 완전히 같고(12자 이상) 접수 시작 날짜가 둘 다 있고 같다."""
    sa, sb = _start(a), _start(b)
    return ta == tb and len(ta) >= _MIN_EXACT and bool(sa and sb and sa == sb)


_YEAR_ROUND = re.compile(r"(?:19|20)\d\d(?:년도?)?|제?\d+차")  # 2027·2027년·2026년도·제1차 (회·기는 다른 행사일 수 있어 남김)


def _same_title(ta: str, tb: str) -> bool:
    short, long_ = sorted((ta, tb), key=len)
    return _dice(ta, tb) >= SAME_TITLE or (len(short) >= _MIN_CONTAINED and short in long_)


def _title_forms(title: str) -> set[str]:
    """마감이 같을 때 견줄 제목 모양(D-096): 괄호째 뺀 것·괄호 안 글자를 살린 것, 각각 연도·'제N차'를 뺀 것."""
    forms = {_norm(title), _NOT_TEXT.sub("", (title or "").lower())}
    return {f for f in forms | {_YEAR_ROUND.sub("", f) for f in forms} if f}


def same_notice(a: dict, b: dict) -> bool:
    """두 교외 공고가 같은 공고인지."""
    ta, tb = _norm(a.get("title", "")), _norm(b.get("title", ""))
    if not ta or not tb:
        return False
    da, db = _deadline(a), _deadline(b)
    if da and db:
        if da != db:
            return _same_despite_deadline(ta, tb, a, b)
        if _same_title(ta, tb):
            return True
        fa, fb = _title_forms(a.get("title", "")), _title_forms(b.get("title", ""))
        return any(_same_title(x, y) for x in fa for y in fb)
    return _dice(ta, tb) >= SAME_TITLE_NO_DEADLINE


_LEAD = re.compile(r"^\s*\[([^\]]*)\]")


# 마감임박·연장 같은 상태 표시는 지역·기수를 가르지 않는다(11/30: 같은 행사를 '[마감임박]'만 붙여 다시 올린 글이 원글과 따로 나옴)
_STATUS_LEAD = re.compile(r"^(마감\s*임박|마감\s*연장|기간\s*연장|연장|긴급|급구|오늘\s*마감|재공고|d-?\d+|new|hot)!*$", re.I)


def _lead(title: str) -> str:
    """제목 맨 앞 [..] 머리말(없으면 빈 문자열). [서울]·[경상권]처럼 지역·기수를 가르는 데 쓴다. 상태 표시는 빈 문자열."""
    m = _LEAD.match(title or "")
    lead = m.group(1).strip() if m else ""
    return "" if _STATUS_LEAD.match(lead) else lead


def _key_order(key: str) -> tuple:
    """같은 출처 안 순서: 글 번호(키의 ':' 뒤)가 숫자면 숫자 순, 아니면 키 문자열 순."""
    tail = key.partition(":")[2]
    return (0, int(tail), key) if tail.isdigit() else (1, 0, key)


def _beats(other_key: str, other: dict, key: str | None, notice: dict) -> bool:
    """같은 공고로 판정된 쌍에서 other가 남고 notice가 내려가야 하면 True."""
    if _deadline_differs(notice, other):
        return _deadline(other) < _deadline(notice)  # 마감이 이른 쪽을 남긴다
    po, pn = EXTERNAL_PRIORITY.index(other["source_id"]), EXTERNAL_PRIORITY.index(notice["source_id"])
    if po != pn:
        return po < pn
    return key is not None and _key_order(other_key) < _key_order(key)


def same_listing(a: dict, b: dict) -> bool:
    """두 교외 공고를 한 공고로 볼지: 같은 출처 안에서 머리말이 다르면 다른 공고, 아니면 same_notice."""
    if a.get("source_id") == b.get("source_id") and _lead(a.get("title", "")) != _lead(b.get("title", "")):
        return False  # 같은 출처 안에서는 머리말이 다르면 다른 공고([서울]·[경상권] 지역별 모집 등)
    return same_notice(a, b)


def find_preferred_same(notice: dict, notices: dict[str, dict], key: str | None = None) -> str | None:
    """notice 대신 남아야 하는 같은 공고가 있으면 그 키. 없으면 None. notice가 교외 출처가 아니면 None.

    key는 notices 안에서 notice의 키(같은 출처 비교와 자기 자신 제외에 씀). 없으면 notices에서 같은 객체를 찾는다.
    """
    if notice.get("source_id") not in EXTERNAL_PRIORITY:
        return None
    if key is None:
        key = next((k for k, v in notices.items() if v is notice), None)
    for other_key, other in notices.items():
        if other_key == key or other is notice:
            continue
        if other.get("source_id") in EXTERNAL_PRIORITY and other.get("lifecycle_status") not in ("closed", "removed") \
                and same_listing(notice, other) and _beats(other_key, other, key, notice):
            return other_key
    return None
