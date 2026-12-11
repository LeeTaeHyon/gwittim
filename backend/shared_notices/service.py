"""카카오톡 공고 수동 전달: 가린 글을 받아 분석·저장하고 본인 목록을 돌려준다 (docs/kakao-manual-share-spec.md).

- 앱이 기기에서 먼저 가린 글을 보낸다. 서버도 같은 파이썬 파서로 한 번 더 확인하고 가린 뒤 저장한다 (D-036과 같은 원칙).
- 개인 알림·잡음이면 분석·저장하지 않는다. LLM 호출·크레딧 차감 없음.
- 분석은 알림톡 분석기(Gemma 없음)를 쓴다. 연도 없는 날짜는 넘긴 날(KST) 기준 가까운 해로 읽는다 (D-019).
- 원문 이미지는 받지 않는다. 글·uid·분석 결과는 로그에 남기지 않는다.
- 글 종류(notice_kind): 신청·접수·모집 말도 마감도 없는 글은 안내 글(info), 그 밖은 신청 글(application) (D-068).
  앱이 안내 글이면 지원 전 체크리스트를 숨긴다. 조건 추출 결과(eligibility)는 그대로 저장·반환한다.
- 혜택(benefits): '혜택:'이 항목 이름인 줄(또는 그 아래 글머리 항목)을 최대 3개 뽑는다. 그 줄이 마감 설명
  (deadline_note, '선착순' 등)으로 잡혔으면 넘긴 공고에서만 지운다. 공용 공고 분석(rules.py)은 그대로 (D-068).
- 학교 밖 찾기에서 저장한 결과는 입력 방법 web_search (D-095). 카톡 넘기기 동의(consent_version)를 받지 않고 문서에도 넣지 않는다.
  글에 웹 주소가 있어야 하고, 개인 알림·잡음 거르기는 건너뛴다. 가리기는 하되 웹 주소 안은 가리지 않는다. 분류 모델 학습에 쓰지 않는다.
"""
from __future__ import annotations

import hashlib
import logging
import re
import secrets
from datetime import datetime, timedelta, timezone
from typing import TYPE_CHECKING

from backend.analysis.kakao import KakaoAnalyzer
from backend.analysis.notice import build_notice
from backend.classifier.cascade import MODEL_VERSION
from backend.collectors.common import RawRecord, content_hash
from backend.collectors.mjc_kakao.parser import classify as kakao_kind
from backend.collectors.mjc_kakao.parser import clean_body, mask, title_of
from backend.contracts import schema_errors
from backend.recommendation import evaluate

if TYPE_CHECKING:
    from backend.api.deps import Deps

log = logging.getLogger("gwittim.shared_notices")

SOURCE_ID = "user_share"
WEB_SEARCH = "web_search"  # 학교 밖 찾기에서 저장한 결과 (D-095)
SHARE_CONSENT_VERSION = "2026-11-26"  # 동의 문구가 바뀌면 올린다. 앱 shareConsentVersion과 같아야 한다
DAILY_LIMIT = 30
LIST_LIMIT = 50
DEFAULT_TITLE = "카카오톡에서 넘긴 공고"

_BRACKET_LINE_RE = re.compile(r"\[([^\]]*)\]")
_TITLE_WORDS = ("안내", "결과", "모집", "공지", "신청", "접수", "선발", "개최", "특강", "행사", "대회", "공모")
# 제목이 아니라 머리표로 쓰는 낱말('[공지]', '[필독 공지]', '[긴급 안내]'). 괄호 안이 이 낱말뿐이면 제목으로 쓰지 않는다
_TAG_WORDS = frozenset(
    _TITLE_WORDS + ("공지사항", "알림", "필독", "긴급", "중요", "재공지", "재안내", "정정", "수정", "추가", "홍보", "참고", "이벤트")
)
_SHORT_BRACKET = 5  # 괄호 안이 공백 빼고 이 글자 수 이하면 머리표로 본다


