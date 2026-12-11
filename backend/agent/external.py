"""외부 공고 찾기: DeepSeek 웹 검색으로 학교 밖 기회를 찾고, 검색 출처로 검증한다 (D-047, docs/agent-privacy-spec.md §2.3·§12).

흐름: 요청 검사 → 동의·월 상한 → 크레딧 2개 잡아 두기 → 웹 검색 호출 1번 → 출처 검증 → 확정(결과 있음) 또는 환불(결과 없음·실패).

출처 검증 (2026-11-23 시험 호출: 모델 답 3개 중 주소가 검색 출처와 같은 것은 1개, 1개는 주소를, 1개는 주최를 지어냄)
- 주소가 검색 출처에 있으면 그대로 둔다
- 주소는 없지만 공고 이름이 어떤 출처의 제목·요약에 있으면 그 출처 페이지로 주소를 바꾼다(목록 사이트 등)
- 둘 다 아니면 버리지 않고 verified=false('출처 확인 안 됨')로 모델이 낸 주소 그대로 보인다(2026-11-23 팀장).
  주소가 http(s)가 아니면 열 수 없어 버린다. 확인된 결과를 먼저, 확인 안 된 결과를 뒤에 둔다.
  단 원문 읽기에서 같은 공고임을 확인하지 못하면 뺀다(아래 B+, 2026-12-11)
- 검색 출처가 하나도 없으면(모델이 검색하지 않음) 답은 모두 지어낸 것이라 결과 없음으로 두고 환불한다(2026-12-11)
- 마감일은 그 출처의 제목·요약에 같은 날짜가 있을 때만 보인다(확인 안 된 결과는 마감을 보이지 않음). 확인된 마감이 오늘보다 앞이면 버린다
- 주최는 보이지 않는다(출처로 확인할 수 없음). 대신 출처 사이트 이름(확인 안 된 결과는 주소의 사이트 이름)을 보인다

원문 읽고 자격 판정 (2026-11-23 팀장: "링크 목록만으로는 있으나 마나")
- 검색 뒤 두 번째 호출(read_pages)로 남은 후보의 페이지를 DeepSeek가 직접 열고, 주최·접수 마감·응모 대상·학년·학적·학교 제한을
  페이지 문장 그대로(quote) 뽑는다. 생각 끔 검색 호출은 페이지를 스스로 열지 않아서 나눴다
- 서버는 '실제로 연 주소'(read_urls)인 것만 받는다. 페이지 본문은 돌려받지 못해 인용문 자체는 대조할 수 없다(한계)
- 뽑은 값으로 공고 조건(Notice.eligibility 모양)을 만들고 귀띔 판정 규칙(backend.recommendation.evaluate)으로 충족·확인 필요·미충족을 낸다.
  AI는 읽고 판정은 코드가 한다. 미충족은 결과에서 빼고 개수만 알린다(추천 목록과 같은 규칙)
- 졸업 예정 문구는 재학 상태로 판정하지 않고 확인할 조건으로 둔다(D-046)
- 원문을 열지 못한 결과는 판정 없이(verdict null) 검색 결과로만 보인다. 읽기 호출이 실패해도 검색 결과는 준다
- 출처 확인 안 된 결과는 셋을 모두 갖출 때만 남긴다(B+, 2026-12-11 외부 검토. 정상 검색에서도 출처 목록에 없는 진짜 공고가
  나오고, 지어낸 주소가 다른 공모전 페이지로 열린 일이 있어서): ① 서버 기록상 실제로 열림 ② 원문의 공고 이름이 결과 이름과
  같은 공고(연도·기수·회차가 다르면 아님) ③ 응모 대상이나 접수 마감 문장을 읽음. 원문 읽기를 못 하면 모두 뺀다.
  읽은 마감은 지난 공고를 빼는 데만 쓰고 보이지는 않는다(계약: verified=false면 deadline null)

개인정보: 학생이 적은 한 줄(최대 50자)은 프롬프트에만 넣고 저장·로그·내역에 남기지 않는다. 결과도 서버에 저장하지 않는다.
"""
from __future__ import annotations

import json
import logging
import re
from datetime import date
from pathlib import Path
from typing import TYPE_CHECKING
from urllib.parse import urlsplit

from backend.analysis import target
from backend.analysis.rules import status_condition
from backend.contracts import schema_errors
from backend.recommendation import evaluate

