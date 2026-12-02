"""관심 분야·직무·학과 꼬리표에서 글자만 겹치는 말 (rule-0.18).

'전자우편'·'자기계발'·'창간호'·'문화체육관광부'처럼 낱말 일부가 분야 이름과 겹치는 문장에는 꼬리표를 붙이지 않고,
지원 전공·분야를 적은 문장에는 그대로 붙인다. 실제 공고 짝은 2026-12-01 수집 원문의 해당 줄만 짧게 옮겼다.
"""
import pytest

from backend.analysis import RuleBasedAnalyzer
from backend.sources import source_config

from .test_analysis import raw_notice

MJC = source_config("mjc_www_notice")
JOB = source_config("mjc_www_job")
TITLE = "[합성 샘플] 참가자 모집 안내"


def fields_for(body: str, source=MJC, title=TITLE) -> dict:
    raw = raw_notice(body, title=title)
    raw["source_id"] = source.source_id
    return RuleBasedAnalyzer().analyze(raw, source)


@pytest.mark.parametrize(
    "line",
    [
        "지원 전공: 정보통신, 전기·전자 등 공학계열",
        "전기, 전자, 기계 등 공학계열 전공자",
        "전자공학과 재학생 대상",
        "전기 전자 계열 전공자 우대",
        "반도체 설비 유지보수",
        "임베디드 개발 실습",
        "전자·전기 분야 신입",
        "전자 분야 직무 경험",
    ],
)
def test_electronics_field_lines_tagged(line):
    assert "electronics_hw" in fields_for(line)["interest_tags"]


@pytest.mark.parametrize(
    "line",
    [
        "작품은 전자우편으로 제출",
        "전자파일로 접수",
        "모집 분야: 전자책, 웹소설",
        "전자서명 후 제출",
        "전자도서관 이용 안내",
        "전자의무기록시스템 사용",
        "전자 바이올린 연주자",
        "어르신 운전자 교통안전",
        "도전자립지원사업 멘토링",
        "삼성전자의 공식 파트너사",
    ],
)
def test_electronics_lookalikes_not_tagged(line):
    assert "electronics_hw" not in fields_for(line)["interest_tags"]


def test_package_design_vs_major_lines():
    """패키지디자인대전의 포장 대상 품목은 빠지고, 채용 공고의 지원 전공은 남는다 (한 테스트에서 함께 확인)."""
    package = fields_for(
        "공모 대상: 식품, 화장품, 전기·전자제품 등 다양한 산업 분야\n"
        "포장재가 아닌 제품 자체(조명, 보드, 전자제품 등)은 불가",
        title="[합성 샘플] 패키지디자인 공모 안내",
    )
    assert "electronics_hw" not in package["interest_tags"]
    for line in (
        "전기, 전자, 기계 등 공학계열 전공자",  # 테크윙
        "정보통신, 전기·전자 등 공학계열",  # 와이어블
        "화공, 기계, 전기전자 관련 전공자",  # S-OIL
    ):
        job = fields_for("지원 자격\n" + line, source=JOB, title="[합성 샘플] 신입사원 채용")
        assert "electronics_hw" in job["interest_tags"], line


def test_mechanical_lookalikes():
    assert "mechanical_manufacturing" not in fields_for("자기계발비 지원")["interest_tags"]
    assert "mechanical_manufacturing" not in fields_for("무기계약직 전환")["interest_tags"]
    assert "mechanical_manufacturing" in fields_for("기계설비직 채용")["interest_tags"]
    assert "mechanical_manufacturing" in fields_for("생산직 신입")["interest_tags"]


def test_health_lookalikes():
    assert "health" not in fields_for("창간호 소설 공모")["interest_tags"]
    assert "healthcare" not in fields_for("창간호 소설 공모")["related_roles"]
    nurse = fields_for("간호사 상주")
    assert "health" in nurse["interest_tags"] and "healthcare" in nurse["related_roles"]
    assert "health" in fields_for("보건의료 분야")["interest_tags"]


def test_sports_agency_names_not_tagged():
    for line in ("문화체육관광부 장관상 수여", "후원: 국민체육진흥공단", "국민체육진흥기금 지원 사업"):
        f = fields_for(line)
        assert "sports" not in f["interest_tags"] and "mjc.sports" not in f["related_majors"], line
    f = fields_for("생활체육 지도자 모집")
    assert "sports" in f["interest_tags"] and "mjc.sports" in f["related_majors"]
    assert "sports" in fields_for("주최: 문화체육관광부\n대학생 스포츠 기자단")["interest_tags"]

