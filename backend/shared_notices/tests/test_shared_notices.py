"""카카오톡 공고 수동 전달 API (D-058). 합성 글만 쓴다. LLM·실제 저장소는 쓰지 않는다."""
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient

from backend.api import Deps, FakeTokenVerifier, InMemoryNotices, InMemoryProfiles, InMemorySaved, create_app
from backend.contracts import schema_errors
from backend.shared_notices.service import DAILY_LIMIT, SHARE_CONSENT_VERSION
from backend.sources import source_config

ALICE = {"Authorization": "Bearer token-alice"}
BOB = {"Authorization": "Bearer token-bob"}
GUEST = {"Authorization": "Bearer token-guest"}

TEXT = (
    "[합성 샘플] 취업 역량 강화 특강 안내\n"
    "안녕하세요. 합성 대학 취업지원센터입니다.\n"
    "- 신청 기간: 12월 3일(목)까지\n"
    "- 특강 일시: 12월 10일(목) 14시\n"
    "- 신청 방법: 합성 학교 사이트에서 신청\n"
    "- 대상: 재학생 누구나"
)


class Clock:
    def __init__(self):
        self.moment = datetime(2026, 11, 26, 3, 5, tzinfo=timezone.utc)  # KST 11/26 12:05

    def now(self):
        return self.moment


@pytest.fixture
def clock():
    return Clock()


@pytest.fixture
def deps(clock):
    return Deps(
        verifier=FakeTokenVerifier({"token-alice": "alice", "token-bob": "bob"}, guest_tokens={"token-guest": "guest"}),
        notices=InMemoryNotices({}),
        profiles=InMemoryProfiles(),
        saved=InMemorySaved(),
        clock=clock,
    )


@pytest.fixture
def client(deps):
    return TestClient(create_app(deps))


def body(text=TEXT, input="paste", **extra):
    return {"text": text, "input": input, "consent_version": SHARE_CONSENT_VERSION, **extra}


def variant(n):
    """같은 글을 다시 넘기면 묶이므로, 여러 건이 필요한 시험은 본문을 달리한다."""
    return TEXT + f"\n- 문의 번호: {n}번 창구"


def post(client, payload, headers=ALICE):
    return client.post("/v1/shared-notices", headers=headers, json=payload)


def error_code(resp):
    assert schema_errors("api_error", resp.json()) == []
    return resp.json()["error"]["code"]


def test_submit_analyzes_and_returns_item(client, deps):
    resp = post(client, body())
    assert resp.status_code == 200
    item = resp.json()
    assert schema_errors("shared_notice_response", item) == []
    notice = item["notice"]
    assert notice["source_id"] == "user_share" and notice["source_url"] is None
    assert notice["published"]["timezone"] is None and notice["published"]["date"] == "2026-11-26"
    assert notice["application_deadline"]["date"] == "2026-12-03"
    assert notice["application_deadline"]["timezone"] is None  # 사용자 입력 출처라 시간대를 확정하지 않는다
    assert notice["title"].startswith("[합성 샘플]")
    assert item["input"] == "paste"
    assert item["eligibility"]["eligibility_status"] == "needs_check"  # 프로필이 없으면 확인 필요
    [stored] = deps.shared.list("alice")
    assert stored["id"] == item["id"] and stored["consent_version"] == SHARE_CONSENT_VERSION
    assert stored["analysis_version"] == notice["analysis_version"] and stored["model_version"]


def test_no_llm_and_no_credits(client, deps):
    post(client, body())
    assert deps.credits.states == {}  # 크레딧 상태를 만들지도 차감하지도 않는다


def test_source_has_no_school_or_timezone():
    cfg = source_config("user_share")
    assert cfg.university_id is None and cfg.timezone is None


def test_eligibility_uses_current_profile(client):
    profile = {
        "university_id": None,
        "major_id": None,
        "grade": None,
        "enrollment_status": "enrolled",
        "interest_ids": [],
        "target_role_ids": [],
    }
    assert client.put("/v1/profile", headers=ALICE, json=profile).status_code == 200
    item = post(client, body()).json()
    assert item["eligibility"]["eligibility_status"] == "met"
    listed = client.get("/v1/shared-notices", headers=ALICE).json()
    assert listed["items"][0]["eligibility"]["eligibility_status"] == "met"


