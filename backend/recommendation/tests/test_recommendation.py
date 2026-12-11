import copy
import json
from datetime import date
from pathlib import Path

import pytest

from backend.contracts import schema_errors
from backend.recommendation import evaluate, factors, recommend, score, timing_factor
from backend.recommendation.major_prior import load_prior, major_prior_factor

ROOT = Path(__file__).resolve().parents[3]
TODAY = date(2026, 10, 17)
NOW = "2026-10-17T03:05:00Z"


def fixture(name: str) -> dict:
    return json.loads((ROOT / "fixtures/valid" / name).read_text(encoding="utf-8"))


@pytest.fixture
def notices():
    names = [
        "date_only_timezone_unknown",  # 0001 contest, grade 2~3, deadline 11-02
        "empty_conditions_incomplete_first_come",  # 0002 global, 조건 못 찾음
        "explicitly_unrestricted",  # 0003
        "minute_precision_changed_deadline",  # 0004 컴공 전용, deadline 10-30
        "closed_review_pending",  # 0005 제외 대상
    ]
    return [fixture(f"notice/{n}.json") for n in names]


@pytest.fixture
def profile():
    return fixture("user_profile/complete.json")  # mjc, 컴공, 2학년, 재학, software·ai_data, software_developer


# ---------- 지원 조건 ----------

def test_all_conditions_met(notices, profile):
    status, results = evaluate(notices[3]["eligibility"], profile)
    assert status == "met"
    assert {r["status"] for r in results} == {"met"}


def test_validated_not_met_wins_over_unknown(notices, profile):
    elig = copy.deepcopy(notices[3]["eligibility"])
    elig["conditions"][0]["validation_status"] = "needs_review"  # unknown
    other = dict(profile, major_id="mjc.business_administration")  # 전공 불충족
    status, results = evaluate(elig, other)
    assert status == "not_met"
    assert {r["status"] for r in results} == {"unknown", "met", "not_met"}


def test_missing_profile_value_is_needs_check(notices, profile):
    status, results = evaluate(notices[0]["eligibility"], dict(profile, grade=None))
    assert status == "needs_check"
    assert [r["unknown_reason"] for r in results if r["status"] == "unknown"] == ["profile_missing"]


def test_empty_conditions_are_not_unrestricted(notices, profile):
    assert evaluate(notices[1]["eligibility"], profile) == ("needs_check", [])


def test_explicitly_unrestricted_is_met(notices, profile):
    assert evaluate(notices[2]["eligibility"], profile) == ("met", [])


def test_unrestricted_with_unresolved_condition_is_needs_check(notices, profile):
    elig = copy.deepcopy(notices[2]["eligibility"])
    elig["unresolved_conditions"] = [{"evidence": "소득분위 3분위 이하", "note": None}]
    assert evaluate(elig, profile) == ("needs_check", [])


def test_unrestricted_with_incomplete_extraction_is_needs_check(notices, profile):
    elig = copy.deepcopy(notices[2]["eligibility"])
    elig["extraction_complete"] = False
    assert evaluate(elig, profile) == ("needs_check", [])


def test_unresolved_condition_keeps_needs_check_even_if_all_met(notices, profile):
    elig = copy.deepcopy(notices[0]["eligibility"])
    elig["unresolved_conditions"].append({"evidence": "직전 학기 평점 3.0 이상", "note": None})
    status, results = evaluate(elig, profile)
    assert status == "needs_check"
    assert {r["status"] for r in results} == {"met"}


# ---------- 확인되지 않은 값 (D-057) ----------

def _status_elig(value=("enrolled",), unconfirmed=("on_leave",)):
    cond = {"field": "enrollment_status", "operator": "in", "value": list(value), "evidence": "지원 대상: 대학생",
            "validation_status": "validated"}
    if unconfirmed is not None:
        cond["unconfirmed_values"] = list(unconfirmed)
    return {"conditions": [cond], "unresolved_conditions": [], "extraction_complete": True,
            "explicitly_unrestricted": False, "unrestricted_evidence": None}


@pytest.mark.parametrize("state,status,reason,verdict", [
    ("enrolled", "met", None, "met"),
    ("on_leave", "unknown", "value_unconfirmed", "needs_check"),
    ("graduated", "not_met", None, "not_met"),
])
def test_unconfirmed_value_is_unknown_not_unmet(profile, state, status, reason, verdict):
    got, results = evaluate(_status_elig(), dict(profile, enrollment_status=state))
    assert got == verdict
    assert [(r["status"], r["unknown_reason"]) for r in results] == [(status, reason)]


