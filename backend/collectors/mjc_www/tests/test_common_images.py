"""공통 안내 그림을 포스터에서 빼는 규칙 (D-081). 그림 바이트는 합성값만 쓴다."""
import hashlib
import io
import json

import pytest

from backend.collectors.mjc_www import BOARDS, collect
from backend.collectors.mjc_www.backfill_posters import refresh
from backend.collectors.mjc_www.common_images import COMMON_IMAGES, common_images, image_digest, pick_poster
from backend.collectors.mjc_www.common_images_preview import preview
from backend.collectors.mjc_www.tests.test_adapter import LIST, VIEW, fake_fetch

JOB = BOARDS["mjc_www_job"]
COMMON = COMMON_IMAGES[0]
BASE = "https://mjcms.mjc.ac.kr/crosseditor/binary/images/000284/"


def view_with(*names: str) -> str:
    images = "".join(f'<img src="{BASE}{n}">' for n in names)
    return f'<div id="divMemo"><p>본문</p>{images}</div>'


def fake_digest(common: set[str], failing: set[str] = frozenset()):
    calls = []

    def digest(url, sizes):
        calls.append(url)
        assert COMMON.size in sizes
        if url.rsplit("/", 1)[-1] in failing:
            raise TimeoutError
        return COMMON.sha256 if url.rsplit("/", 1)[-1] in common else None

    return digest, calls


def collect_poster(html: str, digest, board=JOB):
    fetch, _ = fake_fetch({"list.do": LIST, "view.do": html})
    raws, errors = collect(board, fetch=fetch, max_items=1, delay=0, digest=digest)
    assert not errors
    return raws[0]["source_fields"].get("poster_url")


def test_registered_image_is_job_board_only_and_human_checked():
    assert [c.source_id for c in COMMON_IMAGES] == ["mjc_www_job"]
    assert all(len(c.sha256) == 64 and c.confirmed and len(c.examples) >= 3 for c in COMMON_IMAGES)
    assert common_images("mjc_www_notice") == ()


def test_common_first_image_is_skipped_for_next_allowed_image():
    digest, calls = fake_digest({"common.jpg"})
    html = view_with("common.jpg", "bad.bmp", "real.jpg", "third.png")
    assert collect_poster(html, digest) == BASE + "real.jpg"
    assert calls == [BASE + "common.jpg", BASE + "real.jpg"]  # 허용되지 않은 그림은 받지 않음


def test_common_second_image_keeps_first():
    digest, calls = fake_digest({"common.jpg"})
    assert collect_poster(view_with("real.jpg", "common.jpg"), digest) == BASE + "real.jpg"
    assert calls == [BASE + "real.jpg"]


def test_unlisted_image_is_kept():
    digest, _ = fake_digest(set())
    assert collect_poster(view_with("poster.png"), digest) == BASE + "poster.png"


def test_only_common_image_leaves_no_poster():
    digest, _ = fake_digest({"common.jpg"})
    assert collect_poster(view_with("common.jpg"), digest) is None


def test_digest_failure_keeps_image():
    digest, _ = fake_digest({"common.jpg"}, failing={"slow.jpg"})
    assert collect_poster(view_with("slow.jpg", "real.jpg"), digest) == BASE + "slow.jpg"
    assert collect_poster(view_with("common.jpg", "slow.jpg"), digest) == BASE + "slow.jpg"


def test_boards_without_common_images_do_not_download():
    digest, calls = fake_digest({"common.jpg"})
    assert collect_poster(view_with("common.jpg", "real.jpg"), digest, board=BOARDS["mjc_www_notice"]) == BASE + "common.jpg"
    assert calls == []


def test_pick_poster_without_candidates():
    digest, calls = fake_digest(set())
    assert pick_poster("mjc_www_job", [], digest) is None
    assert pick_poster("mjc_www_notice", [], digest) is None
    assert calls == []


