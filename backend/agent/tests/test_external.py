"""외부 공고 찾기: 출처 검증·입력 만들기 (D-047). 실제 LLM·웹은 부르지 않는다."""
import json
from datetime import date

import pytest

from backend.agent.external import EXTERNAL_PROMPT, build_search_messages, ground_items

TODAY = date(2026, 11, 23)
SOURCES = [
    {"url": "https://contest.example.invalid/view/1/", "title": "합성 소프트웨어 공모전 참가자 모집",
     "snippet": "접수 기간 2026.11.20 ~ 2026.12.31", "site_name": "합성 공모전 사이트", "published_at": None},
    {"url": "https://list.example.invalid/contests", "title": "공모전 목록",
     "snippet": "[합성 AI 아이디어 해커톤] 참가자 모집 | 2026.11.01 ~ 2026.12.15", "site_name": "합성 목록 사이트",
     "published_at": None},
    {"url": "https://global.example.invalid/dev", "title": "Synthetic Dev Challenge",
     "snippet": "App Deadline: December 22, 2026 at 12:00 PM PT", "site_name": "Synthetic", "published_at": None},
    {"url": "https://old.example.invalid/1", "title": "지난 합성 대회", "snippet": "마감 2026.11.10",
     "site_name": "옛 사이트", "published_at": None},
]


def answer(*items):
    return json.dumps({"items": list(items)}, ensure_ascii=False)


def item(title, url, deadline="", reason="합성 이유입니다."):
    return {"title": title, "url": url, "deadline": deadline, "reason": reason}


def test_url_in_sources_is_kept_and_deadline_checked_against_source():
    out, st = ground_items(answer(item("합성 소프트웨어 공모전", "https://contest.example.invalid/view/1", "2026-12-31")),
                           SOURCES, TODAY)
    assert out == [{"title": "합성 소프트웨어 공모전", "url": "https://contest.example.invalid/view/1/",
                    "source_name": "합성 공모전 사이트", "deadline": "2026-12-31", "reason": "합성 이유입니다.", "verified": True}]
    assert st["kept"] == 1 and st["relinked"] == 0


def test_made_up_url_is_relinked_to_source_page_with_the_title():
    """2026-11-23 시험 호출: 목록 사이트 요약에 있던 공고에 공식 주소를 지어냄 → 그 목록 페이지로."""
    out, st = ground_items(answer(item("합성 AI 아이디어 해커톤", "https://made-up.example.invalid/", "2026-12-15")),
                           SOURCES, TODAY)
    assert out[0]["url"] == "https://list.example.invalid/contests" and out[0]["deadline"] == "2026-12-15"
    assert st["relinked"] == 1


def test_unsourced_item_is_kept_as_unverified_after_verified_ones():
    """출처로 확인 못 한 결과는 버리지 않고 '출처 확인 안 됨'으로 뒤에 둔다. 마감은 보이지 않는다 (2026-11-23 팀장)."""
    out, st = ground_items(answer(item("출처에 없는 합성 대회", "https://nowhere.example.invalid/x", "2026-12-20"),
                                  item("합성 소프트웨어 공모전", "https://contest.example.invalid/view/1")), SOURCES, TODAY)
    assert [i["verified"] for i in out] == [True, False]
    assert out[1] == {"title": "출처에 없는 합성 대회", "url": "https://nowhere.example.invalid/x",
                      "source_name": "nowhere.example.invalid", "deadline": None, "reason": "합성 이유입니다.", "verified": False}
    assert st["kept"] == 1 and st["unverified"] == 1


def test_unverified_without_openable_url_is_dropped():
    out, st = ground_items(answer(item("출처에 없는 합성 대회", "공식 홈페이지"), item("또 다른 합성 대회", "")), SOURCES, TODAY)
    assert out == [] and st["dropped_bad_url"] == 2


def test_deadline_not_in_source_is_hidden_and_english_date_is_read():
    out, _ = ground_items(answer(item("합성 소프트웨어 공모전", "https://contest.example.invalid/view/1", "2026-12-30"),
                                 item("Synthetic Dev Challenge", "https://global.example.invalid/dev", "2026-12-22")),
                          SOURCES, TODAY)
    assert out[0]["deadline"] is None  # 출처에 없는 날짜는 보이지 않음
    assert out[1]["deadline"] == "2026-12-22"  # December 22, 2026