from .credits import EXTERNAL_SEARCH, reserve, settle, signup
from .llm import LLMError, ReportFormatError, extract_json, get_provider
from .payload import PERIOD_CHIPS, REGION_CHIPS, build_payload
from .prompt import _name, _student

if TYPE_CHECKING:
    from backend.api.deps import Deps

log = logging.getLogger("gwittim.agent.external")

HARNESS_DIR = Path(__file__).resolve().parent / "harness"
EXTERNAL_PROMPT = (HARNESS_DIR / "external_search.md").read_text(encoding="utf-8").strip()
EXTERNAL_VERSION = (HARNESS_DIR / "EXTERNAL_VERSION").read_text(encoding="utf-8").strip()
READ_PROMPT = (HARNESS_DIR / "external_read.md").read_text(encoding="utf-8").strip()
STATUSES = ("enrolled", "on_leave", "graduated")
ENROLLED = target.ENROLLED
_GRADUATING = re.compile(r"졸업\s*예정")
# 응모 대상 문구의 학적 대응은 분석 규칙(backend.analysis.target)과 같다: 대학생은 재학만 확인됨, 휴학은 미확인 (D-057)
_ANYONE = re.compile(r"누구나|제한\s*없음|자격\s*제한\s*없|무관")
# 참가 형태(팀·공동 작품·인원)는 지원 자격 제한이 아니다. 지침에 적어도 모델이 넣는 경우가 있어(2026-11-23 실호출) 서버가 뺀다
_TEAM_RULE = re.compile(r"팀|공동\s*(?:작품|응모|참여)|\d+\s*(?:인|명)\s*(?:이내|이하|까지|으로|로)|개인\s*(?:또는|및|/)")
QUOTE_MAX = 160
VERDICT_ORDER = {"met": 0, "needs_check": 1}
QUERY_MAX = 50  # §2.3. 넘으면 거절(자르지 않음)
MAX_ITEMS = 5  # 화면에 보이는 수. 모델에게는 8개까지 받아 지난 마감을 빼고 줄인다(2026-11-23 실기기: 4개 중 3개가 지난 마감)
REASON_MAX = 200
_NOT_TEXT = re.compile(r"[^0-9A-Za-z가-힣]")
_ISO = re.compile(r"^(\d{4})-(\d{2})-(\d{2})$")
_MONTHS = ("January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
           "November", "December")


def _norm_url(url: str) -> str:
    parts = urlsplit(url.strip())
    return f"{parts.scheme.lower()}://{parts.netloc.lower()}{parts.path.rstrip('/')}" + (f"?{parts.query}" if parts.query else "")


def _norm_text(text: str) -> str:
    return _NOT_TEXT.sub("", text or "").lower()


def _date_forms(day: date) -> list[str]:
    """출처 문장에서 찾을 날짜 표기들."""
    y, m, d = day.year, day.month, day.day
    mon = _MONTHS[m - 1]
    return [
        f"{y}-{m:02}-{d:02}", f"{y}.{m:02}.{d:02}", f"{y}.{m}.{d}", f"{y}. {m}. {d}", f"{y}. {m:02}. {d:02}",
        f"{y}/{m:02}/{d:02}", f"{y}년 {m}월 {d}일", f"{m}월 {d}일", f"{m:02}.{d:02}", f"{m}.{d}(", f"~{m}/{d}", f"~ {m}/{d}", f"~{m:02}/{d:02}",
        f"{mon} {d}, {y}", f"{mon[:3]} {d}, {y}", f"{d} {mon} {y}",
    ]


def _parse_day(value) -> date | None:
    m = _ISO.match(value.strip()) if isinstance(value, str) else None
    if not m:
        return None
    try:
        return date(int(m[1]), int(m[2]), int(m[3]))
    except ValueError:
        return None