def test_unconfirmed_values_missing_behaves_as_empty(profile):
    """옛 데이터(필드 없음)는 빈 배열과 같고, 지금까지의 결과와 같다."""
    for state, verdict in (("enrolled", "met"), ("on_leave", "not_met"), ("graduated", "not_met")):
        old = _status_elig(unconfirmed=None)
        assert evaluate(old, dict(profile, enrollment_status=state)) == evaluate(_status_elig(unconfirmed=()), dict(profile, enrollment_status=state))
        assert evaluate(old, dict(profile, enrollment_status=state))[0] == verdict


def test_missing_profile_wins_over_unconfirmed(profile):
    got, results = evaluate(_status_elig(), dict(profile, enrollment_status=None))
    assert got == "needs_check" and results[0]["unknown_reason"] == "profile_missing"


def test_not_met_elsewhere_still_wins_over_unconfirmed(profile):
    elig = _status_elig()
    elig["conditions"].append({"field": "grade", "operator": "eq", "value": 3, "evidence": "3학년", "validation_status": "validated"})
    assert evaluate(elig, dict(profile, enrollment_status="on_leave"))[0] == "not_met"


# ---------- 점수 ----------

@pytest.mark.parametrize(
    ("deadline", "expected"),
    [("2026-10-17", 1.0), ("2026-10-31", 1.0), ("2026-11-01", 0.6), ("2026-11-16", 0.6), ("2026-11-17", 0.3), ("2026-10-16", 0.0)],
)
def test_timing_bands(notices, deadline, expected):
    n = copy.deepcopy(notices[0])
    n["application_deadline"]["date"] = deadline
    assert timing_factor(n, TODAY) == expected


def test_no_deadline_scores_zero(notices):
    assert timing_factor(notices[1], TODAY) == 0.0  # 선착순, deadline_note만 있음


def test_dated_notice_ranks_above_same_undated_notice(notices, profile):
    """관심도가 같으면 마감이 멀어도(시기 0.3) 마감일 없는 공고보다 앞선다 (D-027)."""
    far = copy.deepcopy(notices[3])
    far["notice_id"], far["application_deadline"]["date"] = "n_far", "2026-12-31"
    undated = copy.deepcopy(notices[3])
    undated["notice_id"], undated["application_deadline"], undated["lifecycle_status"] = "n_undated", None, "unknown"
    undated["published"] = {**undated["published"], "date": "2026-10-16"}  # 더 최근 게시여도
    out = recommend([undated, far], profile, today=TODAY, generated_at=NOW)
    assert [i["recommendation"]["notice_id"] for i in out["items"]] == ["n_far", "n_undated"]


def test_unevaluable_factors_leave_denominator(notices, profile):
    values = factors(notices[3], profile, TODAY)
    # 컴공 학생에게 소프트웨어 공고는 학과 통계에서도 1위 분야
    assert values == {"interest": 1.0, "role": 1.0, "major": 1.0, "major_prior": 1.0, "timing": 1.0}
    assert score(values) == 100.0
    # 관심사·전공 평가 불가, 직무 불일치, 시기 0.6 → 100 × (0 + 10×0.6) / (35 + 10)
    assert score({"interest": None, "role": 0.0, "major": None, "timing": 0.6}) == pytest.approx(13.33)


def test_no_personal_factor_means_no_score():
    assert score({"interest": None, "role": None, "major": None, "timing": 1.0}) is None


# ---------- 목록 ----------

def test_personalized_list(notices, profile):
    out = recommend(notices, profile, today=TODAY, generated_at=NOW)
    assert schema_errors("recommendation_list_response", out) == []
    assert out["mode"] == "personalized"
    ids = [i["notice"]["notice_id"] for i in out["items"]]
    assert "n_synthetic_0005" not in ids  # closed·review_pending 제외
    assert ids[0] == "n_synthetic_0004"  # 관심사·직무·전공·시기 모두 일치
    top = out["items"][0]["recommendation"]
    assert top["reason_codes"] == ["interest_match", "role_match", "major_match", "major_prior_match", "deadline_timing", "eligibility_met"]
    scores = [i["recommendation"]["score"] for i in out["items"]]
    scored = [s for s in scores if s is not None]
    assert scored == sorted(scored, reverse=True)
    assert scores[len(scored):] == [None] * (len(scores) - len(scored))  # 점수 없음은 뒤