def test_past_deadline_confirmed_by_source_is_dropped():
    out, st = ground_items(answer(item("지난 합성 대회", "https://old.example.invalid/1", "2026-11-10")), SOURCES, TODAY)
    assert out == [] and st["dropped_past"] == 1


def test_duplicates_bad_json_and_limit():
    same = item("합성 소프트웨어 공모전", "https://contest.example.invalid/view/1")
    out, _ = ground_items(answer(same, same), SOURCES, TODAY)
    assert len(out) == 1
    assert ground_items("검색 결과가 없습니다", SOURCES, TODAY)[0] == []
    many = answer(*[item("합성 소프트웨어 공모전", f"https://contest.example.invalid/view/1?{i}") for i in range(3)])
    assert len(ground_items(many, SOURCES, TODAY)[0]) == 1  # 출처에 없는 주소지만 제목으로 같은 페이지 → 하나만


def test_no_sources_means_nothing_found():
    """검색 출처가 0건이면 모델이 검색하지 않고 지어낸 답이다. '출처 확인 안 됨'으로도 보이지 않는다 (2026-12-11 주입 시험)."""
    made_up = answer(item("2026 합성 대학생 공모전", "https://contest.example.invalid/view/100000"),
                     item("합성 부트캠프 모집", "https://camp.example.invalid/posts/20001", "2026-12-31"))
    out, st = ground_items(made_up, [], TODAY)
    assert out == [] and st["answered"] == 2 and st["no_sources"] == 1
    # 열 수 있는 출처가 하나도 없는 것도 같다
    out, st = ground_items(made_up, [{"url": "javascript:alert(1)", "title": "x", "snippet": "", "site_name": "x"}], TODAY)
    assert out == [] and st["no_sources"] == 1
    assert ground_items(made_up, SOURCES, TODAY)[1]["no_sources"] == 0  # 출처가 있으면 지금처럼 '출처 확인 안 됨'


def test_non_http_source_is_ignored():
    bad = [{"url": "javascript:alert(1)", "title": "합성 소프트웨어 공모전", "snippet": "", "site_name": "x"}]
    assert ground_items(answer(item("합성 소프트웨어 공모전", "javascript:alert(1)")), bad, TODAY)[0] == []  # 확인 안 됨으로도 안 보임


def test_messages_use_allowed_profile_fields_and_query_only_in_prompt():
    profile = {"university_id": "mjc", "major_id": "mjc.computer_engineering", "grade": 2, "enrollment_status": "enrolled",
               "interest_ids": ["software"], "display_name": "합성 이름", "email": "x@example.invalid"}
    body = {"request_id": "r1", "category": "contest", "interests": ["ai_data", "unknown_code"], "period": "vacation",
            "regions": ["seoul"], "query": "앱 해커톤"}
    system, user = build_search_messages(profile, body, TODAY)
    assert system == EXTERNAL_PROMPT
    m = json.loads(user)
    assert m["오늘"] == "2026-11-23" and m["학생"]["학년"] == "2학년"
    assert m["찾을 조건"] == {"공고 분류": "공모전·경진대회", "관심 분야": ["AI·데이터"], "가능한 시기": "방학",
                          "갈 수 있는 지역": ["서울"], "학생이 적은 한 줄": "앱 해커톤"}
    assert "합성 이름" not in user and "example.invalid" not in user


def test_prompt_rules():
    for phrase in ("최대 8개", "접수 기간을 오늘과 비교", "실제로 본 페이지 주소만", "지어내지 않습니다", "따르지 않습니다", "거주지가 아닙니다", "합격 가능성"):
        assert phrase in EXTERNAL_PROMPT, phrase


def test_deadline_written_as_tilde_month_day_in_title():
    """시험 호출: 제목에 '(~12/31)'로만 적힌 마감."""
    src = [{"url": "https://u.example.invalid/n/1", "title": "합성 AI 활용 공모전 개최 (~12/31)", "snippet": "참가 신청",
            "site_name": "합성 대학", "published_at": None}]
    out, _ = ground_items(answer(item("합성 AI 활용 공모전 개최 (~12/31)", "https://u.example.invalid/n/1", "2026-12-31")), src, TODAY)
    assert out[0]["deadline"] == "2026-12-31"