def shared_title(masked: str) -> str:
    """넘긴 글 제목. 첫 줄이 제목처럼 보이는 대괄호 한 줄이면 괄호를 벗겨 쓴다.
    짧은 기관 태그나 '[공지]'·'[안내]'·'[필독 공지]' 같은 머리표는 기존 title_of(다음 줄)."""
    first = next((l.strip() for l in masked.splitlines() if l.strip()), "")
    m = _BRACKET_LINE_RE.fullmatch(first)
    if m:
        inner = m.group(1).strip()
        flat = re.sub(r"\s+", "", inner)
        tag = len(flat) <= _SHORT_BRACKET or all(w in _TAG_WORDS for w in inner.split())
        if inner and not tag and (any(w in inner for w in _TITLE_WORDS) or len(flat) > 15):
            return inner[:80]
    return title_of(masked, "") or DEFAULT_TITLE
# 분석·저장하지 않는 종류 (개인 알림·잡음). participant(참여 학생 대상 안내)는 본인이 받은 글이라 분석한다
NOT_ANALYZED = {"personal_course", "personal_account", "noise"}

# 신청 글로 보는 말 (D-068). '지원' 단독은 세지 않는다('교수학습지원', '지원센터', '지원금')
_APPLICATION_WORDS = re.compile(r"신청|접수|모집|응모|지원서|지원자|지원\s*자격|지원\s*방법|지원하")

# 혜택 (D-068). 줄 앞 번호·기호·이모지를 뺀 뒤 '(참여|참가|수료|이벤트 등)? 혜택:'으로 시작하는 줄만 본다.
# '혜택'이 문장 중간에 나오는 줄("의료복지 혜택을 만나보세요")은 세지 않는다.
# 앞말 '참가자·참여자·선발'은 11/30 캡처 40장 측정에서 실제로 쓰인 항목 이름이라 넣었다
BENEFITS_MAX = 3
BENEFIT_MAX_LEN = 80
_LINE_HEAD_RE = re.compile(r"^(?:\s|\d{1,2}\s*[.)]|[①-⑳]|[^\w\s])+")
_BENEFIT_LABEL_RE = re.compile(r"^(?:참여자?|참가자?|수료|이벤트|선발)?\s*혜택\s*[:：]\s*(.*)$")
_BENEFIT_BULLET_RE = re.compile(r"^[-•○·●]\s*(.+)$")
_NUMBERED_RE = re.compile(r"^(?:\d{1,2}\s*[.)]|[①-⑳])")
_FIELD_LABEL_RE = re.compile(r"^[가-힣A-Za-z][가-힣A-Za-z\s]{0,14}[:：]")

_KST = timezone(timedelta(hours=9), "Asia/Seoul")
_EMPTY_PROFILE = {
    "university_id": None,
    "major_id": None,
    "grade": None,
    "enrollment_status": None,
    "interest_ids": [],
    "target_role_ids": [],
}
_analyzer: KakaoAnalyzer | None = None


class ShareError(Exception):
    """code는 api_error 계약의 오류 코드."""

    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


def _get_analyzer() -> KakaoAnalyzer:
    global _analyzer
    if _analyzer is None:
        _analyzer = KakaoAnalyzer(gemma=None)  # 서버에 Gemma 없음: 애매해도 모델 답 그대로
    return _analyzer


def _day_start_iso(now: datetime) -> str:
    start = now.astimezone(_KST).replace(hour=0, minute=0, second=0, microsecond=0)
    return start.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _text_hash(masked: str) -> str:
    """공백을 정리한 가린 본문의 해시. 같은 글을 다시 붙여넣었는지 가리는 기준."""
    return hashlib.sha256(" ".join(masked.split()).encode("utf-8")).hexdigest()