# ---- 채용·인턴 꼬리표는 제목 + 직무 구절 (rule-0.19, D-078). 본문은 [합성 샘플] 짧은 글 ----

JOBT = "[합성 샘플] 채용 안내"


def job_fields(body: str, title=JOBT) -> dict:
    return fields_for(body, JOB, title)


def test_board_header_with_u119e_not_startup():
    body = "명지전문대학 / 진로취ᆞ창업팀 https://example.invalid\n모집 직종 / 사무 보조"
    for source in (JOB, MJC):
        f = fields_for(body, source, JOBT if source is JOB else TITLE)
        assert "startup" not in f["interest_tags"] and "entrepreneur" not in f["related_roles"]
    f = fields_for("진로취ㆍ창업팀 안내", MJC)
    assert "startup" not in f["interest_tags"]
    assert "startup" in fields_for("창업 아이디어 공모", MJC)["interest_tags"]


def test_board_boilerplate_lines_dropped_all_categories():
    body = "※ 메일 제목 양식 ※\n[지원 업체명] 학번 학과 이름 자기소개서/이력서\n[필독 공지사항] 문화 예술 창업\nJOB-Cafe 추천채용"
    for source, title in ((JOB, JOBT), (MJC, TITLE)):
        f = fields_for(body, source, title)
        assert not f["interest_tags"] and not f["related_roles"]


def test_company_intro_paragraph_not_tagged():
    body = "*회사소개 / 합성전자의 공식 파트너사로서 문화 예술 반도체 분야 기업입니다\n해외 창업 지원 사업도 합니다.\n담당 업무 / 회계 장부 정리"
    f = job_fields(body)
    assert f["interest_tags"] == ["finance_accounting"] and f["related_roles"] == ["accountant"]


def test_benefit_phrases_not_tagged_even_without_marker():
    body = "담당 업무 / 영상 편집\n연차제도, 출산휴가, 자유로운 휴가문화, 문화생활비 지원, 인센티브, 해외연수 지원"
    f = job_fields(body)
    assert "media_content" in f["interest_tags"]
    assert "culture_arts" not in f["interest_tags"] and "global_language" not in f["interest_tags"]
    assert "culture_arts" in fields_for("자유로운 휴가문화", MJC)["interest_tags"]  # 채용이 아니면 그대로


def test_duty_lines_and_support_conditions_tagged():
    f = job_fields("담당 업무\n- 반도체 설비 점검\n지원 자격: 기계 관련 전공자")
    assert {"electronics_hw", "mechanical_manufacturing"} <= set(f["interest_tags"])
    assert "hw_engineer" in f["related_roles"]
    f = job_fields("전기, 전자, 기계 등 공학계열 전공자 / 접수 방법 이메일", title="[합성 샘플] 인턴 모집")
    assert "electronics_hw" in f["interest_tags"]


def test_mixed_table_line_keeps_job_cell():
    body = "무 모집인원 근무시간 / 마케팅 담당 00명\n08:30-17:30 / 급여 3,000만원\n접수마감일 / 합성 문화 재단"
    f = job_fields(body)
    assert "business_marketing" in f["interest_tags"] and "marketer" in f["related_roles"]
    assert "culture_arts" not in f["interest_tags"]
    f = job_fields("근무시간 / 기술영업 엔지니어 00명\n급여 / 면접 후 협의")
    assert "business_marketing" in f["interest_tags"]  # 영업은 관심 분야 규칙 그대로
    assert "marketer" not in f["related_roles"]


def test_no_job_phrase_means_title_only():
    body = "회사소개 / 합성 문화 예술 반도체 기업\n복리후생 / 문화 휴가 수당\n접수 방법 / 이메일 창업팀"
    f = job_fields(body, title="[합성 샘플] 반도체 장비 채용")
    assert f["interest_tags"] == ["electronics_hw"]
    f = job_fields(body)
    assert f["interest_tags"] == [] and f["related_roles"] == []