@pytest.mark.parametrize(
    "text",
    [
        "[합성 과목] 합성프로그래밍 801반 학습 안내입니다.\n아직 수강하지 않았습니다. 수강기한 안에 수강해 주십시오.",
        "[합성 센터] 합성 자격시험 결과 안내\n2024000001 학생의 결과: 합격 처리가 완료되었습니다. 확인해 주십시오.",
        "안녕하세요. 합성 센터입니다.\n문의: 합성센터 000-0000\n[합성 센터]",  # 인사·문의·머리말뿐인 빈 템플릿
    ],
)
def test_personal_or_noise_is_not_analyzed_or_stored(client, deps, text):
    resp = post(client, body(text=text))
    assert resp.status_code == 200
    assert resp.json() == {"stored": False, "reason": "personal_notice"}
    assert schema_errors("shared_notice_response", resp.json()) == []
    assert deps.shared.docs == {}


def test_server_masks_again_before_storing(client, deps):
    leaked = TEXT + "\n- 문의: 학번 2024123456, 010-1234-5678\n- 담당교수: 김합성"
    item = post(client, body(text=leaked)).json()
    [stored] = deps.shared.list("alice")
    dumped = repr(stored) + repr(item)
    for secret in ("2024123456", "010-1234-5678", "김합성"):
        assert secret not in dumped
    assert "<학번>" in stored["text"] and "<휴대폰>" in stored["text"] and "<교수>" in stored["text"]


def test_year_less_dates_follow_share_day(client, clock):
    clock.moment = datetime(2026, 12, 20, 3, 0, tzinfo=timezone.utc)  # 연말에 넘긴 '1월' 마감은 다음 해로 읽는다
    text = "[합성 샘플] 합성 장학 신청 안내\n- 신청 기간: 1월 8일(금)까지\n- 대상: 재학생 누구나 신청 가능"
    notice = post(client, body(text=text)).json()["notice"]
    assert notice["application_deadline"]["date"] == "2027-01-08"
    assert notice["published"]["date"] == "2026-12-20"


def test_daily_limit_then_next_day(client, clock):
    for n in range(DAILY_LIMIT):
        assert post(client, body(variant(n))).status_code == 200
    resp = post(client, body(variant(99)))
    assert resp.status_code == 429 and error_code(resp) == "rate_limited"
    assert post(client, body(variant(99)), BOB).status_code == 200  # 사람마다 센다
    clock.moment += timedelta(days=1)
    assert post(client, body(variant(99))).status_code == 200


def test_guest_can_submit(client, deps):
    assert post(client, body(), GUEST).status_code == 200
    assert len(deps.shared.list("guest")) == 1


def test_consent_version_must_match(client, deps):
    resp = post(client, {**body(), "consent_version": "1999-01-01"})
    assert resp.status_code == 403 and error_code(resp) == "consent_required"
    assert deps.shared.docs == {}


@pytest.mark.parametrize(
    "payload",
    [
        {"input": "paste", "consent_version": SHARE_CONSENT_VERSION},  # 글 없음
        body(text="너무 짧은 글"),
        body(text="가" * 5001),
        body(input="clipboard_image"),
        body(input="share_image_ocr"),  # ocr_edited 없음
        body(ocr_edited=True),  # OCR이 아닌데 ocr_edited
        {**body(), "image": "synthetic"},  # 이미지는 받지 않는다
    ],
)
def test_invalid_requests(client, deps, payload):
    resp = post(client, payload)
    assert resp.status_code == 400 and error_code(resp) == "invalid_argument"
    assert deps.shared.docs == {}


def test_ocr_request_records_edit_flag(client, deps):
    assert post(client, body(input="share_image_ocr", ocr_edited=True)).status_code == 200
    [stored] = deps.shared.list("alice")
    assert stored["input"] == "share_image_ocr" and stored["ocr_edited"] is True


def test_requires_login(client):
    assert client.post("/v1/shared-notices", json=body()).status_code == 401
    assert client.get("/v1/shared-notices").status_code == 401
    assert client.delete("/v1/shared-notices/x").status_code == 401