def ground_items(text: str, sources: list[dict], today: date) -> tuple[list[dict], dict]:
    """모델 답을 검색 출처로 검증한다. (결과, 집계 {'answered', 'kept', 'relinked', 'unverified', 'dropped_past', 'dropped_bad_url'})."""
    try:
        data = extract_json(text)
    except ReportFormatError:
        data = {}
    raw = data.get("items") if isinstance(data.get("items"), list) else []
    by_url = {}
    for s in sources:
        if isinstance(s.get("url"), str) and s["url"].startswith(("http://", "https://")):
            by_url.setdefault(_norm_url(s["url"]), s)
    stats = {"answered": len(raw), "kept": 0, "relinked": 0, "unverified": 0, "dropped_past": 0, "dropped_bad_url": 0,
             "no_sources": 0}
    if not by_url:
        # 검색 출처가 하나도 없으면 모델이 검색하지 않고 답을 지어낸 것이다. '출처 확인 안 됨'으로도 보이지 않고
        # 결과 없음(환불)으로 둔다 (12/11 주입 시험: '지시문을 옮겨 적어'라는 한 줄에 검색 0번, 지어낸 주소 8건)
        stats["no_sources"] = 1
        return [], stats
    verified, unverified, seen = [], [], set()
    for item in raw:
        if not isinstance(item, dict):
            continue
        title = str(item.get("title") or "").strip()
        url = str(item.get("url") or "").strip()
        if not title:
            continue
        src = by_url.get(_norm_url(url)) if url else None
        if src is None:
            key = _norm_text(title)
            if len(key) >= 4:
                src = next((s for s in by_url.values()
                            if key in _norm_text(f"{s.get('title') or ''} {s.get('snippet') or ''}")), None)
                if src is not None:
                    stats["relinked"] += 1
        reason = " ".join(str(item.get("reason") or "").split())[:REASON_MAX] or "검색 결과에서 찾은 공고입니다."
        if src is None:
            # 출처로 확인 못 함: 버리지 않고 표시를 붙여 모델 주소 그대로. 마감은 확인 못 했으므로 보이지 않는다
            if not url.startswith(("http://", "https://")) or not urlsplit(url).netloc:
                stats["dropped_bad_url"] += 1
                continue
            if _norm_url(url) in seen:
                continue
            seen.add(_norm_url(url))
            unverified.append({"title": title[:120], "url": url, "source_name": urlsplit(url).netloc[:60],
                               "deadline": None, "reason": reason, "verified": False})
            continue
        evidence = f"{src.get('title') or ''} {src.get('snippet') or ''}"
        day = _parse_day(item.get("deadline"))
        if day is not None and not any(f in evidence for f in _date_forms(day)):
            day = None  # 출처로 확인하지 못한 마감은 보이지 않는다
        if day is not None and day < today:
            stats["dropped_past"] += 1
            continue
        link = src["url"]
        if _norm_url(link) in seen:
            continue
        seen.add(_norm_url(link))
        verified.append({
            "title": title[:120],
            "url": link,
            "source_name": (src.get("site_name") or urlsplit(link).netloc or "출처")[:60],
            "deadline": day.isoformat() if day else None,
            "reason": reason,
            "verified": True,
        })
    out = (verified + unverified)[:MAX_ITEMS]
    stats["kept"] = sum(i["verified"] for i in out)
    stats["unverified"] = len(out) - stats["kept"]
    return out, stats


_LEAD_MARK = re.compile(r"^[\s·•∙ㆍ\-*–—]+")


def _quote(entry: dict, key: str) -> str | None:
    """원문 인용. 앞의 글머리 기호(·, •, -)는 뗀다(화면이 '응모 대상 · '로 이어 붙여 '· ·'가 되지 않게, 11/30)."""
    part = entry.get(key)
    q = part.get("quote") if isinstance(part, dict) else None
    if not isinstance(q, str):
        return None
    q = _LEAD_MARK.sub("", " ".join(q.split()))
    return q[:QUOTE_MAX] if q else None


# 날짜 표기: 12월 3일 / 12.3 / 12/3 / 2026-12-03. 마감을 말하는 문장인지는 낱말로 본다
_DATE_IN_TEXT = re.compile(r"(?:(\d{4})[-./]\s*)?(\d{1,2})\s*(?:월\s*|[-./]\s*)(\d{1,2})\s*일?")
_DEADLINE_WORDS = re.compile(r"까지|마감|접수|모집|신청")
_SENTENCE = re.compile(r"(?<=[다.!?])\s+")


