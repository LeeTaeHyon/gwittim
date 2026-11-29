"""교외 '응모대상 제한 없음' 공고의 읽지 못한 포스터 이미지 (docs/image-unread-spec.md §5, D-065)."""
import json
from pathlib import Path

import pytest

from backend.analysis import RuleBasedAnalyzer
from backend.analysis.llm import OllamaAnalyzer
from backend.analysis.rules import site_unrestricted
from backend.analysis.tests.test_llm import ollama  # noqa: F401  (픽스처)
from backend.recommendation import evaluate
from backend.sources import source_config

ROOT = Path(__file__).resolve().parents[3]
EXTERNAL = source_config("wevity_contest")
MJC = source_config("mjc_www_notice")
PROFILE = json.loads((ROOT / "fixtures/valid/user_profile/complete.json").read_text(encoding="utf-8"))
OPEN_BODY = "응모대상: 제한없음\n지원 자격\n누구나 무료로 신청할 수 있습니다\n접수기간: 2026-12-01 ~ 2026-12-31"


def external_raw(audience="제한없음", body=OPEN_BODY, images=1, read=0, attachments=None) -> dict:
    raw = json.loads((ROOT / "fixtures/valid/raw_notice/external_contest.json").read_text(encoding="utf-8"))
    fields = {k: v for k, v in raw["source_fields"].items() if k != "audience"}
    if audience is not None:
        fields["audience"] = audience
    fields.update(body_image_count=images, body_image_text_count=read)
    raw.update(body_text=body, source_fields=fields, attachments=attachments or [])
    return raw


def school_raw(body=OPEN_BODY, images=1) -> dict:
    raw = json.loads((ROOT / "fixtures/valid/raw_notice/mjc_board_date_only.json").read_text(encoding="utf-8"))
    raw.update(body_text=body, attachments=[])
    raw["source_fields"] = dict(raw["source_fields"], body_image_count=images)
    return raw


def elig(raw, source=EXTERNAL):
    return RuleBasedAnalyzer().analyze(raw, source)["eligibility"]


def test_external_unrestricted_site_and_body_with_unread_image_is_complete():
    e = elig(external_raw())
    assert (e["explicitly_unrestricted"], e["extraction_complete"], e["image_unread"]) == (True, True, True)
    assert evaluate(e, PROFILE)[0] == "met"


def test_site_audience_limited_stays_incomplete():
    e = elig(external_raw(audience="대학생"))
    assert (e["explicitly_unrestricted"], e["extraction_complete"], e["image_unread"]) == (True, False, True)
    assert evaluate(e, PROFILE)[0] == "needs_check"


def test_no_site_audience_stays_incomplete():
    e = elig(external_raw(audience=None, body="응모대상: 제한없음\n" + OPEN_BODY))
    assert (e["explicitly_unrestricted"], e["extraction_complete"], e["image_unread"]) == (True, False, True)


def test_attachment_keeps_incomplete():
    e = elig(external_raw(attachments=[{"file_name": "요강.hwp", "url": None, "type": "hwp"}]))
    assert (e["extraction_complete"], e["image_unread"]) == (False, True)


def test_real_unresolved_condition_keeps_incomplete():
    e = elig(external_raw(body=OPEN_BODY + "\n직전 학기 평점 3.0 이상"))
    assert (e["explicitly_unrestricted"], e["extraction_complete"]) == (False, False)
    assert e["unresolved_conditions"]


def test_school_notice_unchanged():
    e = elig(school_raw(body="누구나 신청할 수 있습니다\n신청기간: 2026.10.20 ~ 2026.11.02"), MJC)
    assert (e["extraction_complete"], e["image_unread"]) == (False, True)


def test_images_read_by_alt_text_are_not_unread():
    e = elig(external_raw(images=1, read=1))
    assert (e["extraction_complete"], e["image_unread"]) == (True, False)
    assert elig(external_raw(images=0, read=0))["image_unread"] is False


@pytest.mark.parametrize("audience", ["제한없음", "제한 없음", "누구나", "대상 제한 없음", "누구나 참여 가능"])
def test_site_unrestricted_true(audience):
    assert site_unrestricted(external_raw(audience=audience))


@pytest.mark.parametrize("audience", [None, "", "대학생", "재학생 누구나", "대학생 누구나", "학년 무관", "일반인, 대학생"])
def test_site_unrestricted_false(audience):
    assert not site_unrestricted(external_raw(audience=audience))


def test_image_unread_survives_llm_merge(ollama):  # noqa: F811
    ollama.reply = {"summary": None, "deadline": None, "conditions": [], "unresolved": []}
    fields = OllamaAnalyzer("test-model", host=ollama.url, timeout=5).analyze(external_raw(), EXTERNAL)
    e = fields["eligibility"]
    assert (e["image_unread"], e["extraction_complete"], e["explicitly_unrestricted"]) == (True, True, True)