def test_list_is_mine_only_newest_first(client, clock):
    first = post(client, body(variant(1))).json()["id"]
    clock.moment += timedelta(minutes=1)
    second = post(client, body(variant(2))).json()["id"]
    post(client, body(), BOB)
    mine = client.get("/v1/shared-notices", headers=ALICE).json()
    assert schema_errors("shared_notice_list_response", mine) == []
    assert [i["id"] for i in mine["items"]] == [second, first]
    assert len(client.get("/v1/shared-notices", headers=BOB).json()["items"]) == 1


def test_cannot_delete_others_and_delete_is_repeatable(client):
    mine = post(client, body()).json()["id"]
    assert client.delete(f"/v1/shared-notices/{mine}", headers=BOB).status_code == 204
    assert len(client.get("/v1/shared-notices", headers=ALICE).json()["items"]) == 1  # 남의 삭제는 아무 일도 하지 않음
    assert client.delete(f"/v1/shared-notices/{mine}", headers=ALICE).status_code == 204
    assert client.delete(f"/v1/shared-notices/{mine}", headers=ALICE).status_code == 204
    assert client.get("/v1/shared-notices", headers=ALICE).json()["items"] == []


def test_account_deletion_removes_shared_notices(client, deps):
    post(client, body())
    post(client, body(), BOB)
    assert client.delete("/v1/profile", headers=ALICE).status_code == 204
    assert "alice" not in deps.shared.docs and "bob" in deps.shared.docs


def test_not_mixed_into_public_recommendations(client):
    post(client, body())
    assert client.get("/v1/recommendations", headers=BOB).json()["items"] == []
    assert client.get("/v1/recommendations", headers=ALICE).json()["items"] == []


def test_same_text_again_returns_existing_item(client, deps, clock):
    first = post(client, body()).json()
    clock.moment += timedelta(minutes=5)
    spaced = "  " + TEXT.replace("\n", "\n\n").replace(" ", "  ") + "\n"
    again = post(client, body(text=spaced)).json()  # 공백·줄 바꿈만 다름
    assert again["id"] == first["id"] and again["created_at"] == first["created_at"]
    assert schema_errors("shared_notice_response", again) == []
    assert len(deps.shared.list("alice")) == 1
    assert post(client, body(), BOB).json()["id"] != first["id"]  # 다른 사람은 따로 저장


def test_duplicate_does_not_count_toward_daily_limit(client, deps):
    for n in range(DAILY_LIMIT - 1):
        assert post(client, body(variant(n))).status_code == 200
    for _ in range(5):
        assert post(client, body(variant(0))).status_code == 200  # 묶인 요청은 세지 않는다
    assert post(client, body(variant(500))).status_code == 200  # 마지막 한 건은 아직 가능
    assert post(client, body(variant(501))).status_code == 429


def test_account_lines_are_masked_before_store(client, deps):
    text = TEXT + "\n- 입금 계좌: 국민은행 123456-78-901234 (홍길동)\n- 참가비 30,000원"
    resp = post(client, body(text=text))
    stored = deps.shared.list("alice")[0]["text"]
    assert "123456" not in stored and "홍길동" not in stored
    assert "<계좌>" in stored and "30,000원" in stored
    assert "123456" not in str(resp.json())


# ── 안내 글 구분 (D-068, docs/kakao-capture-ocr-spec.md §4) ──

INFO_TEXT = (
    "[합성 샘플] 합성학과 학생회장 선거 결과 안내\n"
    "학생회장 찬반 투표 결과 찬성 40표, 반대 5표로 선출안이 승인되었습니다.\n"
    "투표에 참여해 주신 모든 학우 여러분께 감사드립니다.\n"
    "제1대 합성학과 학생회"
)