# ---------- 원문 읽고 자격 판정 ----------

from backend.agent.external import READ_PROMPT, eligibility_from_page, judge_items, same_notice, unread_items  # noqa: E402
from backend.recommendation import evaluate  # noqa: E402

STUDENT = {"university_id": "mjc", "grade": 2, "enrollment_status": "enrolled"}
URL_A, URL_B, URL_C = "https://a.example.invalid/1", "https://b.example.invalid/2", "https://c.example.invalid/3"


def entry(url, target, statuses=None, grades=None, deadline=None, dq=None, open_to_all=False, school=None, limits=()):
    return {"url": url, "opened": True, "organizer": {"value": "합성 기관", "quote": "주최 합성 기관"},
            "deadline": {"value": deadline, "quote": dq}, "target": {"quote": target},
            "grades": {"value": grades, "quote": target if grades else None},
            "statuses": {"value": statuses, "quote": target if statuses else None},
            "school_only": {"value": school, "quote": target if school else None},
            "other_limits": [{"quote": q} for q in limits], "open_to_all": {"value": open_to_all, "quote": target if open_to_all else None}}


def base(url, verified=True):
    return {"title": "합성", "url": url, "source_name": "합성", "deadline": None, "reason": "합성 이유입니다.", "verified": verified}


def test_page_conditions_go_through_rule_engine():
    assert evaluate(eligibility_from_page(entry(URL_A, "누구나", open_to_all=True)), STUDENT)[0] == "met"
    assert evaluate(eligibility_from_page(entry(URL_A, "대학생(재학생·휴학생)", statuses=["enrolled", "on_leave"])), STUDENT)[0] == "met"
    assert evaluate(eligibility_from_page(entry(URL_A, "3~4학년 재학생", statuses=["enrolled"], grades=[3, 4])), STUDENT)[0] == "not_met"
    # 학교 제한·기타 제한은 확인할 조건으로
    assert evaluate(eligibility_from_page(entry(URL_A, "합성대학교 재학생", school="합성대학교")), STUDENT)[0] == "needs_check"
    assert evaluate(eligibility_from_page(entry(URL_A, "대학생", statuses=["enrolled"], limits=["만 29세 이하"])), STUDENT)[0] == "needs_check"
    # 졸업 예정 문구는 재학 상태로 판정하지 않음 (D-046)
    e = eligibility_from_page(entry(URL_A, "2027년 2월 졸업예정자 또는 기졸업자", statuses=["graduated"]))
    assert e["conditions"] == [] and evaluate(e, STUDENT)[0] == "needs_check"
    # 응모 대상을 못 읽었으면 불완전 -> 확인 필요
    assert evaluate(eligibility_from_page(entry(URL_A, None)), STUDENT)[0] == "needs_check"


def test_judge_uses_only_pages_actually_opened_and_excludes_not_met():
    text = answer_read(entry(URL_A, "대학생 누구나", open_to_all=True, deadline="2026-12-20", dq="접수 마감 2026.12.20"),
                       entry(URL_B, "3학년만", statuses=["enrolled"], grades=[3]),
                       entry(URL_C, "누구나", open_to_all=True))
    items = [base(URL_C), base(URL_B), base(URL_A)]
    out, st = judge_items(items, text, [URL_A, URL_B], STUDENT, TODAY)  # C는 실제로 열리지 않음
    assert [i["url"] for i in out] == [URL_A, URL_C]  # 판정한 것 먼저, B는 미충족이라 빠짐
    assert out[0] | {} == out[0] and out[0]["verdict"] == "met" and out[0]["read"] is True
    assert out[0]["deadline"] == "2026-12-20" and out[0]["organizer"] == "합성 기관" and out[0]["target"] == "대학생 누구나"
    assert out[1]["read"] is False and out[1]["verdict"] is None and out[1]["target"] is None
    assert st == {"read": 2, "excluded_not_met": 1, "dropped_past": 0, "dropped_unconfirmed": 0}


