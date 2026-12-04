"""미성년 전용 공고 판정 (D-086). 실제 공고 근거 줄을 줄인 합성 입력."""
import pytest

from backend.recommendation.audience import is_minor_only


def notice(*evidence, unrestricted=False, notes=None):
    notes = notes or [None] * len(evidence)
    return {
        "eligibility": {
            "conditions": [],
            "unresolved_conditions": [{"evidence": e, "note": n} for e, n in zip(evidence, notes)],
            "extraction_complete": False,
            "explicitly_unrestricted": unrestricted,
            "unrestricted_evidence": None,
        }
    }


@pytest.mark.parametrize(
    "lines",
    [
        # 국제학생미술대회: 분류 칸에 '기타'가 붙어도 나이 줄 상한 13세로 잡는다
        ("응모대상: 어린이, 초등학생, 기타", "참가대상: 5세~13세 (3월 새학기 기준 나이 등록-유치부/초등저/초등고)"),
        ("참가대상: 어린이, 초등학생, 중학생, 고등학생, 동 연령대 청소년",),
        ("모집대상: 유치부, 초등부, 중등부, 고등부",),
        ("참가 자격 : 만 7~18세 청소년",),
        ("지원대상은 18세 이하 학생",),
        ("응모대상 / 만 14세 미만 어린이",),
        # 학교급이 붙은 재학은 열린 대상이 아니다 (Codex 검토 2)
        ("참가대상: 고등학교 재학생",),
        ("참가대상: 중·고등학교 재학 중인 학생",),
        # 한 구간의 하한·상한을 함께 읽는다 (Codex 검토 3)
        ("참가대상: 만 13세 이상 18세 이하",),
        ("참가대상: 만 13세 이상 19세 미만 청소년",),
        # '및'으로 이은 하한·상한도 한 구간 (Codex 검토 2차 2)
        ("참가대상: 만 13세 이상 및 만 18세 이하",),
        # 역할 낱말이 있어도 나이·명칭이 지원자를 꾸미면 미성년 전용 (Codex 검토 3차)
        ("모집대상: 만 18세 이하 청소년 봉사자",),
    ],
)
def test_minor_only(lines):
    assert is_minor_only(notice(*lines))


@pytest.mark.parametrize(
    "lines",
    [
        # 작품 독자이지 지원자가 아니다(대상 항목 줄이 아님)
        ("모집 부문: 장편동화(초등학생 대상)",),
        # 미성년 참가 절차일 뿐 대상 제한이 아니다
        ("만 14세 미만 참가자는 법정대리인 동의서 제출",),
        # 기관 이름의 '청소년'
        ("고양시청소년재단 정규직 채용", "응시자격: 학력 제한 없음"),
        ("참가대상: 만 13~24세 청소년",),
        ("참가대상: 초·중·고·대학생 및 일반인",),
        ("응모대상: 청소년 및 청년(만 9~24세)",),
        # 상한 19세는 대학 1학년이 있을 수 있어 남긴다
        ("참가대상: 만 5세~19세",),
        # 띵굿 분류 칸 '기타'는 무엇이든 될 수 있어 미성년 낱말만으로 판단하지 않는다
        ("응모대상: 중학생, 고등학생, 동 연령대 청소년, 기타",),
        # 성인 부문이 따로 있다
        ("응모대상: 어린이, 초등학생", "참가대상: 만 19세 이상"),
        ("응모대상: 어린이, 개인 또는 팀",),
        # 지원자의 역할을 설명하는 문장 (Codex 검토 1)
        ("모집대상: 초등학생을 지도할 강사",),
        ("모집대상: 청소년 멘토링 봉사자",),
        # 나이가 지도 대상을 말한다 (Codex 검토 2차 1)
        ("모집대상: 만 18세 이하 청소년을 지도할 강사",),
        ("모집대상: 5세~13세 아동 돌봄 도우미",),
        ("참가대상: 만 13세 이상 및 만 24세 이하",),
        ("참가대상: 고등학교 재학생 및 대학생",),
        ("참가대상: 고등학교 졸업 학력 이상",),
        ("참가대상: 만 13세 이상 24세 이하",),
        ("참가대상: 만 14세 이상",),
    ],
)
def test_not_minor_only(lines):
    assert not is_minor_only(notice(*lines))


def test_preferred_and_no_limit_notes_are_ignored():
    assert not is_minor_only(notice("지원대상: 초등학생 자녀를 둔 학부모 우대", notes=["우대 사항"]))
    # '학년 무관' 같은 항목 제한 없음 줄은 대상을 넓히지 않는다(D-056)
    assert is_minor_only(notice("참가대상: 초등학생", "참가대상: 학년 무관", notes=[None, "항목 제한 없음"]))


def test_unrestricted_or_no_target_line():
    assert not is_minor_only(notice("참가대상: 초등학생", unrestricted=True))
    assert not is_minor_only(notice("초등학생", "5세~13세"))
    assert not is_minor_only({"eligibility": {"conditions": [], "unresolved_conditions": []}})


def test_conditions_evidence_is_read():
    n = notice()
    n["eligibility"]["conditions"] = [{"field": "enrollment_status", "operator": "in", "value": ["enrolled"], "evidence": "참가대상: 초등학생, 중학생"}]
    assert is_minor_only(n)