@pytest.mark.parametrize(
    "notice, text, kind",
    [
        ({}, "투표 결과를 알려 드립니다. 감사합니다.", "info"),  # 신청 말·마감 없음
        ({"application_deadline": {"date": "2026-12-03"}}, "행사 안내입니다. 12월 3일까지 회신 바랍니다.", "application"),  # 마감만
        ({"application_start": {"date": "2026-12-01"}}, "행사 안내입니다.", "application"),  # 신청 시작만
        ({}, "선착순으로 접수합니다.", "application"),  # 신청 말만
        ({}, "합성대학 교수학습지원 채널에서 안내드립니다. 내일 특강이 진행됩니다.", "info"),  # '지원' 단독은 세지 않음
        ({}, "지원센터 방문 시 지원금 안내를 받으실 수 있습니다.", "info"),
        ({}, "지원 자격: 재학생", "application"),
        ({}, "지원방법은 아래 링크", "application"),
        ({}, "많이 지원하세요!", "application"),
        ({}, "신청하신 분들께 장소를 안내드립니다.", "application"),  # 신청자 안내는 신청 글로 남는다(알려진 한계)
    ],
)
def test_notice_kind_rules(notice, text, kind):
    from backend.shared_notices.service import notice_kind

    assert notice_kind(notice, text) == kind


def test_info_notice_is_stored_and_returned_with_eligibility(client, deps):
    item = post(client, body(text=INFO_TEXT)).json()
    assert schema_errors("shared_notice_response", item) == []
    assert item["notice_kind"] == "info"
    assert "eligibility" in item and "condition_results" in item["eligibility"]  # 조건 결과는 그대로 준다
    [stored] = deps.shared.list("alice")
    assert stored["notice_kind"] == "info"
    listed = client.get("/v1/shared-notices", headers=ALICE).json()
    assert schema_errors("shared_notice_list_response", listed) == []
    assert listed["items"][0]["notice_kind"] == "info"


def test_application_notice_kind(client):
    assert post(client, body()).json()["notice_kind"] == "application"


def test_year_end_assembly_stays_application(client):
    """후속 명세 §7 종강총회형 합성 글: 신청 말은 없지만 입금 마감이 있어 신청 글로 남는다."""
    text = (
        "[합성 샘플] 합성학과 연합종강총회 안내\n"
        "일시: 12월 14일(월) 18시\n"
        "참가비 30,000원, 11월 27일 18시까지 입금 바랍니다.\n"
        "입금계좌: 국민은행 123456-78-901234 (홍길동)"
    )
    item = post(client, body(text=text)).json()
    assert item["notice"]["application_deadline"] is not None
    assert item["notice_kind"] == "application"


def test_old_document_without_kind_is_computed_on_read(client, deps):
    item = post(client, body(text=INFO_TEXT)).json()
    for doc in deps.shared.list("alice"):
        doc.pop("notice_kind")  # 예전 문서 흉내: 값 없이 저장됨
    assert "notice_kind" not in deps.shared.list("alice")[0]
    listed = client.get("/v1/shared-notices", headers=ALICE).json()
    assert listed["items"][0]["id"] == item["id"] and listed["items"][0]["notice_kind"] == "info"
    again = post(client, body(text=INFO_TEXT)).json()  # 같은 글 다시 넘기기도 예전 문서에서 계산
    assert again["notice_kind"] == "info"


def test_shared_title_bracket_line():
    from backend.collectors.mjc_kakao.parser import title_of
    from backend.shared_notices.service import shared_title

    nl = chr(10)
    rest = nl + "안녕하세요. 합성 대학입니다." + nl + "- 신청 기간: 12월 3일까지"
    assert shared_title("[2027학년도 합성학생회 임원 선거 결과 안내]" + rest) == "2027학년도 합성학생회 임원 선거 결과 안내"
    assert shared_title(nl + "  [합성 취업특강 신청]" + rest) == "합성 취업특강 신청"
    # 짧은 기관 태그는 기존 title_of 동작
    assert shared_title("[명지전문대학]" + rest) == title_of("[명지전문대학]" + rest, "")
    assert shared_title("[명지전문대학 상담센터]" + nl + "합성 상담 프로그램 참여자 명단") == "합성 상담 프로그램 참여자 명단"
    assert shared_title("[" + "가" * 100 + "]") == "가" * 80


# ── 혜택 표시와 deadline_note 정리 (D-068 후속, 넘긴 공고만) ──

SURVEY_TEXT = (
    "[합성 샘플] 합성 상담센터 마음건강 설문 안내\n"
    "합성 대학 학생 여러분의 마음건강 실태를 알아보는 설문입니다.\n"
    "참여 혜택: 선착순 500명 2,000원 쿠폰 증정\n"
    "참여하기: https://survey.invalid/abc\n"
    "문의: 합성 상담센터"
)