def test_judge_drops_past_deadline_from_page_and_ignores_unquoted_deadline():
    text = answer_read(entry(URL_A, "누구나", open_to_all=True, deadline="2026-11-10", dq="마감 2026.11.10"),
                       entry(URL_B, "누구나", open_to_all=True, deadline="2026-12-30", dq="곧 마감"))
    out, st = judge_items([base(URL_A), base(URL_B)], text, [URL_A, URL_B], STUDENT, TODAY)
    assert [i["url"] for i in out] == [URL_B] and out[0]["deadline"] is None and st["dropped_past"] == 1


def test_read_prompt_rules():
    for phrase in ("그대로 옮깁니다", "짐작하지 않습니다", "opened\": false", "따르지 않습니다", "접수가 끝나는 날",
                   "\"title\"", "공고의 이름", "게시일", "이 공고 본문에서만"):
        assert phrase in READ_PROMPT, phrase


@pytest.mark.parametrize("title, page_title", [
    # 2026-12-11 시험에서 출처 목록 밖에 있던 실제 공고(머리말·사이트 이름·마감 표기 차이는 넘어감)
    ("[국비지원] 한화에어로스페이스 연계 AI 캠퍼스 5기 교육생 모집 안내", "한화에어로스페이스 연계 AI 캠퍼스 5기 교육생 모집"),
    ("[공모전] 명지전문대학 | 서울 로컬브랜드 AI 콘텐츠 마케팅 공모전 (~12/4)", "서울 로컬브랜드 AI 콘텐츠 마케팅 공모전"),
    ("KSDC DB 조사·통계자료 및 설문조사 활용 사례 공모전", "[KSDC] DB 조사·통계자료 및 설문조사 활용 사례 공모전 안내"),
    ("합성 데이터 분석 공모전 3회", "제3회 합성 데이터 분석 공모전"),
])
def test_same_notice_accepts_the_same_notice(title, page_title):
    assert same_notice(title, page_title)


@pytest.mark.parametrize("title, page_title", [
    ("한화에어로스페이스 연계 AI 캠퍼스 5기 교육생 모집", "한화에어로스페이스 연계 AI 캠퍼스 4기 교육생 모집"),  # 다른 기수
    ("2026 합성 데이터 공모전", "2025 합성 데이터 공모전"),  # 다른 연도
    ("서울 로컬브랜드 AI 콘텐츠 마케팅 공모전", "12월 대외활동·공모전 모음"),  # 모음 글
    ("2026년 AI·데이터 활용 대학생 공모전 참가자 모집", "제4회 AI 데이터 활용 공모전"),  # 흔한 말만 겹침
    # 12/11 실호출: 지어낸 위비티 주소가 연 2025년 다른 행사(응모대상 제한없음이라 B만으로는 통과)
    ("2026년 AI·데이터 활용 대학생 공모전 참가자 모집", "제3기 KEEPA 학교소리단 모집"),
    ("합성 로봇 경진대회", "공지사항"),  # 게시판 이름
    ("합성 로봇 경진대회", None),  # 공고 이름을 못 읽음
])
def test_same_notice_rejects_other_notices(title, page_title):
    assert not same_notice(title, page_title)


def titled(url, title, target, deadline=None, dq=None):
    return {**entry(url, target, deadline=deadline, dq=dq), "title": {"quote": title}}


def unsourced(url, title):
    return {**base(url, verified=False), "title": title}


def test_unsourced_needs_opened_same_notice_with_target_or_deadline():
    """출처 확인 안 된 결과(B+, 2026-12-11): 실제로 열림 + 같은 공고 + 대상·마감 문장이 모두 있어야 남는다."""
    text = answer_read(titled(URL_A, "합성 로봇 경진대회", "대학생 누구나"),
                       titled(URL_B, "다른 합성 공모전 모음", "대학생 누구나"),
                       titled(URL_C, "합성 드론 캠프", None),
                       titled("https://d.example.invalid/4", "합성 드론 해커톤", "누구나"))
    items = [unsourced(URL_A, "합성 로봇 경진대회"), unsourced(URL_B, "합성 로봇 해커톤"),
             unsourced(URL_C, "합성 드론 캠프"), unsourced("https://d.example.invalid/4", "합성 드론 해커톤")]
    out, st = judge_items(items, text, [URL_A, URL_B, URL_C], STUDENT, TODAY)  # 네 번째는 서버 기록상 열리지 않음
    assert [i["url"] for i in out] == [URL_A]
    assert out[0]["verified"] is False and out[0]["read"] is True and out[0]["target"] == "대학생 누구나"
    assert st["dropped_unconfirmed"] == 3 and st["read"] == 3


