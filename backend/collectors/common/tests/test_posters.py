"""교외 출처 포스터 주소 수집 (D-069): og:image 추출·걸러내기·출처 스위치·기존 공고 채우기."""
import dataclasses
import json
from pathlib import Path

import pytest

from backend import sources
from backend.collectors.allcon_contest.adapter import POSTER_ALLOW as ALLCON
from backend.collectors.common import backfill_posters
from backend.collectors.common.external import clean_poster_url, og_poster, poster_fields
from backend.collectors.common.http_polite import FetchError, SiteStopped
from backend.collectors.contestkorea.adapter import POSTER_ALLOW as CONTESTKOREA
from backend.collectors.linkareer.adapter import POSTER_ALLOW as LINKAREER
from backend.collectors.thinkgood_contest import adapter as thinkgood
from backend.collectors.thinkgood_contest.adapter import POSTER_ALLOW as THINKGOOD
from backend.collectors.thinkgood_contest.parser import parse_list as thinkgood_rows
from backend.collectors.wevity import adapter as wevity
from backend.collectors.wevity.adapter import POSTER_ALLOW as WEVITY
from backend.collectors.wevity.parser import parse_list as wevity_rows


def head(*metas: str) -> str:
    return "<html><head>" + "".join(metas) + "</head><body></body></html>"


def og(url: str, extra: str = "") -> str:
    return f'<meta property="og:image" content="{url}"{extra}/>'


# 아래 주소는 2026-11-30 실제 상세 페이지의 og:image 모양을 그대로 옮긴 것
def test_wevity_og_image_with_id_attribute():
    url = "https://www.wevity.com/upload/contest/20261116224229_00017d41.jpg"
    assert og_poster(head(og(url, '  id="og_image"')), WEVITY) == url


def test_wevity_site_default_image_is_filtered():
    assert og_poster(head(og("https://www.wevity.com/images/common/logo_og.png")), WEVITY) is None


def test_contestkorea_http_is_upgraded_to_https():
    page = head(og("http://www.contestkorea.com/admincenter/files/meet/202611211435570562040.jpg"))
    assert og_poster(page, CONTESTKOREA) == "https://www.contestkorea.com/admincenter/files/meet/202611211435570562040.jpg"


def test_linkareer_attachment_kept_default_and_alt_ignored():
    page = head(
        og("https://api.linkareer.com/attachments/998689"),
        '<meta property="og:image:alt" content="https://linkareer.com/static/images/linkareer_170131.png"/>',
    )
    assert og_poster(page, LINKAREER) == "https://api.linkareer.com/attachments/998689"
    assert og_poster(head(og("https://linkareer.com/static/images/linkareer_170131.png")), LINKAREER) is None


def test_thinkgood_og_image_drops_port_and_unescapes_ampersand():
    page = head(
        og("https://www.thinkcontest.com:443/thinkgood/common/display.do?filepath=contest_poster/image/&amp;filename=d4e5d2c58f864484b3aeea78da679cc6.jpg")
    )
    assert og_poster(page, THINKGOOD) == (
        "https://www.thinkcontest.com/thinkgood/common/display.do?filepath=contest_poster/image/&filename=d4e5d2c58f864484b3aeea78da679cc6.jpg"
    )


def test_allcon_og_image():
    url = "https://www.all-con.co.kr/data/poster/2611/545358.png"
    assert og_poster(head(og(url)), ALLCON) == url


@pytest.mark.parametrize(
    "bad",
    [
        None,
        "",
        "/upload/contest/a.jpg",  # 상대 주소
        "ftp://www.wevity.com/upload/a.jpg",
        "https://www.wevity.com/upload/a b.jpg",  # 공백
        'https://www.wevity.com/upload/a".jpg',  # 따옴표
        "https://example.com/upload/a.jpg",  # 다른 호스트
        "https://www.wevity.com/upload/" + "a" * 2100,  # 2,048자 초과
    ],
)
def test_invalid_poster_urls_are_rejected(bad):
    assert clean_poster_url(bad, WEVITY) is None