def test_marketer_needs_marketing_work():
    assert "marketer" not in job_fields("모집 직종 / 영업 신입")["related_roles"]
    assert "marketer" not in job_fields("모집 직종 / 세일즈 파트너")["related_roles"]
    assert "marketer" in job_fields("담당 업무 / 브랜드 마케팅 보조")["related_roles"]
    assert "marketer" in job_fields("담당 업무 / 온라인 광고 기획")["related_roles"]
    assert "marketer" in fields_for("영업 서포터즈 모집", MJC)["related_roles"]  # 채용 아닌 분류는 그대로


def test_device_service_phrase_counts_but_bare_service_engineer_does_not():
    assert "electronics_hw" in job_fields("모집 직종 / 사무기기 및 IT기기 설치·유지보수")["interest_tags"]
    assert "hw_engineer" in job_fields("업무 / 필드 엔지니어")["related_roles"]
    assert "electronics_hw" in job_fields("업무 / 장비 엔지니어")["interest_tags"]
    assert "electronics_hw" not in job_fields("업무 / 서비스 엔지니어")["interest_tags"]
    assert "electronics_hw" not in job_fields("업무 / 건물 시설 유지보수")["interest_tags"]
    assert "electronics_hw" not in job_fields("회사소개 / 삼성전자 파트너사\n담당 업무 / 고객 응대")["interest_tags"]


def test_job_title_with_damdangja_kept_but_contact_dropped():
    """'홍보 담당자'처럼 직무를 가리키는 '담당자'는 남기고, 연락처 문맥('채용 담당자', '담당자 이메일')만 뺀다."""
    f = job_fields("모집 직종 / 브랜드 홍보 담당자 1명\n채용담당자 담당자이메일 / 문화 예술 창업")
    assert "marketer" in f["related_roles"]
    assert "culture_arts" not in f["interest_tags"] and "startup" not in f["interest_tags"]


# ---- Codex 검토(01deb1d) 재현 입력 ----

def test_skip_words_do_not_drop_job_names():
    """'복지'·'사내'·'서류'가 들어간 직무 이름(사회복지사, 사내 소프트웨어 개발, 회계 서류 관리)은 빼지 않는다."""
    f = job_fields("모집 직종 / 사회복지사 1명")
    assert "education_welfare" in f["interest_tags"] and "social_worker" in f["related_roles"]
    assert "mjc.social_welfare" in f["related_majors"]
    f = job_fields("담당 업무 / 사내 소프트웨어 개발")
    assert "software" in f["interest_tags"] and "software_developer" in f["related_roles"]
    f = job_fields("담당 업무 / 회계 서류 관리")
    assert "finance_accounting" in f["interest_tags"] and "accountant" in f["related_roles"]


def test_company_intro_sentence_with_work_word_stays_excluded():
    """회사 소개 문장 속 '근무하는'은 구역 머리가 아니다: 다음 직무 머리까지 회사 소개로 뺀다."""
    f = job_fields("회사소개 / 반도체 분야에서 100명이 근무하는 기업입니다\n담당 업무 / 회계 장부 정리")
    assert f["interest_tags"] == ["finance_accounting"]
    assert "hw_engineer" not in f["related_roles"] and "mjc.electronic_engineering" not in f["related_majors"]


def test_benefit_content_after_separate_header_excluded():
    """복리후생 머리와 내용이 다른 칸·다른 줄이어도 혜택(외국어 교육 지원)을 직무로 쓰지 않는다."""
    for body in ("담당 업무 / 회계 장부 정리\n복리후생 / 외국어 교육 지원", "담당 업무 / 회계 장부 정리\n복리후생\n외국어 교육 지원"):
        assert job_fields(body)["interest_tags"] == ["finance_accounting"]


def test_info_header_does_not_swallow_next_cell():
    """표를 글로 옮긴 줄: '근무시간' 머리 바로 뒤 칸이 다른 열의 직무 값이어도 남긴다."""
    f = job_fields("근무시간 / 기술영업 엔지니어 00명\n급여 / 면접 후 협의")
    assert "business_marketing" in f["interest_tags"]