@pytest.mark.parametrize(
    "text, expected",
    [
        ("행사 안내\n참여 혜택: 선착순 500명 2,000원 쿠폰 증정", ["선착순 500명 2,000원 쿠폰 증정"]),  # 한 줄
        ("행사 안내\n○ 참여혜택 : 참여 학생에게 기프티콘 증정", ["참여 학생에게 기프티콘 증정"]),  # 글머리·붙여 쓴 이름
        ("🎁 이벤트 혜택： 추첨 10명 상품권", ["추첨 10명 상품권"]),  # 이모지·전각 콜론
        ("참가자혜택 : 이수 시 참가비 환급", ["이수 시 참가비 환급"]),
        (
            "1. 일시: 12월 3일\n4. 혜택:\n- 참여자 전원 초대권 증정\n• 마일리지 120점\n  (부분 참여 시 일부)\n○ 수료증 발급\n\n- 다른 항목",
            ["참여자 전원 초대권 증정", "마일리지 120점", "수료증 발급"],
        ),  # 콜론 뒤가 빈 항목형: 빈 줄 전까지 글머리 줄만
        ("4. 혜택:\n- 초대권 증정\n5. 문의: 합성 센터\n- 다른 항목", ["초대권 증정"]),  # 다음 번호 항목에서 멈춤
        ("혜택:\n- 간식 제공\n장소: 본관\n- 다른 항목", ["간식 제공"]),  # 다음 '항목명:' 줄에서 멈춤
        ("혜택:\n- 1등: 상품권 10만원\n- 2등: 상품권 5만원", ["1등: 상품권 10만원", "2등: 상품권 5만원"]),  # 글머리 줄의 콜론은 혜택 안
        ("참여혜택: 대상 상금 1명 500,000원,\n마일리지 포인트 등\n문의: 합성 센터", ["대상 상금 1명 500,000원, 마일리지 포인트 등"]),  # 쉼표로 이어진 줄
        (
            "1. 특강 A\n-혜택: 마일리지 50점\n2. 특강 B\n-혜택: 마일리지 30점\n3. 특강 C\n-혜택: 마일리지 50점\n"
            "4. 특강 D\n-혜택: 기프티콘\n5. 특강 E\n-혜택: 수료증",
            ["마일리지 50점", "마일리지 30점", "기프티콘"],
        ),  # 여러 프로그램: 같은 내용은 하나, 본문 순서로 3개까지
        ("합성닥의 특별한 의료복지 혜택을 만나보세요\n대상 50만원 등 시상 및 참여 마일리지 혜택이 있습니다", []),  # 문장 중간 '혜택'
        ("혜택 안내\n혜택은 추후 공지", []),  # 콜론 없음
        ("4. 혜택:\n\n- 초대권", []),  # 콜론 뒤도 아래 항목도 없음
    ],
)
def test_benefit_rules(text, expected):
    from backend.shared_notices.service import benefits

    assert benefits(text) == expected


def test_benefit_is_clipped_to_80_chars():
    from backend.shared_notices.service import benefits

    [b] = benefits("혜택: " + "가" * 120)
    assert len(b) == 80 and b.endswith("…")


def test_benefit_line_is_not_deadline_note(client, deps):
    item = post(client, body(text=SURVEY_TEXT)).json()
    assert schema_errors("shared_notice_response", item) == []
    assert item["benefits"] == ["선착순 500명 2,000원 쿠폰 증정"]
    assert item["notice"]["deadline_note"] is None  # rules.py는 '선착순'으로 잡지만 혜택 줄이라 지운다
    [stored] = deps.shared.list("alice")
    assert stored["benefits"] == ["선착순 500명 2,000원 쿠폰 증정"] and stored["notice"]["deadline_note"] is None


def test_bullet_benefit_under_label_is_not_deadline_note():
    from backend.shared_notices.service import shared_notice

    text = "4. 혜택:\n- 선착순 100명 커피 쿠폰\n5. 문의: 합성 센터"
    assert shared_notice({"deadline_note": "- 선착순 100명 커피 쿠폰"}, text)["deadline_note"] is None
    assert shared_notice({"deadline_note": "참여 혜택 : 선착순 쿠폰"}, "")["deadline_note"] is None  # 혜택이 항목 이름인 줄