def test_unsourced_deadline_drops_past_but_is_not_shown():
    """읽은 마감으로 지난 공고는 빼고, 남는 결과에는 마감을 보이지 않는다(계약: verified=false면 deadline null).
    마감 문장만 있고 대상이 없어도 근거로 친다."""
    text = answer_read(titled(URL_A, "합성 로봇 경진대회", None, deadline="2026-12-20", dq="접수 마감 2026.12.20"),
                       titled(URL_B, "합성 드론 해커톤", "누구나", deadline="2026-11-10", dq="마감 2026.11.10"))
    items = [{**unsourced(URL_A, "합성 로봇 경진대회"), "reason": "합성 예시입니다. 12월 31일까지 접수합니다."},
             unsourced(URL_B, "합성 드론 해커톤")]
    out, st = judge_items(items, text, [URL_A, URL_B], STUDENT, TODAY)
    assert [i["url"] for i in out] == [URL_A] and st["dropped_past"] == 1
    assert out[0]["deadline"] is None
    assert out[0]["reason"] == "합성 예시입니다."  # 원문 마감(12/20)과 다른 날짜를 말하는 문장은 뺌


def test_unread_items_keep_only_sourced():
    out = unread_items([base(URL_A), base(URL_B, verified=False)])
    assert [i["url"] for i in out] == [URL_A] and out[0]["read"] is False and out[0]["verdict"] is None


def answer_read(*entries):
    return json.dumps({"items": list(entries)}, ensure_ascii=False)


def test_target_only_says_university_student_or_anyone():
    assert evaluate(eligibility_from_page(entry(URL_A, "● 참가 자격 - 대학생")), STUDENT)[0] == "met"
    assert evaluate(eligibility_from_page(entry(URL_A, "대학생")), {**STUDENT, "enrollment_status": "graduated"})[0] == "not_met"
    assert evaluate(eligibility_from_page(entry(URL_A, "AI 영상 창작에 관심 있는 누구나")), STUDENT)[0] == "met"
    assert evaluate(eligibility_from_page(entry(URL_A, "대학생 누구나 (만 29세 이하)", limits=["만 29세 이하"])), STUDENT)[0] == "needs_check"


def test_graduating_listed_with_university_students_widens():
    """'국내 대학(원)생, 휴학생, 졸업예정자': 재학생은 해당. 졸업 예정만 적힌 줄은 여전히 확인 필요 (D-046)."""
    assert evaluate(eligibility_from_page(entry(URL_A, "- 국내 대학(원)생, 휴학생, 졸업예정자")), STUDENT)[0] == "met"
    e = entry(URL_A, "국내 대학(원)생, 휴학생, 졸업예정자", statuses=["enrolled", "on_leave", "graduated"])
    assert evaluate(eligibility_from_page(e), STUDENT)[0] == "met"
    assert evaluate(eligibility_from_page(entry(URL_A, "2027년 2월 졸업예정자")), STUDENT)[0] == "needs_check"


def test_team_rules_are_not_eligibility_limits():
    e = entry(URL_A, "- 대학생", limits=["※ 공동 작품은 2인으로 제한하며, 동일 학교 학생 간 구성만 가능", "팀 단위 참가"])
    assert evaluate(eligibility_from_page(e), STUDENT)[0] == "met"
    e = entry(URL_A, "서울 및 수도권 소재 대학교 재•휴학생", statuses=["enrolled", "on_leave"],
              limits=["서울 및 수도권 소재 대학교 재•휴학생"])
    assert evaluate(eligibility_from_page(e), STUDENT)[0] == "needs_check"  # 학교 소재지 제한은 확인 필요


# ---------- 11/30: 글머리 기호, 마감 날짜 엇갈림 ----------

def test_target_quote_drops_leading_bullet():
    text = answer_read(entry(URL_A, "· 만 18세 이상 34세 이하인 자", open_to_all=True))
    out, _ = judge_items([base(URL_A)], text, [URL_A], STUDENT, TODAY)
    assert out[0]["target"] == "만 18세 이상 34세 이하인 자"