def test_board_notice_rules_only_for_job_and_per_cell():
    """게시판 안내 판정은 채용·인턴에서만, 줄이 아니라 칸 단위로. 프로그램 공지의 '자소서 첨삭'은 그대로 꼬리표 글에 남는다."""
    f = fields_for("프로그램 내용: 소프트웨어 개발자 자소서 첨삭", MJC, "[합성 샘플] 취업 특강")
    assert f["category"] == "education_program"
    assert "software" in f["interest_tags"] and "software_developer" in f["related_roles"]
    f = job_fields("모집 직종 / 회계 / 모집인원 1명 / 메일 제목 양식")
    assert "finance_accounting" in f["interest_tags"]


def test_category_unchanged_by_tag_noise_extension():
    """꼬리표용 부서 이름 지우기 보강('ᆞ')은 분류를 바꾸지 않는다(분류는 rule-0.18과 같은 패턴)."""
    f = fields_for("진로취ᆞ창업팀\n참가 신청 안내", MJC, "[합성 샘플] 참가자 모집")
    assert f["category"] == "startup"
    assert "startup" not in f["interest_tags"]


def test_job_words_stay_within_one_item():
    """직무 낱말은 한 쉼표 항목 안에서만: '광고 매체 서버 소프트웨어 개발'은 마케터가 아니고, 'PC기기 판매, 자동차 수리'는 전자 직무가 아니다."""
    assert "marketer" not in job_fields("담당 업무 / 광고 매체 서버 소프트웨어 개발")["related_roles"]
    f = job_fields("담당 업무 / PC기기 판매, 자동차 수리")
    assert "hw_engineer" not in f["related_roles"] and "electronics_hw" not in f["interest_tags"]


# ---- Codex 재검토(a748911) 재현 입력 ----

def test_table_header_row_maps_next_row_by_column():
    """표의 머리 줄('모집 직종 / 복리후생') 다음 줄 값은 같은 순서의 머리를 따른다: 직무 열은 쓰고 혜택 열은 뺀다."""
    f = job_fields("모집 직종 / 복리후생\n소프트웨어 개발 / 외국어 교육 제공")
    assert "software" in f["interest_tags"] and "software_developer" in f["related_roles"]
    assert "mjc.computer_engineering" in f["related_majors"] and "global_language" not in f["interest_tags"]


def test_info_word_removed_only_as_span():
    """안내 낱말(급여·지원금·시각)은 그 부분만 지우고 직무 항목은 남긴다."""
    f = job_fields("담당 업무 / 회계 및 급여 관리")
    assert "finance_accounting" in f["interest_tags"] and "accountant" in f["related_roles"]
    assert "mjc.tax_accounting" in f["related_majors"]
    f = job_fields("담당 업무 / 사회복지 프로그램 운영 및 지원금 관리")
    assert "education_welfare" in f["interest_tags"] and "social_worker" in f["related_roles"]
    f = job_fields("소프트웨어 개발 1명 09:00~18:00")
    assert "software" in f["interest_tags"] and "software_developer" in f["related_roles"]


def test_value_under_job_header_kept_without_hint_word():
    """직무 머리 바로 뒤 값은 직무 낱말 목록에 없어도 직무로 쓴다('승무원', 'UX')."""
    f = job_fields("모집 직종 / 승무원")
    assert "service" in f["related_roles"] and "mjc.aviation_service" in f["related_majors"]
    assert "designer" in job_fields("모집 직무 / UX")["related_roles"]


def test_numbered_section_headers():
    """앞 번호가 붙은 머리('3. 복리후생', '2. 담당 업무')도 구역 머리로 본다."""
    assert job_fields("담당 업무 / 회계 장부 관리\n3. 복리후생\n외국어 교육 제공")["interest_tags"] == ["finance_accounting"]
    f = job_fields("회사소개\n반도체 제조 기업입니다\n2. 담당 업무\n회계 장부 관리")
    assert "finance_accounting" in f["interest_tags"] and "electronics_hw" not in f["interest_tags"]


def test_activity_benefit_paragraph_excluded():
    """인턴·활동 공고의 '활동 혜택' 단락(머리가 줄에 홀로)은 다음 머리까지 뺀다."""
    f = fields_for("활동 내용 / 회계 장부 관리\n활동 혜택\n소프트웨어 교육 제공", source_config("linkareer_activity"),
                   "[합성 샘플] 인턴 모집")
    assert "finance_accounting" in f["interest_tags"]
    assert "software" not in f["interest_tags"] and "software_developer" not in f["related_roles"]