class _Resp:
    def __init__(self, data: bytes, length: str | None, status=200, extra=None):
        self.status = status
        self.headers = {**({} if length is None else {"Content-Length": length}), **(extra or {})}
        self._data = io.BytesIO(data)
        self.read_bytes = 0

    def read(self, n=-1):
        chunk = self._data.read(n)
        self.read_bytes += len(chunk)
        return chunk

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


def _opener(resp):
    def opener(req, timeout):
        assert timeout and req.get_header("User-agent") == "UA"
        return resp
    return opener


def _digest(resp, sizes=frozenset({4}), **kw):
    return image_digest("https://x/a.jpg", sizes, user_agent="UA", opener=_opener(resp), **kw)


def test_image_digest_checks_size_before_reading():
    other = _Resp(b"x" * 10, "10")
    assert _digest(other) is None and other.read_bytes == 0
    assert _digest(_Resp(b"abcd", "4")) == hashlib.sha256(b"abcd").hexdigest()
    assert _digest(_Resp(b"abcd", "4")) == hashlib.sha256(b"abcd").hexdigest()


@pytest.mark.parametrize("resp", [
    _Resp(b"abcd", None),  # Content-Length 없음
    _Resp(b"abcd", "4", extra={"Transfer-Encoding": "chunked"}),  # 청크 전송
    _Resp(b"abcd", "four"),
])
def test_response_without_content_length_is_failure_before_reading(resp):
    with pytest.raises(ValueError):
        _digest(resp)
    assert resp.read_bytes == 0


@pytest.mark.parametrize("resp", [
    _Resp(b"abcd", "4", status=206, extra={"Content-Range": "bytes 0-3/5"}),  # 부분 응답
    _Resp(b"abcd", "4", extra={"Content-Range": "bytes 0-3/5"}),
    _Resp(b"abcd", "5"),  # 잘린 응답: 받은 길이 ≠ Content-Length
])
def test_partial_or_truncated_response_is_failure_not_match(resp):
    with pytest.raises(Exception):
        _digest(resp, sizes=frozenset({4, 5}))


def test_digest_has_overall_deadline():
    ticks = iter([0.0, 11.0])
    with pytest.raises(TimeoutError):
        _digest(_Resp(b"abcd", "4"), clock=lambda: next(ticks))


def test_redirects_are_not_followed():
    from backend.collectors.mjc_www.common_images import _NoRedirect
    assert _NoRedirect().redirect_request(None, None, 302, "Found", {}, "https://other.invalid/x.jpg") is None


def test_partial_response_keeps_poster():
    def digest(url, sizes):
        return _digest(_Resp(b"abcd", "4", status=206), sizes=frozenset({4}))
    assert pick_poster("mjc_www_job", [BASE + "common.jpg"], digest) == BASE + "common.jpg"


def _published(number: str, poster: str, source=JOB.source_id) -> tuple[str, dict]:
    return f"{source}:{number}", {"source_id": source, "notice_id": f"n_{number}", "title": "t",
                                  "publication_status": "published", "poster_url": poster}


def test_preview_lists_changes_and_writes_nothing():
    notices = dict([
        _published("BD1", BASE + "common.jpg"),
        _published("BD2", BASE + "real.jpg"),
        _published("BD3", BASE + "common.jpg", source="mjc_www_notice"),
        _published("BD4", BASE + "common2.jpg"),
    ])
    before = json.dumps(notices, sort_keys=True)
    digest, _ = fake_digest({"common.jpg", "common2.jpg"})
    pages = {"data_idx=BD1": view_with("common.jpg", "real1.jpg"), "data_idx=BD4": view_with("common2.jpg")}
    fetch, calls = fake_fetch(pages)
    changes, counts = preview(notices, fetch=fetch, digest=digest, delay=0)
    assert [(c["key"], c["new_poster_url"]) for c in changes] == [("mjc_www_job:BD1", BASE + "real1.jpg"),
                                                                  ("mjc_www_job:BD4", None)]
    assert counts == {"checked": 3, "common": 2, "failed": 0}
    assert len(calls) == 2 and json.dumps(notices, sort_keys=True) == before