def test_real_first_come_deadline_note_is_kept(client):
    text = (
        "[합성 샘플] 합성 진로 특강 참가자 모집\n"
        "- 모집 인원: 30명, 선착순 마감\n"
        "- 혜택: 마일리지 50점\n"
        "- 신청 방법: 합성 학교 사이트"
    )
    item = post(client, body(text=text)).json()
    assert item["benefits"] == ["마일리지 50점"]
    assert item["notice"]["deadline_note"] == "- 모집 인원: 30명, 선착순 마감"
    from backend.shared_notices.service import shared_notice

    assert shared_notice({"deadline_note": "예산 소진 시 조기 마감"}, "혜택: 쿠폰")["deadline_note"] == "예산 소진 시 조기 마감"


def test_no_benefits_is_empty_list(client):
    item = post(client, body()).json()
    assert item["benefits"] == []
    assert schema_errors("shared_notice_response", item) == []


def test_old_document_without_benefits_is_computed_on_read(client, deps):
    item = post(client, body(text=SURVEY_TEXT)).json()
    old_note = "참여 혜택: 선착순 500명 2,000원 쿠폰 증정"
    for doc in deps.shared.list("alice"):
        doc.pop("benefits")  # 예전 문서 흉내: 혜택 값 없이, 분석 때 잡힌 deadline_note 그대로 저장됨
        doc["notice"]["deadline_note"] = old_note
    listed = client.get("/v1/shared-notices", headers=ALICE).json()
    assert schema_errors("shared_notice_list_response", listed) == []
    [got] = listed["items"]
    assert got["id"] == item["id"] and got["benefits"] == ["선착순 500명 2,000원 쿠폰 증정"]
    assert got["notice"]["deadline_note"] is None
    assert deps.shared.list("alice")[0]["notice"]["deadline_note"] == old_note  # 저장된 문서는 고치지 않는다
    again = post(client, body(text=SURVEY_TEXT)).json()  # 같은 글 다시 넘기기도 예전 문서에서 계산
    assert again["benefits"] == ["선착순 500명 2,000원 쿠폰 증정"] and again["notice"]["deadline_note"] is None


# ── PR #198 검토: 머리표 첫 줄 제목, 캡처 주소 ──

@pytest.mark.parametrize("tag", ["[공지]", "[안내]", "[모집]", "[ 결과 ]", "[필독 공지]", "[긴급 모집 안내]", "[중요 공지사항]"])
def test_shared_title_tag_line_uses_next_line(tag):
    from backend.shared_notices.service import shared_title

    text = tag + "\n2026 합성 취업 특강 참가자 모집\n- 신청 기간: 12월 3일까지"
    assert shared_title(text) == "2026 합성 취업 특강 참가자 모집"


def test_shared_title_long_bracket_title_is_kept():
    from backend.shared_notices.service import shared_title

    # 머리표 낱말만 있지 않고 6자 넘으면 괄호 안이 제목
    assert shared_title("[합성 특강 안내]\n안녕하세요. 합성 대학입니다.") == "합성 특강 안내"
    assert shared_title("[2026 합성 공모전 결과]\n본문입니다.") == "2026 합성 공모전 결과"


URL_TEXT = TEXT + "\n- 신청 사이트: https://synth.mjc.ac.kr/apply"


def test_ocr_capture_url_is_not_returned_or_stored(client, deps):
    pasted = post(client, body(text=URL_TEXT)).json()
    assert pasted["notice"]["apply_url"] == "https://synth.mjc.ac.kr/apply"  # 붙여넣기·공유 글은 그대로

    item = post(client, body(text=URL_TEXT + "\n- 문의: 합성 창구", input="share_image_ocr", ocr_edited=False)).json()
    assert schema_errors("shared_notice_response", item) == []
    assert item["input"] == "share_image_ocr" and item["notice"]["apply_url"] is None
    stored = next(d for d in deps.shared.list("alice") if d["input"] == "share_image_ocr")
    assert stored["notice"]["apply_url"] is None