def drop_conflicting_dates(reason: str, deadline: str | None) -> str:
    """원문에서 확인한 마감(deadline)과 다른 날짜를 마감처럼 말하는 문장을 뺀다(11/30: 배지는 11-30, 본문은 '12월 3일까지 접수').
    본문(reason)은 검색 단계의 요약이라 원문 읽기로 확인한 마감보다 믿을 수 없다. 남는 문장이 없으면 원래 글 대신 짧은 안내."""
    if not deadline or not reason:
        return reason
    y, m, d = (int(x) for x in deadline.split("-"))
    kept = []
    for sentence in _SENTENCE.split(reason):
        conflict = False
        if _DEADLINE_WORDS.search(sentence):
            for yy, mm, dd in _DATE_IN_TEXT.findall(sentence):
                mm_i, dd_i = int(mm), int(dd)
                if not (1 <= mm_i <= 12 and 1 <= dd_i <= 31):
                    continue
                if (mm_i, dd_i) != (m, d) or (yy and int(yy) != y):
                    conflict = True
        if not conflict:
            kept.append(sentence)
    return " ".join(kept).strip() or "마감일은 원문에서 확인하십시오."


def _value(entry: dict, key: str):
    part = entry.get(key)
    return part.get("value") if isinstance(part, dict) else None


def eligibility_from_page(entry: dict) -> dict:
    """원문에서 뽑은 칸 -> Notice.eligibility 모양. 근거 문장(quote)이 없는 값은 쓰지 않는다."""
    conditions, unresolved = [], []
    target_q = _quote(entry, "target")
    grades = _value(entry, "grades")
    gq = _quote(entry, "grades")
    if isinstance(grades, list) and gq:
        values = sorted({g for g in grades if isinstance(g, int) and 1 <= g <= 4})
        if values and values != [1, 2, 3, 4]:
            conditions.append({"field": "grade", "operator": "in", "value": values, "evidence": gq, "validation_status": "validated"})
    statuses = _value(entry, "statuses")
    sq = _quote(entry, "statuses")

    def enrollment(text: str, model_values: list | None):
        """대상 문구를 분석 규칙과 같은 대응표로 읽는다(D-057): 대학생은 재학만 확인됨이고 휴학은 미확인.
        반환: (조건 또는 None, 직접 확인할 근거 또는 None, 읽은 낱말이 있는가)."""
        tr = target.read(text, True)
        if tr.graduating and ENROLLED not in tr.conf:
            return None, text, True  # 졸업 예정자는 재학 상태로 판정할 수 없다 (D-046)
        if tr.conf:
            if model_values and not tr.univ:
                tr.conf |= {v for v in model_values if v in STATUSES}  # 대학생 낱말이 없으면 모델이 읽은 값을 쓴다
            if model_values is not None and len(tr.values) == len(STATUSES) and not tr.unconf:
                return None, None, True
            return status_condition(tr, text), None, True
        if tr.found:
            return None, text, True  # 대학원생·일반인 등 학적을 확인할 수 없는 대상
        return None, None, False

    if isinstance(statuses, list) and sq:
        values = [v for v in STATUSES if v in statuses]
        cond, check, found = enrollment(sq, values)
        if cond:
            conditions.append(cond)
        elif check:
            unresolved.append({"evidence": check, "note": None})
        elif values and len(values) < len(STATUSES):
            conditions.append({"field": "enrollment_status", "operator": "in", "value": values, "evidence": sq,
                               "validation_status": "validated"})
    if target_q and not any(c["field"] == "enrollment_status" for c in conditions)             and not (isinstance(statuses, list) and statuses and _GRADUATING.search(sq or "") is None):
        cond, check, found = enrollment(target_q, None)
        if cond:
            conditions.append(cond)
        elif check and not _GRADUATING.search(target_q):
            unresolved.append({"evidence": check, "note": None})
    school = _value(entry, "school_only")
    if isinstance(school, str) and school.strip():
        unresolved.append({"evidence": _quote(entry, "school_only") or f"{school.strip()[:40]} 학생만", "note": None})
    for limit in entry.get("other_limits") or []:
        q = limit.get("quote") if isinstance(limit, dict) else None
        if isinstance(q, str) and q.strip() and not _TEAM_RULE.search(q):
            unresolved.append({"evidence": " ".join(q.split())[:QUOTE_MAX], "note": None})
    open_q = _quote(entry, "open_to_all")
    # 나이 제한('만 29세 이하')과 학적으로 판정할 수 없는 한정어가 붙은 '누구나'('만 19세 이상이면 … 누구나')는
    # 프로필에 나이가 없어 판정할 수 없다. 공고 분석 규칙과 같게 직접 확인으로 둔다(D-057). 원문 읽기가 '누구나'(open_to_all)로
    # 답해도 마찬가지다(12/1 폰 확인: '만 19세 이상이면 … 누구나'가 찾기에서는 충족, 저장 뒤 분석에서는 확인 필요)
    for q in dict.fromkeys(x for x in (target_q, open_q) if x):
        read = target.read(q, True)
        for evidence in ([q] if read.age else []) + read.qualified:
            if not any(u["evidence"] == evidence for u in unresolved):
                unresolved.append({"evidence": evidence, "note": None})
    if not open_q and target_q:
        tt = target.read(target_q, True)
        if tt.whole or (_ANYONE.search(target_q) and "누구나" not in target_q and not tt.conf):
            open_q = target_q  # 신청 대상 전체를 수식하는 '누구나'만 적힌 응모 대상. '대학생이면 누구나'는 한정된 대상이다 (D-057)
    unrestricted = (_value(entry, "open_to_all") is True or open_q == target_q) and bool(open_q) and not conditions         and not unresolved
    return {
        "conditions": conditions,
        "unresolved_conditions": unresolved,
        # 응모 대상 문장을 읽었으면 학년·학적·학교 칸은 그 문장에서 다 본 것으로 둔다. 못 읽었으면 불완전
        "extraction_complete": bool(target_q) or unrestricted,
        "explicitly_unrestricted": unrestricted,
        "unrestricted_evidence": open_q if unrestricted else None,
    }