def test_preview_failure_is_counted_not_changed():
    notices = dict([_published("BD1", BASE + "common.jpg")])
    digest, _ = fake_digest({"common.jpg"})
    fetch, _ = fake_fetch({})
    changes, counts = preview(notices, fetch=fetch, digest=digest, delay=0)
    assert changes == [] and counts == {"checked": 1, "common": 1, "failed": 1}


def test_backfill_skips_common_image():
    notices = dict([_published("BD1", "old")])
    digest, _ = fake_digest({"common.jpg"})
    fetch, _ = fake_fetch({"view.do": view_with("common.jpg", "real.jpg")})
    assert refresh(notices, fetch=fetch, delay=0, digest=digest) == {"checked": 1, "updated": 1, "failed": 0}
    assert notices["mjc_www_job:BD1"]["poster_url"] == BASE + "real.jpg"


@pytest.mark.parametrize("names", [("a.jpg", "a.jpg", "b.jpg")])
def test_parser_keeps_candidates_in_order_without_repeats(names):
    from backend.collectors.mjc_www import parse_detail
    detail = parse_detail(view_with(*names), "https://www.mjc.ac.kr/bbs/data/view.do")
    assert detail.poster_candidates == [BASE + "a.jpg", BASE + "b.jpg"]
    assert detail.poster_url == BASE + "a.jpg"
    assert parse_detail(VIEW).poster_candidates == []


def test_preview_counts_second_check_failure_and_skips_unchanged():
    notices = dict([_published("BD1", BASE + "common.jpg")])
    seen = []

    def digest(url, sizes):
        seen.append(url)
        if len(seen) > 1:
            raise TimeoutError
        return COMMON.sha256
    fetch, _ = fake_fetch({"data_idx=BD1": view_with("common.jpg", "real.jpg")})
    changes, counts = preview(notices, fetch=fetch, digest=digest, delay=0)
    assert changes == [] and counts == {"checked": 1, "common": 1, "failed": 1}


def test_preview_skips_poster_outside_school_editor():
    notices = dict([_published("BD1", "https://other.invalid/crosseditor/binary/images/a.jpg"),
                    _published("BD2", "http://mjcms.mjc.ac.kr/crosseditor/binary/images/a.jpg")])
    digest, calls = fake_digest({"a.jpg"})
    fetch, _ = fake_fetch({})
    assert preview(notices, fetch=fetch, digest=digest, delay=0) == ([], {"checked": 0, "common": 0, "failed": 0})
    assert calls == []


def test_backfill_keeps_existing_poster_when_check_fails():
    notices = dict([_published("BD1", BASE + "real.jpg")])
    digest, _ = fake_digest({"common.jpg"}, failing={"common.jpg"})
    fetch, _ = fake_fetch({"view.do": view_with("common.jpg", "real.jpg")})
    assert refresh(notices, fetch=fetch, delay=0, digest=digest) == {"checked": 1, "updated": 0, "failed": 1}
    assert notices["mjc_www_job:BD1"]["poster_url"] == BASE + "real.jpg"


def test_deadline_checked_after_last_read():
    resp = _Resp(b"abcd", "4")
    ticks = iter([0.0, 1.0, 1.0, 11.0])  # 시작·헤더 뒤·읽기 전은 마감 안, 마지막 읽기 뒤만 넘김
    with pytest.raises(TimeoutError):
        _digest(resp, clock=lambda: next(ticks))
    assert resp.read_bytes == 4


def test_empty_content_range_is_failure():
    with pytest.raises(ValueError):
        _digest(_Resp(b"abcd", "4", extra={"Content-Range": ""}))