def test_old_ocr_document_url_is_hidden_on_read(client, deps):
    post(client, body(text=URL_TEXT, input="share_image_ocr", ocr_edited=True))
    [doc] = deps.shared.list("alice")
    doc["notice"]["apply_url"] = "https://synth.mjc.ac.kr/apply"  # 예전 문서 흉내: 주소가 저장됨
    listed = client.get("/v1/shared-notices", headers=ALICE).json()
    assert schema_errors("shared_notice_list_response", listed) == []
    assert listed["items"][0]["notice"]["apply_url"] is None
    assert deps.shared.list("alice")[0]["notice"]["apply_url"] == "https://synth.mjc.ac.kr/apply"  # 저장 문서는 고치지 않는다


# ---------- 11/30: 학교 밖 찾기 결과 저장(넘긴 글의 웹 주소를 원문 링크로) ----------

EXTERNAL_TEXT = (
    "합성 데이터 분석 공모전\n"
    "주최: 합성 기관\n"
    "응모 대상: 전국 대학생\n"
    "신청 마감: 2026년 12월 20일까지\n"
    "합성 예시입니다. 데이터 분석 결과를 제출하는 공모전입니다.\n"
    "원문: https://contest.example.invalid/view/7?id=3."
)


def test_pasted_web_url_becomes_source_link(client):
    item = post(client, body(text=EXTERNAL_TEXT)).json()
    assert schema_errors("shared_notice_response", item) == []
    assert item["notice"]["apply_url"] == "https://contest.example.invalid/view/7?id=3"  # 끝 마침표는 뗀다
    assert item["notice"]["title"] == "합성 데이터 분석 공모전"


def test_school_site_wins_and_ocr_still_has_no_link():
    from backend.shared_notices.service import shared_notice
    text = "안내\nhttps://other.example.invalid/a 와 https://synth.mjc.ac.kr/apply"
    assert shared_notice({"apply_url": "https://synth.mjc.ac.kr/apply"}, text, "paste")["apply_url"] == "https://synth.mjc.ac.kr/apply"
    assert shared_notice({"apply_url": None}, text, "share_text")["apply_url"] == "https://other.example.invalid/a"
    assert shared_notice({"apply_url": None}, text, "share_image_ocr")["apply_url"] is None
    assert shared_notice({"apply_url": None}, "주소 없는 글", "paste")["apply_url"] is None



def test_item_includes_stored_masked_text(client, deps):
    leaked = TEXT + "\n- 문의: 010-1234-5678"
    item = post(client, body(text=leaked)).json()
    assert schema_errors("shared_notice_response", item) == []
    [stored] = deps.shared.list("alice")
    assert item["text"] == stored["text"] and "<휴대폰>" in item["text"] and "010-1234-5678" not in item["text"]
    listed = client.get("/v1/shared-notices", headers=ALICE).json()
    assert schema_errors("shared_notice_list_response", listed) == []
    assert listed["items"][0]["text"] == stored["text"]
    again = post(client, body(text=leaked)).json()  # 같은 글 다시 넘기기는 같은 id·같은 본문
    assert again["id"] == item["id"] and again["text"] == item["text"]


@pytest.mark.parametrize("old_text", [None, "", "   "])
def test_old_document_without_text_omits_field(client, deps, old_text):
    post(client, body())
    for doc in deps.shared.list("alice"):
        if old_text is None:
            doc.pop("text")  # 예전 문서 흉내: 본문 없이 저장됨
        else:
            doc["text"] = old_text
    listed = client.get("/v1/shared-notices", headers=ALICE).json()
    assert schema_errors("shared_notice_list_response", listed) == []
    assert "text" not in listed["items"][0]


# ---- 학교 밖 찾기에서 저장한 결과: 입력 방법 web_search (D-095) ----

def web_body(text=EXTERNAL_TEXT, **extra):
    """web_search 요청: consent_version을 넣지 않는다."""
    return {"text": text, "input": "web_search", **extra}