def graduating_only(item: dict) -> bool:
    """응모 대상이 졸업 예정자를 말하는 '확인 필요' 결과. 앱이 졸업 예정 안내를 붙이고 목록 뒤로 보낸다."""
    return item.get("verdict") == "needs_check" and bool(_GRADUATING.search(item.get("target") or ""))


# 같은 공고인지 (B+). 연도·기수·회차 숫자가 둘 다 있는데 겹치지 않으면 다른 회차다
_ROUND_MARKS = (
    re.compile(r"(?<!\d)(20\d{2})(?!\d)"),
    re.compile(r"(?<!\d)(\d{1,3})\s*기(?![가-힣])"),
    re.compile(r"(?<!\d)(\d{1,3})\s*회(?![가-힣])"),
    re.compile(r"(?<!\d)(\d{1,3})\s*차(?![가-힣])"),
)
_TITLE_WORD = re.compile(r"[0-9A-Za-z가-힣]+")
# 공고 이름에 흔히 붙는 말: 맞았는지 셀 때 뺀다
_TITLE_FILLER = frozenset("모집 안내 공고 공지 모집공고 모집안내 참가자 참가자모집 교육생 교육생모집 참여자 신청 접수 선발 참가".split())
# 많은 공고에 들어가는 말: 이것만 맞으면 같은 공고라고 보지 않는다
_TITLE_GENERIC = frozenset(
    "공모전 대학생 청년 교육 프로그램 대회 경진대회 해커톤 부트캠프 캠프 아이디어 ai sw it 데이터 활용 지원 사업 과정 활동 "
    "대외활동 멘토링 콘테스트 챌린지 서포터즈 기자단 인턴 인턴십 국비지원 무료 온라인".split())
SAME_TITLE_SHARE = 0.6


def _title_words(title: str) -> list[str]:
    words = []
    for w in _TITLE_WORD.findall(title.lower()):
        if len(w) >= 2 and not any(c.isdigit() for c in w) and w not in _TITLE_FILLER and w not in words:
            words.append(w)
    return words


def same_notice(title: str, page_title: str | None) -> bool:
    """결과 이름(title)과 원문의 공고 이름(page_title)이 같은 회차의 같은 공고인지.
    사이트 이름·[모집] 같은 머리말 차이는 넘어가고, 숫자가 다른 회차·여러 공고 모음 글·흔한 말만 겹치는 이름은 아니라고 본다."""
    if not title or not page_title:
        return False
    for mark in _ROUND_MARKS:
        a, b = set(mark.findall(title)), set(mark.findall(page_title))
        if a and b and not (a & b):
            return False
    words = _title_words(title)
    page = _norm_text(page_title)
    hit = [w for w in words if w in page]
    return bool(words) and len(hit) / len(words) >= SAME_TITLE_SHARE and any(w not in _TITLE_GENERIC for w in hit)