def test_not_met_excluded(notices, profile):
    out = recommend(notices, dict(profile, major_id="mjc.business_administration"), today=TODAY, generated_at=NOW)
    assert "n_synthetic_0004" not in [i["notice"]["notice_id"] for i in out["items"]]


def test_admin_notice_excluded(notices, profile):
    notices[0]["category"] = "admin_notice"  # 교직원 채용 등 학생 대상이 아닌 공지
    for p in (profile, {}):
        ids = [i["notice"]["notice_id"] for i in recommend(notices, p, today=TODAY, generated_at=NOW)["items"]]
        assert "n_synthetic_0001" not in ids


def test_latest_mode_without_personal_input(notices):
    empty = fixture("user_profile/empty.json")
    out = recommend(notices, empty, today=TODAY, generated_at=NOW)
    assert schema_errors("recommendation_list_response", out) == []
    assert out["mode"] == "latest"
    assert all(i["recommendation"]["score"] is None for i in out["items"])
    assert all(set(i["recommendation"]["reason_codes"]) <= {"eligibility_met", "eligibility_needs_check"} for i in out["items"])


def test_tie_break_by_published_then_id(notices):
    empty = dict(fixture("user_profile/empty.json"), university_id="mjc")  # 학교 공지가 보이도록 학교만 (rank-0.8)
    a, b, c = (copy.deepcopy(notices[2]) for _ in range(3))
    a["notice_id"], a["published"]["date"] = "n_b", "2026-10-10"
    b["notice_id"], b["published"]["date"] = "n_a", "2026-10-10"
    c["notice_id"], c["published"] = "n_0", None
    d = copy.deepcopy(notices[2])
    d["notice_id"], d["published"]["date"] = "n_z", "2026-10-12"
    out = recommend([c, a, b, d], empty, today=TODAY, generated_at=NOW)
    assert [i["notice"]["notice_id"] for i in out["items"]] == ["n_z", "n_a", "n_b", "n_0"]


def test_limit_capped(notices, profile):
    out = recommend(notices * 30, profile, today=TODAY, generated_at=NOW, limit=500)
    assert len(out["items"]) == 50


def test_three_profiles_explain_differences(notices, profile):
    """P0 검증용: 프로필 3개의 조건·이유 차이. 순위를 억지로 다르게 만들지 않는다."""
    business = dict(profile, major_id="mjc.business_administration", interest_ids=["startup"], target_role_ids=["entrepreneur"])
    first_year = dict(profile, grade=1)
    outs = {name: recommend(notices, p, today=TODAY, generated_at=NOW) for name, p in
            [("computer", profile), ("business", business), ("first_year", first_year)]}
    for out in outs.values():
        assert schema_errors("recommendation_list_response", out) == []
    ids = {name: [i["notice"]["notice_id"] for i in out["items"]] for name, out in outs.items()}
    assert "n_synthetic_0004" in ids["computer"] and "n_synthetic_0004" not in ids["business"]
    assert "n_synthetic_0001" not in ids["first_year"]  # 2~3학년 대상
    assert outs["business"]["items"][0]["notice"]["notice_id"] == "n_synthetic_0001"  # 창업 관심사·직무


def test_personalized_item_without_personal_factor_has_null_score_last(notices, profile):
    untagged = copy.deepcopy(notices[2])
    untagged.update(notice_id="n_untagged", interest_tags=[], related_roles=[], related_majors=[])
    # 관심사·직무를 고르지 않은 학생: 꼬리표 없는 공고는 개인화 요소가 모두 평가 불가
    no_choice = dict(profile, interest_ids=[], target_role_ids=[])
    out = recommend([untagged, notices[3]], no_choice, today=TODAY, generated_at=NOW)
    assert schema_errors("recommendation_list_response", out) == []
    assert out["mode"] == "personalized"
    last = out["items"][-1]["recommendation"]
    assert last["notice_id"] == "n_untagged" and last["score"] is None
    assert last["reason_codes"] == ["eligibility_met"]


def test_old_notice_without_deadline_excluded(notices, profile):
    old = copy.deepcopy(notices[1])  # 0002: 확정 마감일 없음
    old.update(lifecycle_status="unknown")
    old["published"]["date"] = "2026-08-17"  # TODAY 61일 전
    recent = copy.deepcopy(old)
    recent.update(notice_id="n_recent")
    recent["published"]["date"] = "2026-08-18"  # 60일 전까지는 남긴다
    dated = copy.deepcopy(notices[0])  # 마감일을 아는 공고는 게시일과 무관
    dated["published"]["date"] = "2026-01-02"
    for p in (profile, {"university_id": "mjc"}):
        ids = [i["notice"]["notice_id"] for i in recommend([old, recent, dated], p, today=TODAY, generated_at=NOW)["items"]]
        assert ids.count("n_synthetic_0002") == 0 and "n_recent" in ids and "n_synthetic_0001" in ids