def test_ad_ops_software_developer_is_not_marketer():
    assert job_fields("담당 업무 / 광고 운영 소프트웨어 개발")["related_roles"] == ["software_developer"]


def test_device_and_maintenance_of_different_tasks_not_joined():
    """'사무기기 판매 및 매장 시설 유지보수'처럼 '및'으로 다른 업무를 이으면 전자 직무로 묶지 않는다. 기기 곁 '판매·유지보수'는 묶는다."""
    f = job_fields("담당 업무 / 사무기기 판매 및 매장 시설 유지보수")
    assert "electronics_hw" not in f["interest_tags"] and "hw_engineer" not in f["related_roles"]
    f = job_fields("고용형태 / 사무기기 및 IT기기 판매·유지보수 정규직")
    assert "electronics_hw" in f["interest_tags"] and "hw_engineer" in f["related_roles"]


# ---- Codex 재검토(87f4ab9) 재현 입력 ----

def test_table_columns_hold_for_every_data_row():
    """표 머리 줄 뒤 데이터 줄이 여럿이어도 같은 열 대응을 쓴다(둘째 줄의 'UX'는 직무, '간호사 상주'는 복리후생)."""
    f = job_fields("모집 직종 / 복리후생\n회계 / 식대 지원\nUX / 간호사 상주")
    assert {"accountant", "designer"} <= set(f["related_roles"])
    assert "healthcare" not in f["related_roles"] and "health" not in f["interest_tags"]


def test_inline_job_header_context_continues_to_next_line():
    """'우대사항 / …' 다음 줄('- 일본어 …')도 직무 단락으로 이어진다."""
    f = job_fields("우대사항 / 외국어 능통자 우대\n- 일본어 SJPT LEVEL 6 이상 보유")
    assert "global_language" in f["interest_tags"] and "mjc.japanese" in f["related_majors"]


def test_benefit_items_dropped_even_in_job_paragraph():
    """직무 단락 안에 섞인 혜택 나열도 뺀다."""
    f = fields_for("담당 업무\n회계 장부 관리\n연차제도, 자유로운 휴가문화, 외국어 교육 지원", source_config("linkareer_activity"),
                   "[합성 샘플] 인턴 모집")
    assert f["interest_tags"] == ["finance_accounting"]


def test_linkareer_company_and_service_intro_header():
    """링커리어 '■ 기업 및 서비스 소개' 단락은 회사 소개로 빼고, '■ 모집 개요'에서 끝난다."""
    f = fields_for("■ 기업 및 서비스 소개\nAI 엔지니어 출신 대표가 설립한 기업입니다.\n■ 모집 개요\n담당 업무 / 회계",
                   source_config("linkareer_activity"), "[합성 샘플] 인턴 모집")
    assert "finance_accounting" in f["interest_tags"]
    assert "ai_data" not in f["interest_tags"] and "data_ai" not in f["related_roles"]


def test_marketing_strategy_development_is_marketer():
    """'개발'이 붙어도 개발 대상이 소프트웨어가 아니면 마케터다('마케팅 전략 개발')."""
    assert job_fields("담당 업무 / 마케팅 전략 개발")["related_roles"] == ["marketer"]
    assert "marketer" not in job_fields("담당 업무 / 광고 운영 소프트웨어 개발")["related_roles"]


def test_qualification_boilerplate_not_tagged():
    """자격 요건·제출 서류의 상투 문구는 꼬리표 근거가 아니다: '전문학사'의 '문학', '해외여행에 결격사유가 없는 자',
    '국내/해외 출장 가능자', '어학성적증명서', '자유로운 수평문화'. 실제 해외 근무('해외 출장 / 연간 6개월')는 그대로 본다."""
    f = job_fields("지원 자격 / 전문학사 이상\n- 해외여행에 결격사유가 없는 자\n- 국내/해외 출장 가능자\n담당 업무 / 회계 장부 관리"
                   "\n제출 서류 / 이력서, 어학성적증명서\n자유로운 수평문화")
    assert f["interest_tags"] == ["finance_accounting"]
    assert "global_language" in job_fields("담당 업무 / 해외 출장 / 연간 약 6개월")["interest_tags"]


# ---- Codex 재검토(3b1bc54) 재현 입력 (실제 공고 형식을 줄인 합성 본문) ----