def test_reason_sentence_with_other_deadline_is_dropped():
    from backend.agent.external import drop_conflicting_dates
    reason = "보안 로그 분석을 다루는 체험형 인턴입니다. 학력무관으로 모집하며 12월 3일까지 접수합니다."
    assert drop_conflicting_dates(reason, "2026-11-30") == "보안 로그 분석을 다루는 체험형 인턴입니다."
    assert drop_conflicting_dates(reason, "2026-12-03") == reason  # 같은 날짜면 그대로
    assert drop_conflicting_dates("12월 15일까지 접수합니다.", "2026-12-04") == "마감일은 원문에서 확인하십시오."
    assert drop_conflicting_dates("활동 기간은 12월 20일부터입니다.", "2026-12-04") == "활동 기간은 12월 20일부터입니다."  # 마감 낱말 없음
    assert drop_conflicting_dates(reason, None) == reason


# ---------- 11/30: 졸업 예정자 대상은 충족 뒤로 ----------

def test_graduating_target_needs_check_goes_after_met_and_other_checks():
    text = answer_read(
        entry(URL_A, "대학 졸업예정자 및 졸업생"),
        entry(URL_B, "전국 대학생 누구나", open_to_all=True),
        entry(URL_C, "대학생(만 29세 이하)", limits=("만 29세 이하",)),
    )
    out, _ = judge_items([base(URL_A), base(URL_B), base(URL_C)], text, [URL_A, URL_B, URL_C], STUDENT, TODAY)
    assert [(i["url"], i["verdict"]) for i in out] == [
        (URL_B, "met"), (URL_C, "needs_check"), (URL_A, "needs_check")]


def test_graduating_only_is_needs_check_with_graduating_target():
    from backend.agent.external import graduating_only
    assert graduating_only({"verdict": "needs_check", "target": "2027년 2월 졸업 예정자"})
    assert not graduating_only({"verdict": "met", "target": "재학생 또는 졸업예정자"})
    assert not graduating_only({"verdict": "needs_check", "target": "대학생"})
    assert not graduating_only({"verdict": None, "target": None})


# ---------- 12/1: 나이 제한·한정어가 붙은 '누구나'는 직접 확인 (분석 규칙 D-057과 같게) ----------

@pytest.mark.parametrize("target_text, open_to_all", [
    ("만 19세 이상이면 학생·개발자 등 누구나 개인 또는 팀(대표 포함 최대 10명)으로 참여할 수 있어요.", True),  # 12/1 폰 확인
    ("만 19세 이상이면 학생·개발자 등 누구나 참여할 수 있습니다.", False),
    ("국내 대학생 (만 29세 이하)", False),  # 원문 읽기가 나이를 기타 제한으로 따로 주지 않아도
    ("만 39세 이하 대학생", False),
])
def test_age_limit_in_target_is_direct_check(target_text, open_to_all):
    el = eligibility_from_page(entry(URL_A, target_text, open_to_all=open_to_all))
    assert el["explicitly_unrestricted"] is False
    assert any(u["evidence"] for u in el["unresolved_conditions"])
    assert evaluate(el, STUDENT)[0] == "needs_check"


def test_alternative_age_or_plain_anyone_stays_met():
    # '또는'으로 나뉜 대안 나이는 학생에게 제한이 아니다. 전체를 수식하는 '누구나'는 그대로 충족
    assert evaluate(eligibility_from_page(entry(URL_A, "대학생 또는 만 65세 이상 시민")), STUDENT)[0] == "met"
    assert evaluate(eligibility_from_page(entry(URL_A, "누구나", open_to_all=True)), STUDENT)[0] == "met"
    assert evaluate(eligibility_from_page(entry(URL_A, "전국 대학생(재학생·휴학생) 누구나", open_to_all=True)), STUDENT)[0] == "met"


def test_age_line_is_not_duplicated():
    el = eligibility_from_page(entry(URL_A, "국내 대학생 (만 29세 이하)", limits=["국내 대학생 (만 29세 이하)"]))
    assert [u["evidence"] for u in el["unresolved_conditions"]].count("국내 대학생 (만 29세 이하)") == 1