def test_late_headers_with_other_size_is_failure_and_backfill_keeps_poster():
    def slow_digest(url, sizes):
        ticks = iter([0.0, 11.0])
        return _digest(_Resp(b"x" * 10, "10"), sizes=sizes, clock=lambda: next(ticks))
    with pytest.raises(TimeoutError):
        slow_digest(BASE + "first.jpg", frozenset({4}))
    notices = dict([_published("BD1", BASE + "real.jpg")])
    fetch, _ = fake_fetch({"view.do": view_with("first.jpg", "real.jpg")})
    assert refresh(notices, fetch=fetch, delay=0, digest=slow_digest) == {"checked": 1, "updated": 0, "failed": 1}
    assert notices["mjc_www_job:BD1"]["poster_url"] == BASE + "real.jpg"


class _Trickle(_Resp):
    """한 번에 1바이트씩, 받을 때마다 1초가 지나는 응답."""

    def __init__(self, data, length, now):
        super().__init__(data, length)
        self.now = now
        self.read1_calls = 0

    def read(self, n=-1):
        raise AssertionError("조금씩 오는 응답에는 read1을 써야 함")

    def read1(self, n=-1):
        self.read1_calls += 1
        self.now[0] += 1.0
        return super().read(min(n, 1))


def test_trickling_response_hits_deadline_between_small_reads():
    now = [0.0]
    resp = _Trickle(b"x" * 156726, "156726", now)
    with pytest.raises(TimeoutError):
        _digest(resp, sizes=frozenset({156726}), clock=lambda: now[0])
    assert resp.read1_calls == 10  # 10초 마감: 바이트 하나 받을 때마다 검사


def test_trickling_real_server_stops_near_deadline():
    import socket
    import threading
    import time

    from backend.collectors.mjc_www.common_images import _OPENER

    server = socket.socket()
    server.bind(("127.0.0.1", 0))
    server.listen(1)
    stop = threading.Event()

    def serve():
        conn, _ = server.accept()
        with conn:
            conn.recv(4096)
            conn.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 156726\r\nContent-Type: image/jpeg\r\n\r\n")
            while not stop.is_set():  # 소켓 시간 제한(0.5초)보다 짧은 간격으로 1바이트씩
                try:
                    conn.sendall(b"x")
                except OSError:
                    return
                time.sleep(0.05)

    thread = threading.Thread(target=serve, daemon=True)
    thread.start()
    started = time.monotonic()
    try:
        with pytest.raises(TimeoutError):
            image_digest(f"http://127.0.0.1:{server.getsockname()[1]}/a.jpg", frozenset({156726}),
                         user_agent="UA", opener=_OPENER.open, timeout=0.5)
        assert time.monotonic() - started < 2.0
    finally:
        stop.set()
        server.close()
        thread.join(2)


def test_chunked_real_server_fails_without_waiting_for_chunk_line():
    import socket
    import threading
    import time

    from backend.collectors.mjc_www.common_images import _OPENER

    server = socket.socket()
    server.bind(("127.0.0.1", 0))
    server.listen(1)
    stop = threading.Event()

    def serve():
        conn, _ = server.accept()
        with conn:
            conn.recv(4096)
            conn.sendall(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: image/jpeg\r\n\r\n")
            while not stop.is_set():  # 청크 크기 줄을 1바이트씩 끝없이
                try:
                    conn.sendall(b"0")
                except OSError:
                    return
                time.sleep(0.05)

    thread = threading.Thread(target=serve, daemon=True)
    thread.start()
    started = time.monotonic()
    try:
        with pytest.raises(ValueError):
            image_digest(f"http://127.0.0.1:{server.getsockname()[1]}/a.jpg", frozenset({156726}),
                         user_agent="UA", opener=_OPENER.open, timeout=0.5)
        assert time.monotonic() - started < 2.0
    finally:
        stop.set()
        server.close()
        thread.join(2)