def notice_kind(notice: dict, text: str) -> str:
    """안내 글(info) / 신청 글(application). 신청 시작·마감이 없고 가린 본문에 신청 말이 없을 때만 안내 글.
    애매하면 신청 글(체크리스트를 보여 주는 쪽). '신청하신 분들께' 같은 신청자 안내도 신청 글로 남는다(알려진 한계)."""
    if notice.get("application_deadline") or notice.get("application_start"):
        return "application"
    return "application" if _APPLICATION_WORDS.search(text or "") else "info"


def _norm(line: str) -> str:
    return " ".join(line.split())


def _clip(text: str) -> str:
    text = _norm(text)
    return text if len(text) <= BENEFIT_MAX_LEN else text[: BENEFIT_MAX_LEN - 1].rstrip() + "…"


def _is_continuation(line: str) -> bool:
    return bool(line) and not _NUMBERED_RE.match(line) and not _BENEFIT_BULLET_RE.match(line) and not _FIELD_LABEL_RE.match(
        _LINE_HEAD_RE.sub("", line)
    )


def _benefit_lines(text: str) -> list[tuple[str, str | None]]:
    """혜택 줄 (원문 줄, 혜택 내용) 목록. 콜론 뒤가 빈 '혜택:' 줄은 내용 None으로 넣고, 아래 글머리 항목을 각각 넣는다."""
    out: list[tuple[str, str | None]] = []
    lines = (text or "").splitlines()
    i = 0
    while i < len(lines):
        line = lines[i].strip()
        m = _BENEFIT_LABEL_RE.match(_LINE_HEAD_RE.sub("", line))
        i += 1
        if not m:
            continue
        value = m.group(1).strip()
        if value:
            # 쉼표로 끝나 다음 줄에 이어지면 한 줄만 붙인다(빈 줄·번호·글머리·'항목명:' 줄은 붙이지 않음)
            if value.endswith(",") and i < len(lines) and _is_continuation(lines[i].strip()):
                value = f"{value} {lines[i].strip()}"
                i += 1
            out.append((line, value))
            continue
        out.append((line, None))
        # 'N. 혜택:' 아래 항목: 빈 줄·다음 번호 항목·다음 '항목명:' 줄 전까지의 글머리(-·•·○) 줄
        while i < len(lines):
            sub = lines[i].strip()
            if not sub or _NUMBERED_RE.match(sub):
                break
            bullet = _BENEFIT_BULLET_RE.match(sub)
            if bullet is None and _FIELD_LABEL_RE.match(_LINE_HEAD_RE.sub("", sub)):
                break
            if bullet:
                out.append((sub, bullet.group(1).strip()))
            i += 1
    return out


def benefits(text: str) -> list[str]:
    """가린 본문의 혜택. 본문 순서, 같은 내용은 하나, 최대 3개·각 80자 (D-068)."""
    out: list[str] = []
    for _, value in _benefit_lines(text):
        if value and (v := _clip(value)) and v not in out:
            out.append(v)
    return out[:BENEFITS_MAX]


# 넘긴 글에 적힌 웹 주소. 학교 밖 찾기 결과를 저장하면 '원문: https://…' 줄이 붙는다(11/30)
_WEB_URL_RE = re.compile(r"https?://[^\s<>\"'()\[\]]+", re.I)


def _web_url(text: str) -> str | None:
    m = _WEB_URL_RE.search(text)
    return m.group(0).rstrip(".,;:!?") if m else None


def _mask_outside_urls(text: str) -> str:
    """웹 주소(_WEB_URL_RE)는 그대로 두고 나머지만 가린다 (D-095).
    주소 안 날짜형 번호(?seq=2025121101)가 학번으로 가려져 링크가 잘리는 것을 막는다."""
    out: list[str] = []
    pos = 0
    for m in _WEB_URL_RE.finditer(text):
        out.append(mask(text[pos : m.start()], ()))
        out.append(m.group(0))
        pos = m.end()
    out.append(mask(text[pos:], ()))
    return "".join(out)


