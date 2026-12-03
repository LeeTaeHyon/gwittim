"""게시판이 글마다 새 주소로 다시 올리는 공통 안내 그림. 포스터 자리에서 뺀다 (D-0xx).

학교 편집기는 같은 그림도 글마다 새 파일 이름으로 올려 주소로는 거를 수 없고, alt도 비어 있는 글이 있다
(2026-12-03 채용공지 10건 중 3건). 그래서 그림 바이트의 크기와 SHA-256으로 판별한다.

목록에는 같은 출처의 서로 다른 공고 3건 이상에 같은 바이트로 쓰였고, 사람이 그림을 보고 공고 내용이
아님을 확인한 것만 넣는다. 자동으로 넣지 않는다.
"""
from __future__ import annotations

import hashlib
import time
import urllib.request
from collections.abc import Callable, Sequence
from dataclasses import dataclass

IMAGE_TIMEOUT = 10.0  # 초. 연결부터 다 받을 때까지. 소켓 읽기 한 번마다 남은 시간만 기다린다. 넘기면 판별 실패
_CHUNK = 8 * 1024


@dataclass(frozen=True)
class CommonImage:
    source_id: str
    size: int  # 바이트. 크기가 다르면 본문을 받지 않는다
    sha256: str
    description: str
    confirmed: str  # 사람이 확인한 날짜
    examples: tuple[str, ...]  # 확인한 공고 notice_id


COMMON_IMAGES: tuple[CommonImage, ...] = (
    CommonImage(
        source_id="mjc_www_job",
        size=156726,
        sha256="eca19d29195ab76884d9bab07e9f9654f4ae11c86e7c732505393ffef367f4d9",
        description="채용공지 공통 '[필독 공지사항] 접수 전 유의사항'(자기소개서 첨삭 안내). 공고별 내용 없음",
        confirmed="2026-12-03",
        examples=("n_80ceb98423f435c0716e", "n_632f8c97bb7fc9a81b12", "n_fedd08b415dd78132b9c"),
    ),
)


def common_images(source_id: str) -> tuple[CommonImage, ...]:
    return tuple(c for c in COMMON_IMAGES if c.source_id == source_id)


Digest = Callable[[str, frozenset[int]], "str | None"]


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None  # 다른 주소로 따라가지 않는다. 3xx는 HTTPError → 판별 실패(숨기지 않음)


_OPENER = urllib.request.build_opener(_NoRedirect)


def _limit_socket_wait(resp, seconds: float) -> None:
    """다음 소켓 읽기 한 번의 대기 시간을 남은 시간으로 줄인다. 소켓을 못 찾으면(시험용 응답 등) 그대로 둔다."""
    sock = getattr(getattr(getattr(resp, "fp", None), "raw", None), "_sock", None)
    if sock is not None:
        sock.settimeout(max(seconds, 0.001))


def image_digest(url: str, sizes: frozenset[int], *, user_agent: str,
                 opener=_OPENER.open, timeout: float = IMAGE_TIMEOUT, clock=time.monotonic) -> str | None:
    """그림의 SHA-256. 크기가 sizes에 없으면 본문을 끝까지 받지 않고 None(공통 그림 아님).

    200 전체 응답이 아니거나(부분 응답 등), Content-Length가 없거나(청크 전송 포함), 받은 길이가 Content-Length와
    다르거나, timeout초를 넘기면 예외(판별 실패 → 숨기지 않음). 학교 그림 서버는 Content-Length를 보낸다(2026-12-03 확인).
    청크 전송은 크기 줄을 읽는 동안 마감 검사가 밀릴 수 있어 읽기 전에 실패로 처리한다.
    """
    deadline = clock() + timeout
    req = urllib.request.Request(url, headers={"User-Agent": user_agent})
    with opener(req, timeout=timeout) as resp:
        if clock() > deadline:
            raise TimeoutError("그림 받기 시간 초과")
        status = getattr(resp, "status", None)
        if status != 200 or "Content-Range" in resp.headers:
            raise ValueError(f"전체 응답 아님: {status}")
        length = resp.headers.get("Content-Length")
        if "Transfer-Encoding" in resp.headers or length is None or not length.strip().isdigit():
            raise ValueError("Content-Length 없는 응답")
        expected = int(length)
        if expected not in sizes:
            return None
        limit = expected
        read = getattr(resp, "read1", resp.read)  # read1: 소켓에서 한 번 받으면 돌아옴(조금씩 오는 응답에서도 마감 검사)
        data = b""
        while len(data) < limit:
            remaining = deadline - clock()
            if remaining <= 0:
                raise TimeoutError("그림 받기 시간 초과")
            _limit_socket_wait(resp, remaining)
            chunk = read(min(_CHUNK, limit - len(data)))
            if not chunk:
                break
            data += chunk
        if clock() > deadline:
            raise TimeoutError("그림 받기 시간 초과")
    if len(data) != expected:
        raise ValueError("받은 길이가 Content-Length와 다름")
    if len(data) not in sizes:
        return None
    return hashlib.sha256(data).hexdigest()


def pick_poster(source_id: str, candidates: Sequence[str], digest: Digest, *, strict: bool = False) -> str | None:
    """허용된 편집기 그림 중 공통 그림이 아닌 첫 장.

    판별에 실패한 그림은 숨기지 않고 그대로 포스터로 둔다(수집기). strict면 실패를 예외로 올려
    기존 값을 지키게 한다(backfill: 이미 고친 포스터를 실패 한 번으로 공통 그림으로 되돌리지 않음).
    """
    known = common_images(source_id)
    if not known:
        return candidates[0] if candidates else None
    sizes = frozenset(c.size for c in known)
    hashes = {c.sha256 for c in known}
    for url in candidates:
        try:
            value = digest(url, sizes)
        except Exception:
            if strict:
                raise
            return url
        if value not in hashes:
            return url
    return None