# ---------- 학과 통계 (D-020) ----------

def major_only(major_id: str) -> dict:
    return dict(fixture("user_profile/empty.json"), university_id="mjc", major_id=major_id)


def test_major_prior_value(notices, profile):
    business = major_only("mjc.business_administration")
    # 0001: business_marketing (경영학과 관심사 1위) → 1.0
    assert major_prior_factor(notices[0], business) == 1.0
    # 0003: culture_arts는 경영학과에서 거의 안 가는 분야 → 0에 가까움
    assert major_prior_factor(notices[2], business) < 0.01
    # 관심사·직무를 골라도 같은 값으로 평가한다
    assert major_prior_factor(notices[0], dict(business, interest_ids=["software"], target_role_ids=["marketer"])) == 1.0
    # 통계표에 없는 학과(자유전공), 학과 미입력
    assert major_prior_factor(notices[0], major_only("mjc.undeclared")) is None
    assert major_prior_factor(notices[0], fixture("user_profile/empty.json")) is None


def test_chosen_interest_outranks_major_stats(notices):
    # 경영학과 학생이 culture_arts를 고르면, 학과 통계 1위 분야 공고(0001)보다 고른 분야 공고(0003)가 앞선다
    student = dict(major_only("mjc.business_administration"), interest_ids=["culture_arts"])
    out = recommend(notices, student, today=TODAY, generated_at=NOW)
    ids = [i["notice"]["notice_id"] for i in out["items"]]
    assert ids.index("n_synthetic_0003") < ids.index("n_synthetic_0001")
    first = next(i for i in out["items"] if i["notice"]["notice_id"] == "n_synthetic_0001")["recommendation"]
    assert "major_prior_match" in first["reason_codes"] and "interest_match" not in first["reason_codes"]


def test_untagged_notice_is_mismatch_for_chosen_interest(notices):
    """고른 관심사의 꼬리표가 없는 공고는 불일치(0)라, 학과 통계만 맞는 공고가 고른 분야 공고를 넘지 않는다 (D-032)."""
    a = copy.deepcopy(notices[2])  # 0003 사본, 마감 8일 전
    a.update(notice_id="n_interest", interest_tags=["public_service"], related_roles=[])
    a["application_deadline"]["date"] = "2026-10-25"
    b = copy.deepcopy(a)
    b.update(notice_id="n_major_stats", interest_tags=[], related_roles=["software_developer"])
    student = dict(major_only("mjc.computer_engineering"), interest_ids=["public_service"])
    assert factors(b, student, TODAY)["interest"] == 0.0
    out = recommend([b, a], student, today=TODAY, generated_at=NOW)
    assert schema_errors("recommendation_list_response", out) == []
    items = {i["notice"]["notice_id"]: i["recommendation"] for i in out["items"]}
    assert [i["notice"]["notice_id"] for i in out["items"]] == ["n_interest", "n_major_stats"]
    assert items["n_interest"]["score"] == pytest.approx(71.59)
    assert items["n_major_stats"]["score"] == pytest.approx(42.86)
    assert "interest_match" in items["n_interest"]["reason_codes"]
    assert "major_prior_match" in items["n_major_stats"]["reason_codes"]
    assert "interest_match" not in items["n_major_stats"]["reason_codes"]


def test_major_only_profile_ranks_by_major_stats(notices):
    out = recommend(notices, major_only("mjc.business_administration"), today=TODAY, generated_at=NOW)
    assert schema_errors("recommendation_list_response", out) == []
    assert out["mode"] == "personalized"
    top = out["items"][0]["recommendation"]
    assert out["items"][0]["notice"]["notice_id"] == "n_synthetic_0001"
    assert "major_prior_match" in top["reason_codes"]
    # 통계 값이 낮은 공고에는 이유를 붙이지 않는다
    culture = next(i for i in out["items"] if i["notice"]["notice_id"] == "n_synthetic_0003")
    assert "major_prior_match" not in culture["recommendation"]["reason_codes"]
    assert culture["recommendation"]["score"] is not None  # 0점으로 평가됨 (학과 꼬리표가 없어도)