def test_headcount_table_lists_jobs():
    """'모집인원' 아래 직무별 인원표('금융일반 : 340명')의 직무 이름을 쓴다."""
    f = job_fields("■ 모집인원 / - 금융일반 : 340명\n- 디지털·IT : 50명")
    assert "finance_accounting" in f["interest_tags"]


def test_company_intro_header_with_homepage_url():
    """'회사소개 (홈페이지: https://…)'도 회사 소개 머리: 주소의 쌍점에서 머리가 쪼개지지 않는다."""
    f = job_fields("* / 회사소개 (홈페이지: https://www.example.invalid)\n네트워크 하드웨어부터 소프트웨어까지 공급하는 기업입니다"
                   "\n담당 업무 / 회계 장부 관리")
    assert f["interest_tags"] == ["finance_accounting"]


def test_prefixed_qualification_header_is_job_header():
    """'[필수지원자격]'도 직무 머리: 다음 줄('패션을 사랑하고 …')도 자격 근거로 쓴다."""
    f = job_fields("[필수지원자격] / 만18세이상으로 고졸이상의 학력소유\n패션을 사랑하고 다이나믹한 환경에서 근무 가능한 분")
    assert "mjc.fashion_living_design" in f["related_majors"]


def test_overseas_travel_disqualification_variants():
    for body in ("지원 자격 / 해외여행(출장)에 결격 사유가 없는 자",
                 "지원 자격 / 해외 여행시 결격사유가 없으며, 입사초기 신입사원·직무교육에 성실히 참여하고 정상적인 근무가 가능한 자"):
        assert "global_language" not in job_fields(body)["interest_tags"], body


def test_benefit_word_inside_duty_kept_in_job_paragraph():
    """직무 머리 아래에서 업무 낱말이 함께 있으면 혜택 낱말이 섞여도 직무로 남긴다."""
    f = job_fields("담당 업무 / 회계 및 퇴직금 정산")
    assert "finance_accounting" in f["interest_tags"] and "accountant" in f["related_roles"]
    assert "educator" in job_fields("모집 직종 / 사내 어린이집 보육교사")["related_roles"]


def test_table_header_with_neutral_column_label():
    """표 머리 줄에 직무·안내 머리가 아닌 열 이름('인원')이 섞여도 머리 줄로 보고 열 위치를 지킨다: 근무지 열 '반도체 공장'은 직무가 아니다."""
    f = job_fields("모집 부문 / 인원 / 근무지\n회계 / 1명 / 반도체 공장")
    assert "finance_accounting" in f["interest_tags"]
    assert "electronics_hw" not in f["interest_tags"] and "hw_engineer" not in f["related_roles"]
    assert "mjc.electronic_engineering" not in f["related_majors"]
    assert "service" in job_fields("모집 직종 / 승무원")["related_roles"]  # 값 칸은 열 이름으로 오인하지 않는다


@pytest.mark.parametrize("label", ["채용인원", "TO", "선발수"])
def test_table_header_with_unlisted_column_label(label):
    """목록에 없는 열 이름('채용인원', 'TO')이 섞여도 직무·안내 머리가 둘 이상이면 머리 줄로 보고 열 위치를 지킨다."""
    f = job_fields(f"모집 부문 / {label} / 근무지\n회계 / 1명 / 반도체 공장")
    assert "finance_accounting" in f["interest_tags"]
    assert "electronics_hw" not in f["interest_tags"] and "hw_engineer" not in f["related_roles"]


@pytest.mark.parametrize("body", ["모집 직종 / 승무원 / 근무지 / 서울", "모집 직종 / 승무원 / 근무지 / 인천 / 고용 형태 / 정규직"])
def test_alternating_head_value_line_is_not_header_row(body):
    """머리와 값이 번갈아 나오는 줄은 표 머리가 아니다: '승무원'(꼬리표 규칙에 걸리는 직무 값)을 그대로 쓴다."""
    f = job_fields(body)
    assert "service" in f["related_roles"] and "mjc.aviation_service" in f["related_majors"]


def test_head_value_line_with_job_word_is_not_header_row():
    """'담당 업무 / 회계 / 급여'의 '회계'는 직무 낱말이 있는 값이라 머리 줄로 보지 않는다."""
    assert "finance_accounting" in job_fields("담당 업무 / 회계 / 급여")["interest_tags"]
