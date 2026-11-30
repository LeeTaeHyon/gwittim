"""이름이 아닌 호칭 목록이 파서(NOT_NAMES)와 기기(kakao_filter.dart _notNames)에서 같은지 (D-068).

넘기기는 기기에서 가리고 서버가 같은 규칙으로 한 번 더 가린다. 한쪽에만 호칭을 더하면 두 곳 결과가 달라진다.
"""
import re
from pathlib import Path

from backend.collectors.mjc_kakao.parser import NOT_NAMES

DART = Path(__file__).resolve().parents[4] / "apps/mobile/lib/classifier/kakao_filter.dart"


def dart_not_names() -> set[str]:
    src = DART.read_text(encoding="utf-8")
    block = re.search(r"const Set<String> _notNames = \{(.*?)\n\};", src, re.S)
    assert block, "kakao_filter.dart에서 _notNames를 못 찾음"
    body = "\n".join(l.split("//", 1)[0] for l in block.group(1).splitlines())
    return set(re.findall(r"'([^']+)'", body))


def test_not_names_same_on_device_and_parser():
    dart = dart_not_names()
    assert len(dart) >= 40
    assert dart == NOT_NAMES, {"기기에만": sorted(dart - NOT_NAMES), "파서에만": sorted(NOT_NAMES - dart)}
