"""게시된 교외 공고의 상세를 다시 읽어 poster_url만 채운다 (D-069). 분석기를 쓰지 않고 이미지 파일도 받지 않는다.

로컬 사본(이 모드만 시험용):
  uv run python -m backend.collectors.common.backfill_posters --in data/local/notices.json --out <새 파일> --limit 2
Firestore 갱신(팀장 지시 뒤에만): 위 명령에 --firestore-project <프로젝트> 를 더한다. --out은 로컬 사본을 함께 남길 때만 쓴다.

- 출처 스위치(backend/sources.py SourceConfig.poster)가 False인 출처는 건너뛴다. --clear-disabled를 주면 그 출처 공고의 기존 poster_url은
  요청 없이 지운다(스위치를 끈 뒤 이미 게시된 포스터를 내릴 때).
- 요청은 PoliteClient로 보낸다: robots.txt 준수, 같은 사이트 3초 간격, 429·403이면 그 사이트는 멈춘다.
- 상세를 읽는 데 실패한 공고는 기존 값을 그대로 둔다. 읽었는데 포스터가 없으면 기존 poster_url을 지운다.
- 배치의 로컬 기록도 같이 고쳐야 다음 배치가 공고를 다시 게시할 때 포스터가 지워지지 않는다(11/30 18시 배치에서 확인).
  정기 배치 자료에 쓸 때는 --store-dir <data/local/pipeline> --in-place 를 함께 준다(원문 기록 source_fields.poster_url과
  notices.json을 고침, notices.json은 .bak으로 먼저 복사). 배치가 돌지 않는 시간에만 실행한다.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from backend.sources import source_config

from .external import og_poster
from .http_polite import PoliteClient, RunLimits, Stop
from .store import JsonFileStore


def poster_patterns() -> dict:
    """출처 ID → 허용 포스터 주소 모양. 어댑터가 정의한 것을 그대로 쓴다."""
    from backend.collectors.allcon_contest.adapter import POSTER_ALLOW as allcon
    from backend.collectors.contestkorea.adapter import POSTER_ALLOW as contestkorea
    from backend.collectors.linkareer.adapter import POSTER_ALLOW as linkareer
    from backend.collectors.thinkgood_contest.adapter import POSTER_ALLOW as thinkgood
    from backend.collectors.wevity.adapter import POSTER_ALLOW as wevity

    return {
        "wevity_contest": wevity,
        "wevity_activity": wevity,
        "contestkorea_contest": contestkorea,
        "linkareer_contest": linkareer,
        "linkareer_activity": linkareer,
        "thinkgood_contest": thinkgood,
        "allcon_contest": allcon,
    }


def refresh(notices: dict, *, client, limit: int | None = None, sources: set[str] | None = None,
            clear_disabled: bool = False, db=None, store=None, log=print) -> dict:
    """notices(키 → Notice dict)를 제자리에서 고친다. limit은 출처별 확인 상한.

    store(파이프라인 저장소)를 주면 원문 기록의 source_fields.poster_url도 맞춘다. 게시본(Firestore)에 없는 공고도 맞춘다.
    """
    patterns = poster_patterns()
    per_source: dict[str, int] = {}
    report = {"checked": 0, "found": 0, "updated": 0, "failed": 0, "skipped_disabled": 0, "cleared": 0,
              "records_updated": 0, "stopped": []}
    stopped_sites: set[str] = set()
    for key, notice in notices.items():
        sid = notice.get("source_id")
        if sid not in patterns or notice.get("publication_status") != "published":
            continue
        if sources and sid not in sources:
            continue
        if not source_config(sid).poster:
            report["skipped_disabled"] += 1
            if clear_disabled:
                report["records_updated"] += _sync_record(store, key, None)
                if notice.get("poster_url") and _write(notice, None, db):
                    report["cleared"] += 1
            continue
        url = notice.get("source_url") or ""
        if not url.startswith("https://") or (limit is not None and per_source.get(sid, 0) >= limit):
            continue
        site = url.split("/")[2]
        if site in stopped_sites:
            continue
        per_source[sid] = per_source.get(sid, 0) + 1
        report["checked"] += 1
        try:
            poster = og_poster(client.fetch(url, "detail"), patterns[sid])
            if poster:
                report["found"] += 1
            report["records_updated"] += _sync_record(store, key, poster)
            if notice.get("poster_url") != poster and _write(notice, poster, db):
                report["updated"] += 1
        except Stop as stop:
            report["stopped"].append(stop.reason)
            stopped_sites.add(site)
            if stop.scope == "run":
                break
        except Exception as error:  # 한 공고의 실패가 나머지를 막지 않는다
            log(f"{key}: {type(error).__name__}")
            report["failed"] += 1
    report["per_source"] = per_source
    return report


def _sync_record(store, key: str, poster: str | None) -> int:
    """원문 기록의 포스터 주소를 맞추고 바뀌었으면 1. 원문 해시에서 빠지는 필드라 공고 버전은 그대로다.
    JsonFileStore면 메모리에서만 고치고 파일은 [_save_store]로 한 번에 쓴다."""
    record = store.get(key) if store is not None else None
    if record is None:
        return 0
    fields = record.raw.setdefault("source_fields", {})
    if fields.get("poster_url") == poster:
        return 0
    if poster:
        fields["poster_url"] = poster
    else:
        fields.pop("poster_url", None)
    return 1


def _save_store(store) -> None:
    """JsonFileStore.put은 전체 기록을 다시 쓴다. 고친 기록 아무거나 하나를 넣어 한 번만 쓴다."""
    if isinstance(store, JsonFileStore) and store.records:
        store.put(next(iter(store.records.values())))


def _write(notice: dict, poster: str | None, db) -> bool:
    """로컬 dict를 고치고(Firestore가 있으면 같은 필드를 갱신) 바뀌었는지 돌려준다. 읽는 사이 게시본이 바뀌었으면 건드리지 않는다."""
    if db is not None:
        from google.cloud import firestore

        ref = db.collection("notices").document(notice["notice_id"])
        snap = ref.get()
        current = snap.to_dict() or {}
        if current.get("source_url") != notice.get("source_url") or current.get("publication_status") != "published":
            return False
        if current.get("poster_url") != poster:
            ref.update({"poster_url": poster or firestore.DELETE_FIELD}, option=db.write_option(last_update_time=snap.update_time))
    if poster:
        notice["poster_url"] = poster
    else:
        notice.pop("poster_url", None)
    return True


def main(argv: list[str] | None = None) -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--in", dest="src", type=Path, required=True, help="배치 notices.json")
    ap.add_argument("--out", type=Path, help="새 로컬 사본 경로(이미 있으면 거부). Firestore 없이 쓰면 필수")
    ap.add_argument("--firestore-project", help="명시한 경우에만 같은 포스터 필드를 공개본에 반영")
    ap.add_argument("--limit", type=int, help="출처별 확인 상한(시험용)")
    ap.add_argument("--source", action="append", help="이 출처만(여러 번 가능)")
    ap.add_argument("--clear-disabled", action="store_true", help="스위치가 꺼진 출처 공고의 poster_url을 요청 없이 지움")
    ap.add_argument("--state-path", type=Path, default=Path("data/local/external_site_stops.json"))
    ap.add_argument("--store-dir", type=Path, help="배치 파이프라인 저장소(data/local/pipeline). 원문 기록의 포스터 주소도 맞춘다")
    ap.add_argument("--in-place", action="store_true", help="--in 파일을 직접 고친다(.bak으로 먼저 복사). 배치 자료를 맞출 때")
    args = ap.parse_args(argv)
    if not args.out and not args.firestore_project and not args.in_place:
        ap.error("--out(로컬 사본), --in-place 또는 --firestore-project가 필요합니다")
    if args.out and args.in_place:
        ap.error("--out과 --in-place는 함께 쓰지 않습니다")
    if args.out and (args.src.resolve() == args.out.resolve() or args.out.exists()):
        ap.error("새 출력 경로를 지정하십시오")
    if args.store_dir and not (args.store_dir / "records.json").exists():
        ap.error("--store-dir에 records.json이 없습니다")
    db = None
    if args.firestore_project:
        from firebase_admin import firestore

        from backend.firebase_store import init_app

        db = firestore.client(init_app(args.firestore_project))
    notices = json.loads(args.src.read_text(encoding="utf-8"))
    client = PoliteClient(limits=RunLimits(details_per_site=3000, total_requests=3000, seconds=2 * 3600), state_path=args.state_path)
    store = JsonFileStore(args.store_dir) if args.store_dir else None
    report = refresh(notices, client=client, limit=args.limit, sources=set(args.source) if args.source else None,
                     clear_disabled=args.clear_disabled, db=db, store=store)
    if store is not None and report["records_updated"]:
        _save_store(store)
    if args.in_place:
        backup = args.src.with_suffix(args.src.suffix + ".bak")
        backup.write_bytes(args.src.read_bytes())
        tmp = args.src.with_suffix(".tmp")
        tmp.write_text(json.dumps(notices, ensure_ascii=False, indent=1), encoding="utf-8")
        tmp.replace(args.src)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        with args.out.open("x", encoding="utf-8") as f:
            json.dump(notices, f, ensure_ascii=False, indent=1)
    print(json.dumps(report, ensure_ascii=False))
    if report["failed"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