def test_no_og_image_means_none():
    assert og_poster(head('<meta property="og:title" content="x"/>'), WEVITY) is None
    assert og_poster("", WEVITY) is None


def test_thinkgood_poster_from_list_item():
    item = {"contest_pk": 1, "poster_path": "contest_poster/image/", "poster_name": "81c78dbc88034168a6976cb77292c458.png"}
    assert thinkgood.poster_from_item(item) == (
        "https://www.thinkcontest.com/thinkgood/common/display.do?filepath=contest_poster/image/"
        "&filename=81c78dbc88034168a6976cb77292c458.png&filegubun=poster"
    )
    assert thinkgood.poster_from_item({"poster_path": "contest_poster/image/", "poster_name": ""}) is None
    assert thinkgood.poster_from_item({"poster_path": "other/", "poster_name": "a.png"}) is None


def test_thinkgood_build_puts_poster_in_source_fields():
    html_dir = Path(thinkgood.__file__).parent / "tests" / "html"
    row = thinkgood_rows((html_dir / "list_p1.json").read_text(encoding="utf-8"))[0]
    row.item.update(poster_path="contest_poster/image/", poster_name="abc.png")
    _, _, fields = thinkgood.build(row, "")
    assert fields["poster_url"].endswith("filename=abc.png&filegubun=poster")


def test_wevity_build_uses_og_image_and_switch_turns_it_off(monkeypatch):
    html_dir = Path(wevity.__file__).parent / "tests" / "html"
    row = wevity_rows((html_dir / "list.html").read_text(encoding="utf-8"))[0]
    view = (html_dir / "view.html").read_text(encoding="utf-8")
    url = "https://www.wevity.com/upload/contest/20261116224229_00017d41.jpg"
    page = view.replace("<html>", "<html><head>" + og(url) + "</head>", 1)
    assert wevity.build(row, page)[2]["poster_url"] == url
    assert "poster_url" not in wevity.build(row, view)[2]  # og:image 없음 → 넣지 않음(오류 아님)
    off = dict(sources.SOURCES, wevity_contest=dataclasses.replace(sources.SOURCES["wevity_contest"], poster=False))
    monkeypatch.setattr(sources, "SOURCES", off)
    assert "poster_url" not in wevity.build(row, page)[2]
    assert poster_fields("wevity_contest", url) == {}


def test_switches_cover_all_external_and_mjc_boards():
    on = {s.source_id for s in sources.SOURCES.values() if s.poster}
    assert on == {
        "mjc_www_notice", "mjc_www_scholarship", "mjc_www_job", "mjc_www_work",
        "wevity_contest", "wevity_activity", "contestkorea_contest", "allcon_contest",
        "thinkgood_contest", "linkareer_contest", "linkareer_activity",
    }


class FakeClient:
    def __init__(self, pages: dict):
        self.pages, self.calls = pages, []

    def fetch(self, url, kind="detail"):
        self.calls.append(url)
        result = self.pages[url]
        if isinstance(result, Exception):
            raise result
        return result


def notice(sid: str, n: int, **extra) -> dict:
    return {
        "notice_id": f"{sid}-{n}",
        "source_id": sid,
        "source_url": f"https://www.wevity.com/?ix={n}",
        "publication_status": "published",
        **extra,
    }