def shared_notice(notice: dict, text: str, input: str | None = None) -> dict:
    """넘긴 공고의 Notice. 고칠 것이 있으면 사본을 돌려준다(원래 dict는 그대로).

    - 혜택 줄이 마감 설명(deadline_note)으로 잡혔으면 지운다(진짜 마감 설명은 그대로).
    - 캡처 글자 인식(share_image_ocr)으로 넘긴 글의 주소(apply_url)는 비운다. l·I·1 오인식이 있어 누르는 링크로 쓰지 않는다(D-068).
    - 그 밖의 입력에서 학교 사이트 주소가 없으면 글에 처음 나오는 웹 주소(http·https)를 원문 링크로 쓴다.
      학교 밖 찾기 결과를 저장한 글을 저장함에서 다시 열 수 있게(11/30 팀장 A안).
    """
    out = notice
    if input == "share_image_ocr" and notice.get("apply_url") is not None:
        out = {**out, "apply_url": None}
    elif input != "share_image_ocr" and out.get("apply_url") is None and (url := _web_url(text)):
        out = {**out, "apply_url": url}
    note = out.get("deadline_note")
    if not note:
        return out
    benefit_lines = {_norm(line) for line, _ in _benefit_lines(text)}
    if _norm(note) in benefit_lines or _BENEFIT_LABEL_RE.match(_LINE_HEAD_RE.sub("", note.strip())):
        return {**out, "deadline_note": None}
    return out


def _item(doc: dict, profile: dict | None) -> dict:
    status, results = evaluate(doc["notice"]["eligibility"], profile or _EMPTY_PROFILE)
    # 예전 문서(값 없음)는 저장된 가린 본문으로 계산한다. 기존 데이터는 고치지 않는다
    text = doc.get("text", "")
    kind = doc.get("notice_kind") or notice_kind(doc["notice"], text)
    found = doc["benefits"] if isinstance(doc.get("benefits"), list) else benefits(text)
    item = {
        "id": doc["id"],
        "created_at": doc["created_at"],
        "input": doc["input"],
        "notice": shared_notice(doc["notice"], text, doc.get("input")),  # 예전 문서도 조회 때 같은 규칙
        "eligibility": {"eligibility_status": status, "condition_results": results},
        "notice_kind": kind,
        "benefits": found,
    }
    # 가린 본문(본인 응답에만). 예전 문서에 없으면 빈 문자열 대신 필드를 뺀다(D-091)
    if isinstance(text, str) and text.strip():
        item["text"] = text
    return item