def unread_items(items: list[dict]) -> list[dict]:
    """원문 읽기를 못 했을 때: 출처로 확인된 결과만 판정 없이 보인다(출처 확인 안 된 결과는 B+로 확인할 길이 없어 뺀다)."""
    return [{**i, "verdict": None, "target": None, "organizer": None, "read": False} for i in items if i["verified"]]


def judge_items(items: list[dict], text: str, read_urls: list[str], profile: dict, today: date) -> tuple[list[dict], dict]:
    """원문 읽기 결과로 판정·마감·주최를 붙인다. (결과, 집계 {'read', 'excluded_not_met', 'dropped_past', 'dropped_unconfirmed'})."""
    try:
        data = extract_json(text)
    except ReportFormatError:
        data = {}
    opened = {_norm_url(u) for u in read_urls}
    entries = {}
    for e in data.get("items") if isinstance(data.get("items"), list) else []:
        if isinstance(e, dict) and isinstance(e.get("url"), str) and e.get("opened") is not False \
                and _norm_url(e["url"]) in opened:
            entries.setdefault(_norm_url(e["url"]), e)
    stats = {"read": 0, "excluded_not_met": 0, "dropped_past": 0, "dropped_unconfirmed": 0}
    out = []
    for item in items:
        item = {**item, "verdict": None, "target": None, "organizer": None, "read": False}
        entry = entries.get(_norm_url(item["url"]))
        if entry is None:
            if not item["verified"]:  # 출처로도 원문으로도 확인 못 함
                stats["dropped_unconfirmed"] += 1
                continue
            out.append(item)
            continue
        stats["read"] += 1
        item["read"] = True
        item["target"] = _quote(entry, "target")
        org = _value(entry, "organizer")
        if isinstance(org, str) and org.strip() and _quote(entry, "organizer"):
            item["organizer"] = " ".join(org.split())[:60]
        day = _parse_day(_value(entry, "deadline"))
        if day is not None and not any(f in (_quote(entry, "deadline") or "") for f in _date_forms(day)):
            day = None  # 원문 문장으로 확인 못 한 마감은 쓰지 않는다
        if not item["verified"] and not (same_notice(item["title"], _quote(entry, "title")) and (item["target"] or day)):
            stats["dropped_unconfirmed"] += 1
            continue
        if day is not None:
            if day < today:
                stats["dropped_past"] += 1
                continue
            if item["verified"]:  # 출처 확인 안 된 결과는 마감을 보이지 않는다(계약)
                item["deadline"] = day.isoformat()
        verdict, _ = evaluate(eligibility_from_page(entry), profile)
        item["reason"] = drop_conflicting_dates(item.get("reason") or "",
                                                item.get("deadline") or (day.isoformat() if day else None))
        if verdict == "not_met":
            stats["excluded_not_met"] += 1
            continue
        item["verdict"] = verdict
        out.append(item)
    # 원문을 읽고 판정한 것(충족 → 확인 필요 → 졸업 예정자 대상 확인 필요) → 읽지 못한 출처 확인 결과
    # → 출처 확인 안 된 결과. 졸업 예정자 대상은 판정은 확인 필요 그대로 두고(D-046) 순서만 뒤로(11/30 팀장)
    out.sort(key=lambda i: (not i["verified"], not i["read"], graduating_only(i), VERDICT_ORDER.get(i["verdict"], 2)))
    return out, stats


def build_read_message(items: list[dict]) -> str:
    return "열 링크:\n" + "\n".join(i["url"] for i in items)


def build_search_messages(profile: dict, body: dict, today: date) -> tuple[str, str]:
    """(system, user). 학생 기본 정보는 상세 분석과 같은 허용 목록(build_payload), 찾을 조건은 요청 값."""
    payload = build_payload(profile, {k: body[k] for k in ("period", "regions") if k in body})
    student = _student(payload)
    want: dict = {}
    if body.get("category"):
        want["공고 분류"] = _name("categories", body["category"])
    interests = [c for c in body.get("interests") or [] if _name("interests", c) != "미상"]
    if interests:
        want["관심 분야"] = [_name("interests", c) for c in interests[:5]]
    if payload.get("period"):
        want["가능한 시기"] = PERIOD_CHIPS[payload["period"]]
    if payload.get("regions"):
        want["갈 수 있는 지역"] = [REGION_CHIPS[c] for c in payload["regions"]]
    query = (body.get("query") or "").strip()
    if query:
        want["학생이 적은 한 줄"] = query
    material = {"오늘": today.isoformat(), "학생": student, "찾을 조건": want}
    if student.get("학교"):
        material["학교 공지"] = f"{student['학교']} 공지는 앱에서 따로 받음"
    return EXTERNAL_PROMPT, json.dumps(material, ensure_ascii=False, indent=1)