def test_backfill_fills_replaces_removes_and_keeps_on_failure():
    good = "https://www.wevity.com/upload/contest/a.jpg"
    notices = {
        "k1": notice("wevity_contest", 1),
        "k2": notice("wevity_contest", 2, poster_url="https://www.wevity.com/upload/contest/old.jpg"),
        "k3": notice("wevity_contest", 3, poster_url="https://www.wevity.com/upload/contest/keep.jpg"),
        "k4": notice("wevity_activity", 4, poster_url="https://www.wevity.com/upload/contest/gone.jpg"),
        "k5": notice("mjc_www_notice", 5),  # 명지는 이 스크립트 대상 아님
        "k6": notice("wevity_contest", 6, publication_status="closed_review_pending"),
    }
    client = FakeClient({
        "https://www.wevity.com/?ix=1": head(og(good)),
        "https://www.wevity.com/?ix=2": head(og(good)),
        "https://www.wevity.com/?ix=3": FetchError("500"),
        "https://www.wevity.com/?ix=4": head(),
    })
    report = backfill_posters.refresh(notices, client=client, log=lambda *_: None)
    assert notices["k1"]["poster_url"] == good and notices["k2"]["poster_url"] == good
    assert notices["k3"]["poster_url"].endswith("keep.jpg")  # 읽기 실패는 기존 값 보존
    assert "poster_url" not in notices["k4"]  # 읽었는데 없으면 지움
    assert len(client.calls) == 4
    assert (report["checked"], report["found"], report["updated"], report["failed"]) == (4, 2, 3, 1)


def test_backfill_limit_per_source_and_switch(monkeypatch):
    notices = {f"k{i}": notice("wevity_contest", i) for i in range(1, 5)}
    client = FakeClient({f"https://www.wevity.com/?ix={i}": head() for i in range(1, 5)})
    assert backfill_posters.refresh(notices, client=client, limit=2)["checked"] == 2
    off = dict(sources.SOURCES, wevity_contest=dataclasses.replace(sources.SOURCES["wevity_contest"], poster=False))
    monkeypatch.setattr(sources, "SOURCES", off)
    notices["k1"]["poster_url"] = "https://www.wevity.com/upload/contest/a.jpg"
    client = FakeClient({})
    report = backfill_posters.refresh(notices, client=client)
    assert client.calls == [] and report["skipped_disabled"] == 4 and "poster_url" in notices["k1"]
    report = backfill_posters.refresh(notices, client=client, clear_disabled=True)
    assert client.calls == [] and report["cleared"] == 1 and "poster_url" not in notices["k1"]


def test_backfill_stops_site_after_stop():
    notices = {f"k{i}": notice("wevity_contest", i) for i in range(1, 4)}
    client = FakeClient({"https://www.wevity.com/?ix=1": SiteStopped("www.wevity.com", "429 응답으로 오늘 멈춤")})
    report = backfill_posters.refresh(notices, client=client)
    assert len(client.calls) == 1 and report["stopped"] and report["failed"] == 0


def test_backfill_also_fixes_raw_records_and_in_place_file(tmp_path, monkeypatch):
    """11/30 18시 배치가 원문 기록에 포스터가 없어 다시 게시하면서 지웠다 → 원문 기록·notices.json도 같이 맞춘다."""
    from backend.collectors.common.store import JsonFileStore, RawRecord

    good = "https://www.wevity.com/upload/contest/a.jpg"
    store = JsonFileStore(tmp_path / "pipeline")
    for i in (1, 2):
        store.put(RawRecord(key=f"k{i}", raw={"source_fields": {}}, content_hash="h", notice_version=1,
                            first_collected_at="t", last_collected_at="t"))
    notices = {"k1": notice("wevity_contest", 1), "k2": notice("wevity_contest", 2)}
    src = tmp_path / "notices.json"
    src.write_text(json.dumps(notices, ensure_ascii=False), encoding="utf-8")
    client = FakeClient({"https://www.wevity.com/?ix=1": head(og(good)), "https://www.wevity.com/?ix=2": head()})
    monkeypatch.setattr(backfill_posters, "PoliteClient", lambda **_: client)
    backfill_posters.main(["--in", str(src), "--in-place", "--store-dir", str(tmp_path / "pipeline")])
    again = JsonFileStore(tmp_path / "pipeline")  # 파일에서 다시 읽어 확인
    assert again.get("k1").raw["source_fields"]["poster_url"] == good
    assert "poster_url" not in again.get("k2").raw["source_fields"]
    assert json.loads(src.read_text(encoding="utf-8"))["k1"]["poster_url"] == good
    assert (tmp_path / "notices.json.bak").exists()