def test_major_prior_table_covers_dictionary():
    majors = json.loads((ROOT / "contracts/dictionaries/majors.json").read_text(encoding="utf-8"))["items"]
    table = load_prior()
    # 숭의(sewu.*)는 학과 통계를 넣지 않는다 (D-045)
    missing = sorted(m["id"] for m in majors if m["id"] not in table and m["university_id"] != "sewu")
    assert missing == ["mjc.undeclared"]  # 자유전공학과는 대응하는 커리어넷 학과가 없다


# ---------- 목록에 없는 학교 (unlisted, D-043) ----------

def _ids(out: dict) -> list[str]:
    return [i["notice"]["notice_id"] for i in out["items"]]


def _school_and_external() -> list[dict]:
    school = fixture("notice/explicitly_unrestricted.json")  # mjc_www_notice, 조건 없음
    external = fixture("notice/external_contest.json")  # wevity_contest
    school_cond = fixture("notice/date_only_timezone_unknown.json")  # mjc 본교 조건 포함
    return [school, external, school_cond]


@pytest.mark.parametrize("university_id", ["unlisted", None])
def test_unlisted_or_no_school_student_sees_only_external_notices(profile, university_id):
    """목록에 없는 학교·학교 안 고른 학생은 교외 공고만 (D-043, rank-0.8)."""
    notices = _school_and_external()
    unlisted = dict(profile, university_id=university_id, major_id=None)
    out = recommend(notices, unlisted, today=TODAY, generated_at=NOW)
    assert schema_errors("recommendation_list_response", out) == []
    assert _ids(out) == [notices[1]["notice_id"]]
    # 검색·분류에서도 같은 규칙
    searched = recommend(notices, unlisted, today=TODAY, generated_at=NOW, query=notices[0]["title"][:4])
    assert all(i not in _ids(searched) for i in (notices[0]["notice_id"], notices[2]["notice_id"]))


def test_mjc_student_sees_school_and_external_notices(profile):
    notices = _school_and_external()
    out = recommend(notices, dict(profile, university_id="mjc"), today=TODAY, generated_at=NOW)
    assert notices[0]["notice_id"] in _ids(out)
    assert notices[1]["notice_id"] in _ids(out)


def test_unlisted_fails_school_condition_without_filter(profile):
    """'본교 재학생' 조건(university_id eq mjc)은 필터와 별개로 unlisted에게 not_met이다."""
    cond_notice = fixture("notice/date_only_timezone_unknown.json")
    status, results = evaluate(cond_notice["eligibility"], dict(profile, university_id="unlisted", major_id=None))
    assert status == "not_met"
    assert [r["status"] for r in results if r["field"] == "university_id"] == ["not_met"]
    # null 학생은 비교할 수 없어 needs_check 쪽
    status_null, _ = evaluate(cond_notice["eligibility"], dict(profile, university_id=None))
    assert status_null == "needs_check"


# ---------- 학교 출처 공지는 같은 학교 학생에게만 (두 번째 학교 숭의, D-045) ----------

SEWU_TODAY = date(2026, 11, 20)  # 숭의 합성 공지(신청 ~ 12-04)가 열려 있는 날
SEWU_NOW = "2026-11-20T03:05:00Z"


def _sewu_notice_and_others() -> tuple[dict, dict, dict]:
    sewu = fixture("notice/sewu_notice_scholarship.json")
    mjc = fixture("notice/explicitly_unrestricted.json")
    external = fixture("notice/external_contest.json")
    return sewu, mjc, external


def _ids_on(notices: list[dict], profile: dict) -> list[str]:
    out = recommend(notices, profile, today=SEWU_TODAY, generated_at=SEWU_NOW)
    assert schema_errors("recommendation_list_response", out) == []
    return _ids(out)


def test_sewu_notice_is_visible_only_to_sewu_students(profile):
    sewu, mjc, external = _sewu_notice_and_others()
    assert sewu["source_id"] == "sewu_www_notice"
    for school in ("mjc", "unlisted", None):
        ids = _ids_on([sewu], dict(profile, university_id=school, major_id=None))
        assert sewu["notice_id"] not in ids, school
    ids = _ids_on([sewu, mjc, external], dict(profile, university_id="sewu", major_id=None))
    assert sewu["notice_id"] in ids