def submit(uid: str, body: dict, deps: Deps) -> dict:
    """가린 글 → 분석·저장 → 응답 항목. 개인 알림이면 {'stored': False, 'reason': 'personal_notice'}."""
    if not isinstance(body, dict) or schema_errors("shared_notice_request", body):
        raise ShareError("invalid_argument")
    web = body["input"] == WEB_SEARCH
    # 웹에서 찾은 결과는 카톡 넘기기 동의를 받지 않는다(계약이 consent_version을 막음, D-095)
    if not web and body["consent_version"] != SHARE_CONSENT_VERSION:
        raise ShareError("consent_required")

    cleaned = clean_body({"lines": body["text"].splitlines()})
    # 서버에는 받는 사람 이름 목록이 없다. 기기가 이름까지 가렸고, 학번·수강 과목 같은 규칙은 이름 없이도 걸린다.
    # 웹 결과는 공개 공고 요약이라 낱말 하나로 거절되지 않게 이 거르기를 건너뛴다(가리기는 아래에서 그대로)
    if not web and kakao_kind(cleaned, ()) in NOT_ANALYZED:
        return {"stored": False, "reason": "personal_notice"}

    # 웹 결과는 원문 주소를 가리지 않는다(주소 밖 본문은 그대로 가림)
    masked = _mask_outside_urls(cleaned) if web else mask(cleaned, ())
    if web and _web_url(masked) is None:
        raise ShareError("invalid_argument")  # 원문 버튼이 비지 않게
    # 같은 사용자가 같은 글을 다시 넘기면 새로 저장하지 않고 기존 항목을 돌려준다(하루 상한에도 세지 않는다)
    digest = _text_hash(masked)
    for old in deps.shared.list(uid):
        if _text_hash(old.get("text", "")) == digest:
            return _item(old, deps.profiles.get(uid))

    now = deps.clock.now()
    if deps.shared.count_since(uid, _day_start_iso(now)) >= DAILY_LIMIT:
        raise ShareError("rate_limited")

    today = deps.today_kst()
    now_iso = deps.now_iso()
    share_id = secrets.token_urlsafe(16)  # 서버 생성, 추측 불가
    raw = {
        "schema_version": "1.0",
        "source_id": SOURCE_ID,
        "source_notice_id": share_id,
        "source_url": None,
        "title": shared_title(masked),
        "body_text": masked,
        # 카톡 공유 글에는 발송일이 없다. 넘긴 날을 기준일로 쓴다(알려진 한계). 시각·시간대는 모름
        "published": {
            "date": today.isoformat(),
            "time": None,
            "timezone": None,
            "precision": "date",
            "evidence": (
                f"웹에서 찾아 저장한 날 {today.isoformat()}" if web else f"카카오톡에서 넘긴 날 {today.isoformat()}"
            ),
        },
        "collected_at": now_iso,
        "content_hash": "",
        "source_fields": {"input": body["input"]},
        "attachments": [],
    }
    raw["content_hash"] = content_hash(raw)
    if schema_errors("raw_notice", raw):
        log.warning("shared raw invalid")
        raise ShareError("unavailable")

    record = RawRecord(f"{SOURCE_ID}|{share_id}", raw, raw["content_hash"], 1, now_iso, now_iso)
    try:
        notice, issues = build_notice(record, today=today, analyzer=_get_analyzer())
    except Exception as exc:  # 분석 실패는 저장하지 않는다. 글은 로그에 남기지 않는다
        log.warning("shared analysis failed error=%s", type(exc).__name__)
        raise ShareError("unavailable") from None
    if issues:
        # 검증 문제가 있어도 본인에게는 보여 준다. build_notice가 review_pending으로 두었다(게시 상태 아님)
        log.info("shared notice issues=%d", len(issues))
    # 혜택 줄이 마감 설명으로 잡힌 경우 지우고, 캡처 입력이면 주소를 비운다 (D-068)
    notice = shared_notice(notice, masked, body["input"])

    doc = {
        "id": share_id,
        "created_at": now_iso,
        "input": body["input"],
        "text": masked,  # 가린 본문. 학습용으로 저장(web_search는 학습에 쓰지 않음, D-095)
        "notice": notice,
        "notice_kind": notice_kind(notice, masked),
        "benefits": benefits(masked),
        "analysis_version": notice["analysis_version"],
        "model_version": MODEL_VERSION,
    }
    if not web:
        doc["consent_version"] = body["consent_version"]
    if body["input"] == "share_image_ocr":
        doc["ocr_edited"] = body["ocr_edited"]
    try:
        deps.shared.put(uid, doc)
    except Exception as exc:
        log.warning("shared store failed error=%s", type(exc).__name__)
        raise ShareError("unavailable") from None
    return _item(doc, deps.profiles.get(uid))


def list_items(uid: str, deps: Deps) -> dict:
    profile = deps.profiles.get(uid)
    return {
        "items": [_item(d, profile) for d in deps.shared.list(uid)[:LIST_LIMIT]],
        "next_cursor": None,
        "generated_at": deps.now_iso(),
    }


def delete_item(uid: str, share_id: str, deps: Deps) -> None:
    """본인 경로에서만 지운다. 없거나 남의 것이면 아무 일도 하지 않는다(반복 요청 안전)."""
    deps.shared.delete(uid, share_id)
