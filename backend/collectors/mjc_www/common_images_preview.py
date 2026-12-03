"""게시된 명지 공고 중 포스터가 공통 안내 그림인 공고와 바뀔 포스터를 출력만 한다. 아무 파일·DB에도 쓰지 않는다.

    python -m backend.collectors.mjc_www.common_images_preview data/local/notices.json

공통 그림이 등록된 게시판(common_images)의 게시 공고만 본다. 지금 포스터 그림을 받아 판별하고, 공통 그림이면
원문 상세를 다시 읽어 수집기와 같은 규칙으로 고른 새 포스터를 보여 준다. 실제 반영은 팀장 확인 뒤 따로 한다.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import time
from pathlib import Path

from .adapter import BOARDS, USER_AGENT, http_fetch, view_url
from .common_images import common_images, image_digest, pick_poster
from .parser import parse_detail, poster_url


def preview(notices: dict, *, fetch=http_fetch, digest=None, delay: float = 1.0):
    """(바뀔 공고 목록, 집계). 판별·상세 읽기에 실패한 공고는 바꾸지 않는 쪽으로 센다."""
    if digest is None:
        def digest(url, sizes):
            return image_digest(url, sizes, user_agent=USER_AGENT)
    changes = []
    counts = {"checked": 0, "common": 0, "failed": 0}
    requests = 0

    def wait():
        nonlocal requests
        if requests and delay:
            time.sleep(delay)
        requests += 1

    for key, notice in notices.items():
        board = BOARDS.get(notice.get("source_id"))
        known = common_images(notice.get("source_id"))
        poster = notice.get("poster_url")
        if not (board and board.active and known and poster and notice.get("publication_status") == "published"):
            continue
        source, _, number = key.partition(":")
        if source != board.source_id or not re.fullmatch(r"BD[0-9]+", number):
            continue
        url = view_url(board, board.bbs_mst_idx, number)
        if poster_url(poster, url) != poster:
            continue  # 학교 편집기 그림 주소가 아니면 받지 않는다
        counts["checked"] += 1
        try:
            wait()
            if digest(poster, frozenset(c.size for c in known)) not in {c.sha256 for c in known}:
                continue
            counts["common"] += 1
            wait()
            candidates = parse_detail(fetch(url), url).poster_candidates

            def throttled(u, sizes):
                wait()
                return digest(u, sizes)

            new = pick_poster(board.source_id, candidates, throttled, strict=True)  # 판별 실패는 실패로 셈
        except Exception as error:
            print(f"{key}: {type(error).__name__}", file=sys.stderr)
            counts["failed"] += 1
            continue
        if new == poster:
            continue
        changes.append({"key": key, "notice_id": notice.get("notice_id"), "title": notice.get("title"),
                        "poster_url": poster, "new_poster_url": new})
    return changes, counts


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("input", type=Path, help="배치 notices.json (읽기만 함)")
    args = parser.parse_args()
    notices = json.loads(args.input.read_text(encoding="utf-8"))
    changes, counts = preview(notices)
    for change in changes:
        print(json.dumps(change, ensure_ascii=False))
    print(json.dumps({**counts, "changes": len(changes)}))


if __name__ == "__main__":
    main()