def test_mjc_notice_is_hidden_from_sewu_students_but_external_is_kept(profile):
    sewu, mjc, external = _sewu_notice_and_others()
    ids = _ids_on([sewu, mjc, external], dict(profile, university_id="sewu", major_id=None))
    assert mjc["notice_id"] not in ids
    assert external["notice_id"] in ids


def test_sewu_notice_is_hidden_from_search_of_other_schools(profile):
    sewu, _, _ = _sewu_notice_and_others()
    out = recommend(
        [sewu], dict(profile, university_id="mjc"), today=SEWU_TODAY, generated_at=SEWU_NOW, query=sewu["title"][:4]
    )
    assert _ids(out) == []


def test_minor_only_notice_excluded_from_list_and_search(notices, profile):
    """미성년 전용 공고는 맞춤·최신 모드와 검색 모두에서 빠지고, 나머지 항목은 그대로다 (D-086)."""
    before = {p_key: recommend(copy.deepcopy(notices), p, today=TODAY, generated_at=NOW) for p_key, p in (("p", profile), ("e", {}))}
    notices[0]["eligibility"]["unresolved_conditions"].append({"evidence": "참가대상: 5세~13세 어린이", "note": None})
    title = notices[0]["title"]
    for p_key, p in (("p", profile), ("e", {})):
        out = recommend(notices, p, today=TODAY, generated_at=NOW)
        assert "n_synthetic_0001" not in [i["notice"]["notice_id"] for i in out["items"]]
        assert [i for i in before[p_key]["items"] if i["notice"]["notice_id"] != "n_synthetic_0001"] == out["items"]
        assert recommend(notices, p, today=TODAY, generated_at=NOW, query=title)["items"] == []
        assert recommend(notices, p, today=TODAY, generated_at=NOW, category=notices[0]["category"])["items"] == [
            i for i in out["items"] if i["notice"]["category"] == notices[0]["category"]
        ]


# ---------- 교외 출처끼리 같은 공고 (D-096) ----------

def _external(base: dict, notice_id: str, source_id: str, title: str, deadline: str = "2026-11-02") -> dict:
    n = copy.deepcopy(base)
    n.update(notice_id=notice_id, source_id=source_id, title=title)
    n["application_deadline"] = dict(n["application_deadline"] or {}, date=deadline)
    return n


def test_same_external_notice_listed_once(notices, profile):
    base = notices[0]
    w = _external(base, "n_ext_w", "wevity_contest", "2027 합성 레드버튼 보드게임 공모전")
    c = _external(base, "n_ext_c", "contestkorea_contest", "2027년 제1차 합성 레드버튼 보드게임 공모전")
    t = _external(base, "n_ext_t", "thinkgood_contest", "[합성] 2027 합성 레드버튼 보드게임 공모전")
    other = _external(base, "n_ext_o", "linkareer_contest", "합성 오디션 공모전")
    for p in (profile, {}):
        out = recommend([t, c, w, other], p, today=TODAY, generated_at=NOW)
        ids = [i["notice"]["notice_id"] for i in out["items"]]
        assert ids.count("n_ext_c") + ids.count("n_ext_w") + ids.count("n_ext_t") == 1
        assert "n_ext_o" in ids
        assert "n_ext_c" in ids  # 대표는 정렬 순서로 앞선 쪽(같은 점수·게시일이면 notice_id)
        assert all("_notice" not in i for i in out["items"])


def test_same_external_dedupe_keeps_limit_and_school_notices(notices, profile):
    base = notices[0]
    dups = [_external(base, f"n_ext_{i}", src, "합성 헬멧 그래픽 디자인 공모전 2026")
            for i, src in enumerate(("wevity_contest", "linkareer_contest", "thinkgood_contest"))]
    distinct = [_external(base, f"n_dist_{i}", "wevity_contest", f"합성 {w} 공모전") for i, w in enumerate(("사진", "영상", "수기"))]
    school = [dict(copy.deepcopy(base), notice_id=f"n_school_{i}") for i in range(2)]  # 학교 공지는 같은 제목이어도 묶지 않음
    out = recommend(dups + distinct + school, profile, today=TODAY, generated_at=NOW, limit=5)
    ids = [i["notice"]["notice_id"] for i in out["items"]]
    assert len(ids) == 5 and sum(i.startswith("n_ext_") for i in ids) == 1
    full = recommend(dups + distinct + school, profile, today=TODAY, generated_at=NOW, limit=50)
    full_ids = [i["notice"]["notice_id"] for i in full["items"]]
    assert {"n_school_0", "n_school_1"} <= set(full_ids) and len(full_ids) == 6