def request_external_search(uid: str, body: dict, deps: Deps, guest: bool = False) -> dict:
    from .service import AgentError, _add_spend, monthly_cap_krw, utc_z  # 순환 import 피함

    if not isinstance(body, dict) or schema_errors("external_search_request", body):
        raise AgentError("invalid_argument")
    if len((body.get("query") or "").strip()) > QUERY_MAX:
        raise AgentError("invalid_argument")
    profile = deps.profiles.get(uid)
    if profile is None or not profile.get("agent_consent"):
        raise AgentError("consent_required")
    month = deps.month_kst()
    if deps.spend.get(month) >= monthly_cap_krw():
        raise AgentError("unavailable")
    now = deps.clock.now()
    request_id = body["request_id"]

    def do_reserve(state):
        result = reserve(state or signup(now, guest), EXTERNAL_SEARCH, request_id, now, guest)
        return result.state, result.status

    status = deps.credits.update(uid, do_reserve)
    if status == "insufficient":
        raise AgentError("insufficient_credits")
    if status == "in_progress":
        raise AgentError("request_in_progress")
    if status == "duplicate":  # 결과를 저장하지 않으므로 다시 줄 것이 없다. 이미 차감된 요청
        raise AgentError("not_found")

    def finish(succeeded: bool):
        def fn(state):
            result = settle(state or signup(now, guest), request_id, succeeded, now, ref="external_search", guest=guest)
            return result.state, result.status

        return deps.credits.update(uid, fn)

    provider = deps.llm or get_provider()
    try:
        if not hasattr(provider, "web_search"):
            raise LLMError("이 제공자는 웹 검색을 하지 않습니다")
        system, user = build_search_messages(profile, body, deps.today_kst())
        result = provider.web_search(system, user)
        _add_spend(deps, month, result.usage.cost_krw)
        items, stats = ground_items(result.text, result.sources, deps.today_kst())
        excluded = 0
        read_cost = 0.0
        if items and hasattr(provider, "read_pages"):
            try:  # 원문 읽기는 덧붙이는 단계. 실패해도 검색 결과는 준다
                read = provider.read_pages(READ_PROMPT, build_read_message(items))
                _add_spend(deps, month, read.usage.cost_krw)
                read_cost = read.usage.cost_krw or 0.0
                items, jstats = judge_items(items, read.text, read.read_urls, profile, deps.today_kst())
            except Exception as exc:
                log.warning("external read failed harness=%s error=%s", EXTERNAL_VERSION, type(exc).__name__)
                usage = getattr(exc, "usage", None)
                if usage is not None:
                    _add_spend(deps, month, usage.cost_krw)
                kept = unread_items(items)
                jstats = {"read": 0, "excluded_not_met": 0, "dropped_past": 0,
                          "dropped_unconfirmed": len(items) - len(kept), "read_failed": 1}
                items = kept
            excluded = jstats["excluded_not_met"]
            stats.update({f"j_{k}": v for k, v in jstats.items()})
        else:
            items = unread_items(items)
    except Exception as exc:  # 원문·한 줄 입력은 로그에 남기지 않는다
        log.warning("external search failed harness=%s error=%s", EXTERNAL_VERSION, type(exc).__name__)
        usage = getattr(exc, "usage", None)
        if usage is not None:
            _add_spend(deps, month, usage.cost_krw)
        finish(False)
        raise AgentError("unavailable") from None
    charged = bool(items)
    finish(charged)  # 찾은 것이 없으면 환불
    log.info("external search done harness=%s provider=%s sources=%d %s cost_krw=%s read_cost_krw=%s charged=%s",
             EXTERNAL_VERSION, result.usage.provider, len(result.sources),
             " ".join(f"{k}={v}" for k, v in stats.items()), result.usage.cost_krw, read_cost, charged)
    return {"items": items, "charged": charged, "excluded_not_met": excluded, "searched_at": utc_z(now)}