def test_web_search_is_stored_without_consent(client, deps):
    resp = post(client, web_body())
    assert resp.status_code == 200
    item = resp.json()
    assert schema_errors("shared_notice_response", item) == []
    assert item["input"] == "web_search"
    assert item["notice"]["apply_url"] == "https://contest.example.invalid/view/7?id=3"
    assert item["notice"]["source_id"] == "user_share"
    [stored] = deps.shared.list("alice")
    assert stored["input"] == "web_search" and "consent_version" not in stored
    assert stored["notice"]["published"]["evidence"] == "웹에서 찾아 저장한 날 2026-11-26"


def test_web_search_with_consent_version_is_invalid(client, deps):
    resp = post(client, web_body(consent_version=SHARE_CONSENT_VERSION))
    assert resp.status_code == 400 and error_code(resp) == "invalid_argument"
    assert deps.shared.docs == {}


def test_paste_without_consent_version_is_invalid_and_old_version_is_refused(client, deps):
    payload = {"text": TEXT, "input": "paste"}
    resp = post(client, payload)
    assert resp.status_code == 400 and error_code(resp) == "invalid_argument"
    old = post(client, {**payload, "consent_version": "1999-01-01"})
    assert old.status_code == 403 and error_code(old) == "consent_required"
    assert deps.shared.docs == {}


def test_web_search_without_web_url_is_invalid(client, deps):
    resp = post(client, web_body(text=TEXT))  # 웹 주소 없는 글
    assert resp.status_code == 400 and error_code(resp) == "invalid_argument"
    assert deps.shared.docs == {}


def test_web_search_skips_personal_notice_filter(client, deps):
    text = (
        "[합성 과목] 합성프로그래밍 801반 학습 안내입니다.\n"
        "아직 수강하지 않았습니다. 수강기한 안에 수강해 주십시오.\n"
        "원문: https://contest.example.invalid/view/8"
    )
    resp = post(client, web_body(text=text))
    assert resp.status_code == 200 and resp.json()["input"] == "web_search"
    assert len(deps.shared.list("alice")) == 1
    # 같은 글을 카톡 입력(paste)으로 보내면 개인 알림으로 거른다(지금 동작 그대로)
    other = post(client, body(text=text), BOB)
    assert other.json() == {"stored": False, "reason": "personal_notice"}


def test_web_search_is_masked_and_listed_with_input(client, deps):
    leaked = EXTERNAL_TEXT + "\n문의: 010-1234-5678"
    item = post(client, web_body(text=leaked)).json()
    assert "010-1234-5678" not in item["text"]
    mine = client.get("/v1/shared-notices", headers=ALICE).json()
    assert schema_errors("shared_notice_list_response", mine) == []
    assert [i["input"] for i in mine["items"]] == ["web_search"]


def test_same_text_again_returns_existing_item_regardless_of_input(client, deps):
    first = post(client, body(text=EXTERNAL_TEXT)).json()  # 예전처럼 paste로 저장
    again = post(client, web_body()).json()
    assert again["id"] == first["id"] and again["input"] == "paste"
    assert len(deps.shared.list("alice")) == 1


def test_web_search_keeps_url_but_masks_rest(client, deps):
    url = "https://contest.example.invalid/view?seq=2025121101&tel=01012345678"
    text = (
        "합성 데이터 분석 공모전\n주최: 합성 기관\n응모 대상: 전국 대학생\n신청 마감: 2026년 12월 20일까지\n"
        "문의: 010-1234-5678 / 학번 2025121102\n"
        f"원문: {url}"
    )
    item = post(client, web_body(text=text)).json()
    assert item["notice"]["apply_url"] == url
    assert f"원문: {url}" in item["text"]
    head = item["text"].split("원문:")[0]
    assert "010-1234-5678" not in head and "2025121102" not in head  # 주소 밖은 그대로 가림
    paste = post(client, body(text=text), BOB).json()
    assert "2025121101" not in paste["text"] and "01012345678" not in paste["text"]  # 카톡 입력은 지금처럼 가림


@pytest.mark.parametrize("kind", ["share_text", "share_image_ocr", "paste"])
def test_kakao_inputs_without_consent_version_are_invalid(client, deps, kind):
    payload = {"text": TEXT, "input": kind}
    if kind == "share_image_ocr":
        payload["ocr_edited"] = False
    resp = post(client, payload)
    assert resp.status_code == 400 and error_code(resp) == "invalid_argument"
    assert deps.shared.docs == {}
