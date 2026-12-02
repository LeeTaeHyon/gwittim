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
