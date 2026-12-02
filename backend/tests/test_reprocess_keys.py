"""선별 재처리(reprocess_keys). 메모리 저장소·가짜 게시 대상·가짜 분석기만 쓴다.

옛 규칙(맨 '전자'에 전자·하드웨어 꼬리표)으로 게시된 상태를 만든 뒤, 목록의 키만 지금 규칙으로 다시 처리한다.
"""
import copy
import json
from datetime import date, datetime
from pathlib import Path

import pytest

from backend.analysis import build_notice
from backend.analysis.rules import RuleBasedAnalyzer
from backend.batch import run_external
from backend.collectors.common import InMemoryStore, content_hash, ingest
from backend.collectors.common import reprocess_keys as rk
from backend.collectors.common.external import to_raw
from backend.publish import InMemorySink, publish

ROOT = Path(__file__).resolve().parents[2]
AT = "2026-11-21T03:00:00Z"
TODAY = date(2026, 11, 21)
BODY = "응모대상: 대학생\n접수기간: 2026-11-20 ~ 2026-12-18\n"


class OldRules:
    """rule-0.17처럼 본문에 '전자'만 있어도 전자·하드웨어 꼬리표를 붙이는 분석기."""

    version = "rule-old"

    def analyze(self, raw, source):
        fields = RuleBasedAnalyzer().analyze(raw, source)
        if "전자" in raw["title"] + raw["body_text"] and "electronics_hw" not in fields["interest_tags"]:
            fields["interest_tags"] = ["electronics_hw", *fields["interest_tags"]]
        fields["summary"] = "옛 요약"
        return fields


class NewRules:
    """지금 규칙 + 요약 (LLM 보강 흉내). summary_suffix로 '다시 돌린 결과가 다름'을 만든다."""

    def __init__(self, summary_suffix=""):
        self.base = RuleBasedAnalyzer()
        self.version = self.base.version + "+fake"
        self.summary_suffix = summary_suffix
        self.calls = []

    def analyze(self, raw, source):
        self.calls.append(raw["source_notice_id"])
        fields = self.base.analyze(raw, source)
        fields["summary"] = "옛 요약" + self.summary_suffix
        return fields


class CountingSink(InMemorySink):
    def __init__(self):
        super().__init__()
        self.writes = []

    def put_public(self, notice):
        self.writes.append(("put_public", notice["notice_id"]))
        super().put_public(notice)

    def delete_public(self, notice_id):
        self.writes.append(("delete_public", notice_id))
        super().delete_public(notice_id)

    def touch_public(self, notice_id, fields):
        self.writes.append(("touch_public", notice_id))
        super().touch_public(notice_id, fields)

    def put_review(self, notice, issues):
        self.writes.append(("put_review", notice["notice_id"]))
        super().put_review(notice, issues)

    def delete_review(self, notice_id):
        self.writes.append(("delete_review", notice_id))
        super().delete_review(notice_id)


def ext(source_id, nid, title, body):
    return to_raw(source_id=source_id, notice_id=nid, url=f"https://example.invalid/{source_id}/{nid}", title=title,
                  body_text=body, source_fields={"audience": "대학생"}, collected_at=AT)


def school(nid, title, body):
    raw = {
        "schema_version": "1.0", "source_id": "mjc_www_job", "source_notice_id": nid,
        "source_url": f"https://www.mjc.ac.kr/bbs/data/view.do?menu_idx=1&data_idx={nid}", "title": title,
        "body_text": body,
        "published": {"date": "2026-11-20", "time": None, "timezone": None, "precision": "date", "evidence": "날짜 2026-11-20"},
        "collected_at": AT, "source_fields": {"posted_date": "2026-11-20"}, "attachments": [],
    }
    raw["content_hash"] = content_hash(raw)
    return raw


EMAIL = "[합성 샘플] 아트 공모전"  # 전자우편 오탐 (대상)
FIELD = "[합성 샘플] 생산직 채용"  # 지원 전공 (보존)
OTHER = "[합성 샘플] 웹소설 공모전"  # 같은 오탐이지만 목록 밖
ENDED = "[합성 샘플] 끝난 공모전"


@pytest.fixture
def world():
    store, sink, notices = InMemoryStore(), CountingSink(), {}
    run_external([ext("wevity_contest", "w1", EMAIL, BODY + "제출: 전자우편으로 제출")], source_id="wevity_contest",
                 store=store, sink=sink, notices=notices, today=TODAY, analyzer=OldRules())
    run_external([ext("linkareer_contest", "l1", OTHER, BODY + "모집 분야: 전자책, 웹소설"),
                  ext("linkareer_contest", "l2", ENDED, "응모대상: 대학생\n접수기간: 2026-11-01 ~ 2026-11-10\n전자파일 제출")],
                 source_id="linkareer_contest", store=store, sink=sink, notices=notices, today=date(2026, 11, 5),
                 analyzer=OldRules())
    for raw in (school("BD1", FIELD, "지원 자격: 전기, 전자, 기계 등 공학계열\n접수기간: 2026.11.20 ~ 2026.12.10."),
                school("BD2", "[합성 샘플] 사무 보조 채용", "제출: 전자우편\n접수기간: 2026.11.20 ~ 2026.12.10.")):
        key = ingest(raw, store).key
        notice, issues = build_notice(store.get(key), today=TODAY, analyzer=OldRules())
        notices[key] = notice
        publish(notice, issues, sink)
    # l2는 그 뒤 마감이 지나 닫혔다
    run_external([], source_id="linkareer_contest", store=store, sink=sink, notices=notices, today=TODAY, analyzer=OldRules())
    sink.writes.clear()
    return store, sink, notices


TARGETS = ["wevity_contest:w1", "mjc_www_job:BD2"]


def snapshot(store, sink, notices):
    return copy.deepcopy((store.records, sink.public, sink.review, notices))


def test_select_picks_only_live_notices_whose_tags_change(world):
    store, sink, notices = world
    assert notices["linkareer_contest:l2"]["lifecycle_status"] == "closed"
    before = snapshot(store, sink, notices)
    cands = rk.select_candidates(notices, store)
    assert sorted(c["key"] for c in cands) == ["linkareer_contest:l1", "mjc_www_job:BD2", "wevity_contest:w1"]
    w1 = next(c for c in cands if c["key"] == "wevity_contest:w1")
    assert w1["changes"] == {"interest_tags": {"before": ["electronics_hw"], "after": []}}
    assert snapshot(store, sink, notices) == before and sink.writes == []


def test_preview_changes_nothing_and_shows_before_after(world):
    store, sink, notices = world
    before = snapshot(store, sink, notices)
    keys = [*TARGETS, "linkareer_contest:l2", "mjc_kakao:x", "wevity_contest:nope"]
    doc = rk.preview(keys, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert snapshot(store, sink, notices) == before and sink.writes == []  # 원본 변경 0건
    by = {e["key"]: e for e in doc["entries"]}
    assert by["linkareer_contest:l2"] == {"key": "linkareer_contest:l2", "status": "skipped", "reason": "not_live",
                                          "title": ENDED}
    assert by["mjc_kakao:x"]["reason"] == "unsupported_source"
    assert by["wevity_contest:nope"]["reason"] == "not_in_notices"
    w1 = by["wevity_contest:w1"]
    assert w1["status"] == "planned" and w1["tag_changes"] == ["interest_tags"]
    assert w1["changes"]["interest_tags"] == {"before": ["electronics_hw"], "after": []}
    assert w1["changed_outside_tags"] == [] and w1["before"]["analysis_version"] == "rule-old"
    assert w1["writes"] == [["put_public", notices["wevity_contest:w1"]["notice_id"]],
                            ["delete_review", notices["wevity_contest:w1"]["notice_id"]]]
    assert doc["counts"] == {"planned": 2, "skipped": 3, "tag_changed": 2, "changed_outside_tags": 0}
    json.dumps(doc, ensure_ascii=False)  # 파일로 남길 수 있다


def test_apply_writes_only_listed_keys_and_matches_preview(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    untouched = {k: copy.deepcopy(v) for k, v in notices.items() if k not in TARGETS}
    public_before = copy.deepcopy(sink.public)
    analyzer = NewRules()
    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=analyzer)
    assert result["counts"] == {"applied": 2}
    target_ids = {notices[k]["notice_id"] for k in TARGETS}
    assert {nid for _, nid in sink.writes} <= target_ids  # 대상 밖 쓰기 0건
    assert sorted(analyzer.calls) == ["BD2", "w1"]  # 목록의 공고만 다시 분석
    assert {k: v for k, v in notices.items() if k not in TARGETS} == untouched
    for nid, pub in public_before.items():
        if nid not in target_ids:
            assert sink.public[nid] == pub
    for k in TARGETS:
        e = next(e for e in doc["entries"] if e["key"] == k)
        assert notices[k] == e["after"]  # 적용 결과 = 미리보기
        assert sink.public[notices[k]["notice_id"]] == e["after"]
        assert "electronics_hw" not in notices[k]["interest_tags"]
    # 정상 채용(지원 전공)과 목록 밖 오탐은 그대로
    assert "electronics_hw" in notices["mjc_www_job:BD1"]["interest_tags"]
    assert "electronics_hw" in notices["linkareer_contest:l1"]["interest_tags"]


def test_rerun_is_idempotent(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal = rk.Journal()
    rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal)
    sink.writes.clear()
    state = snapshot(store, sink, notices)
    again = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                             journal=journal)
    assert again["counts"] == {"already_applied": 2} and sink.writes == [] and snapshot(store, sink, notices) == state
    # 진행 기록 없이(다른 미리보기 기록) 다시 적용하면 '이미 적용'으로 넘기지 않고 미리보기와 달라진 것으로 보류한다
    other = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert {r["reason"] for r in other["results"]} == {"notice_changed_since_preview"} and sink.writes == []
    analyzer = NewRules()
    doc2 = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=analyzer)
    assert [e["status"] for e in doc2["entries"]] == ["unchanged", "unchanged"]
    assert analyzer.calls == [] and sink.writes == []  # 같은 분석 버전이면 다시 분석하지 않는다


def _held(result, key):
    return next(r for r in result["results"] if r["key"] == key)


def test_held_when_deadline_passed_after_preview(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    later = date(2026, 12, 15)  # w1(12/18)은 열려 있고 BD2(12/10)는 닫힘
    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=later, analyzer=NewRules())
    held = _held(result, "mjc_www_job:BD2")
    assert held["status"] == "held" and held["reason"] == "public_past_deadline"  # 닫기는 정기 배치가 한다(D-074)
    assert held["new_diff"]["lifecycle_status"] == {"before": "open", "after": "closed"}
    assert held["new_diff"]["interest_tags"]["after"] == []
    assert _held(result, "wevity_contest:w1")["status"] == "applied"
    assert {nid for _, nid in sink.writes} == {notices["wevity_contest:w1"]["notice_id"]}
    assert "electronics_hw" in notices["mjc_www_job:BD2"]["interest_tags"]  # 보류한 공고는 그대로


def test_held_when_batch_changed_notice_after_preview(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    # 미리보기 뒤 배치가 원문이 바뀐 w1을 옛 분석기로 다시 처리했다(버전 변경)
    changed = ext("wevity_contest", "w1", EMAIL, BODY + "제출: 전자우편으로 제출\n추가 안내")
    run_external([changed], source_id="wevity_contest", store=store, sink=sink, notices=notices, today=TODAY,
                 analyzer=OldRules())
    sink.writes.clear()
    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    held = _held(result, "wevity_contest:w1")
    assert held["status"] == "held" and held["reason"] == "notice_changed_since_preview"
    assert held["since_preview"]["notice_version"] == {"before": 1, "after": 2}
    assert held["new_diff"]["interest_tags"] == {"before": ["electronics_hw"], "after": []}  # 새 차이를 보여준다
    assert notices["wevity_contest:w1"]["notice_version"] == 2 and "electronics_hw" in notices["wevity_contest:w1"]["interest_tags"]
    assert notices["wevity_contest:w1"]["notice_id"] not in {nid for _, nid in sink.writes}


def test_held_when_removed_after_preview(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    store.records["mjc_www_job:BD2"].removed = True  # 삭제 확인(배치가 아직 공고를 다시 만들지 않음)
    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    held = _held(result, "mjc_www_job:BD2")
    assert held["status"] == "held" and held["reason"] == "closes_on_reanalysis"  # 삭제 반영은 배치가 한다
    assert held["new_diff"]["lifecycle_status"]["after"] == "removed"
    assert notices["mjc_www_job:BD2"]["notice_id"] not in {nid for _, nid in sink.writes}


def test_held_when_reanalysis_differs(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY,
                              analyzer=NewRules(summary_suffix=" (다르게 나옴)"))
    assert result["counts"] == {"held": 2} and sink.writes == []
    assert _held(result, "wevity_contest:w1")["vs_preview"]["summary"]["after"] == "옛 요약 (다르게 나옴)"


def test_apply_refuses_other_analyzer_version(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    with pytest.raises(rk.ReprocessError):
        rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=RuleBasedAnalyzer())


def test_key_limit(world):
    store, sink, notices = world
    keys = [f"wevity_contest:k{i}" for i in range(rk.MAX_KEYS + 1)]
    with pytest.raises(rk.ReprocessError):
        rk.preview(keys, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    doc = rk.preview(keys, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), allow_over_limit=True)
    assert doc["counts"]["skipped"] == rk.MAX_KEYS + 1
    with pytest.raises(rk.ReprocessError):
        rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    rk.check_limit(rk.MAX_KEYS, False)


def test_batch_guard_and_lock(tmp_path):
    kst = rk.KST
    rk.batch_guard(tmp_path, datetime(2026, 12, 3, 9, 30, tzinfo=kst))  # batch.log 없는 사본 폴더는 시각 제한 없음
    (tmp_path / "batch.log").write_text("=== 2026-12-03T09:00:01\n...\n", encoding="utf-8")
    for hh, mm in ((8, 50), (9, 30), (10, 29), (17, 46), (19, 0)):
        with pytest.raises(rk.ReprocessError):
            rk.batch_guard(tmp_path, datetime(2026, 12, 3, hh, mm, tzinfo=kst))
    rk.batch_guard(tmp_path, datetime(2026, 12, 3, 14, 0, tzinfo=kst))
    (tmp_path / "batch.log").write_text("=== 2026-12-03T13:00:00\n", encoding="utf-8")  # 손으로 돌린 배치
    with pytest.raises(rk.ReprocessError):
        rk.batch_guard(tmp_path, datetime(2026, 12, 3, 14, 0, tzinfo=kst))
    with rk.DataDirLock(tmp_path), pytest.raises(rk.ReprocessError), rk.DataDirLock(tmp_path):
        pass
    with rk.DataDirLock(tmp_path):  # 놓은 뒤에는 다시 얻는다 (파일은 남아도 OS 잠금이 풀림)
        pass
    assert rk.LOCK_NAME == "data.lock"
    assert 'Join-Path $DataDir "data.lock"' in (ROOT / "scripts" / "run_batch.ps1").read_text(encoding="utf-8-sig")


def test_cli_select_preview_apply_on_copy(world, tmp_path, monkeypatch, capsys):
    """명령줄: 고르기 → 미리보기(파일 바이트 그대로) → 적용 → 재적용. 게시 대상은 메모리."""
    from dataclasses import asdict

    monkeypatch.delenv("GWITTIM_FIREBASE_PROJECT_ID", raising=False)
    store, _, notices = world
    (tmp_path / "pipeline").mkdir()
    (tmp_path / "pipeline" / "records.json").write_text(
        json.dumps({k: asdict(v) for k, v in store.records.items()}, ensure_ascii=False), encoding="utf-8")
    (tmp_path / "notices.json").write_text(json.dumps(notices, ensure_ascii=False), encoding="utf-8")
    records_bytes = (tmp_path / "pipeline" / "records.json").read_bytes()

    def run(*args):
        code = rk.main(["--data-dir", str(tmp_path), *args])
        return code, json.loads(capsys.readouterr().out.strip().splitlines()[-1])

    keys = tmp_path / "keys.txt"
    code, out = run("--select", "--out", str(keys))
    assert code == 0 and out["candidates"] == 3 and "--dry-run" in out["next"]
    keys.write_text("# 오탐 2건\nwevity_contest:w1\nmjc_www_job:BD2\n\nwevity_contest:w1\n", encoding="utf-8")
    before = (tmp_path / "notices.json").read_bytes()
    code, out = run("--keys", str(keys), "--dry-run", "--no-llm", "--today", "2026-11-21", "--out", str(tmp_path / "p.json"))
    assert code == 0 and out["planned"] == 2 and "--apply" in out["apply"]
    assert (tmp_path / "notices.json").read_bytes() == before
    with pytest.raises(SystemExit):
        rk.main(["--data-dir", str(tmp_path), "--apply", str(tmp_path / "p.json"), "--today", "2026-11-21"])
    capsys.readouterr()
    monkeypatch.setattr(rk, "_now", lambda: datetime(2026, 11, 21, 14, 0, tzinfo=rk.KST))  # 적용은 오늘 날짜로만
    memory_sink = rk._sink
    monkeypatch.setattr(rk, "_sink", lambda _notices: (InMemorySink(), "firestore:other"))  # 미리보기와 다른 게시 대상: 쓰기 전에 멈춤
    code, out = run("--apply", str(tmp_path / "p.json"), "--no-llm")
    assert code == 2 and "게시 대상" in out["error"] and (tmp_path / "notices.json").read_bytes() == before
    monkeypatch.setattr(rk, "_sink", memory_sink)
    code, out = run("--apply", str(tmp_path / "p.json"), "--no-llm")
    saved = json.loads((tmp_path / "notices.json").read_text(encoding="utf-8"))
    assert code == 0 and out["applied"] == 2 and "electronics_hw" not in saved["wevity_contest:w1"]["interest_tags"]
    assert "electronics_hw" in saved["linkareer_contest:l1"]["interest_tags"]
    code, out = run("--apply", str(tmp_path / "p.json"), "--no-llm")
    assert out["already_applied"] == 2 and json.loads((tmp_path / "notices.json").read_text(encoding="utf-8")) == saved
    assert (tmp_path / "pipeline" / "records.json").read_bytes() == records_bytes  # 원문 기록은 그대로
    journal = json.loads(Path(out["result_file"]).read_text(encoding="utf-8"))["journal_file"]
    assert {e["state"] for e in json.loads(Path(journal).read_text(encoding="utf-8"))["entries"].values()} == {"done"}


def test_cli_refuses_outputs_over_originals(world, tmp_path, monkeypatch, capsys):
    """결과 파일이 원본·입력과 겹치면 쓰기 전에 멈춘다 (원본 바이트 그대로)."""
    from dataclasses import asdict

    monkeypatch.delenv("GWITTIM_FIREBASE_PROJECT_ID", raising=False)
    store, _, notices = world
    (tmp_path / "pipeline").mkdir()
    (tmp_path / "pipeline" / "records.json").write_text(
        json.dumps({k: asdict(v) for k, v in store.records.items()}, ensure_ascii=False), encoding="utf-8")
    (tmp_path / "notices.json").write_text(json.dumps(notices, ensure_ascii=False), encoding="utf-8")
    (tmp_path / "analysis_queue.json").write_text("{}", encoding="utf-8")
    keys = tmp_path / "keys.txt"
    keys.write_text("wevity_contest:w1\n", encoding="utf-8")
    (tmp_path / "other.json").write_text('{"kind": "something"}', encoding="utf-8")
    originals = {p: p.read_bytes() for p in tmp_path.rglob("*") if p.is_file()}
    for target in ("notices.json", "pipeline/records.json", "pipeline/new.json", "analysis_queue.json", "keys.txt",
                   "other.json", "notices"):
        code = rk.main(["--data-dir", str(tmp_path), "--keys", str(keys), "--dry-run", "--no-llm",
                        "--out", str(tmp_path / target)])
        out = json.loads(capsys.readouterr().out.strip().splitlines()[-1])
        assert code == 2 and "결과 파일" in out["error"], target
    code = rk.main(["--data-dir", str(tmp_path), "--select", "--out", str(keys)])  # 키 목록을 덮어쓰지 않음
    assert code == 2
    capsys.readouterr()
    assert {p: p.read_bytes() for p in tmp_path.rglob("*") if p.is_file() and p.name != rk.LOCK_NAME} == originals


def test_held_when_public_removed_after_preview(world):
    """미리보기 뒤 게시 대상에서만 공개본이 내려가면(수동 삭제 등) 다시 게시하지 않는다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    nid = notices["wevity_contest:w1"]["notice_id"]
    sink.delete_public(nid)
    sink.writes.clear()
    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    held = _held(result, "wevity_contest:w1")
    assert held["status"] == "held" and held["reason"] == "public_changed_since_preview"
    assert sink.get_public(nid) is None and nid not in {n for _, n in sink.writes}
    assert _held(result, "mjc_www_job:BD2")["status"] == "applied"


class FlakySink(CountingSink):
    """n번째 put_public에서 실패하는 게시 대상 (게시 중 네트워크 오류)."""

    def __init__(self, base: InMemorySink, fail_at: int):
        super().__init__()
        self.public, self.review = base.public, base.review
        self.puts, self.fail_at = 0, fail_at

    def put_public(self, notice):
        self.puts += 1
        if self.puts == self.fail_at:
            raise ConnectionError("firestore down")
        super().put_public(notice)


def test_interrupted_apply_resumes_and_syncs_notices(world):
    """키마다 notices를 저장하고 진행 기록을 남긴다. 게시 중 멈추면 남은 키는 쓰지 않고, 다시 적용하면 이어서 양쪽을 맞춘다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal, saved = rk.Journal(), []
    flaky = FlakySink(sink, fail_at=2)  # 첫 키는 쓰고, 둘째 키 게시에서 실패
    result = rk.apply_preview(doc, store=store, sink=flaky, notices=notices, today=TODAY, analyzer=NewRules(),
                              journal=journal, save_notices=lambda: saved.append(copy.deepcopy(notices)))
    assert result["stopped"] and [r["status"] for r in result["results"]] == ["applied", "interrupted"]
    assert len(saved) == 1 and "electronics_hw" not in saved[0]["wevity_contest:w1"]["interest_tags"]  # 첫 키 뒤 저장
    assert journal.get("wevity_contest:w1")["state"] == "done" and journal.get("mjc_www_job:BD2")["state"] == "writing"
    assert "electronics_hw" in notices["mjc_www_job:BD2"]["interest_tags"]  # 쓰다 멈춘 키는 notices를 바꾸지 않음

    again = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                             journal=journal)
    assert [r["status"] for r in again["results"]] == ["already_applied", "resumed"] and again["stopped"] is None
    after = next(e for e in doc["entries"] if e["key"] == "mjc_www_job:BD2")["after"]
    assert notices["mjc_www_job:BD2"] == after and sink.public[after["notice_id"]] == after


def test_resume_after_notices_save_failed(world):
    """게시 대상에는 썼는데 notices.json 저장이 막힌 경우(배치가 그 사이 씀): 다음 적용이 notices를 맞춘다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS[:1], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal = rk.Journal()
    on_disk = copy.deepcopy(notices)  # 저장이 막혀 파일에는 적용 전 내용이 남음

    def blocked():
        raise rk.ReprocessError("notices.json이 실행 중 바뀜")

    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                              journal=journal, save_notices=blocked)
    assert result["results"] == [{"key": "wevity_contest:w1", "status": "interrupted"}]
    after = doc["entries"][0]["after"]
    assert sink.public[after["notice_id"]] == after  # 게시 대상에는 씀
    notices = on_disk  # 다음 실행은 파일에서 다시 읽는다
    assert journal.get("wevity_contest:w1")["state"] == "written"
    sink.writes.clear()
    again = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                             journal=journal)
    assert again["results"] == [{"key": "wevity_contest:w1", "status": "resumed_local"}] and sink.writes == []
    assert rk.fingerprint(notices["wevity_contest:w1"]) == doc["entries"][0]["after_fingerprint"]


def test_resume_does_not_republish_after_operator_takedown(world):
    """게시 대상에 쓴 뒤 notices.json 저장이 막히고, 그 사이 운영자가 공고를 내렸다: 재시도는 로컬만 맞추고 다시 게시하지 않는다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS[:1], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal, on_disk = rk.Journal(), copy.deepcopy(notices)

    def blocked():
        raise rk.ReprocessError("notices.json이 실행 중 바뀜")

    rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal,
                     save_notices=blocked)
    nid = doc["entries"][0]["after"]["notice_id"]
    sink.delete_public(nid)  # 운영자가 내림
    sink.writes.clear()
    again = rk.apply_preview(doc, store=store, sink=sink, notices=on_disk, today=TODAY, analyzer=NewRules(),
                             journal=journal)
    assert again["results"][0]["status"] == "resumed_local"
    assert sink.get_public(nid) is None and sink.writes == []


def _writing_entry(e, pid, ops):
    nid = e["after"]["notice_id"]
    return {"state": "writing", "after": e["after"], "ops": ops, "public_before": e["public_fingerprint"],
            "mark_id": rk.mark_id(pid, nid)}


def test_resume_writing_state_uses_completion_mark(world):
    """'writing'에서 멈춘 키: 완료 표시(쓰기와 같은 트랜잭션)가 있으면 로컬만, 없으면 공개본이 쓰기 전 그대로일 때만 쓴다."""
    store, sink, notices = world
    key = TARGETS[0]
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e, pid = doc["entries"][0], rk.preview_id(doc)
    nid = e["after"]["notice_id"]
    ops = [{"op": "put_public", "notice_id": nid, "notice": e["after"]}, {"op": "delete_review", "notice_id": nid}]

    # 1) 표시 없음 + 공개본이 다름(운영자가 내림) → 보류, 쓰지 않음
    sink.delete_public(nid)
    sink.writes.clear()
    journal = rk.Journal()
    journal.mark(key, **_writing_entry(e, pid, ops))
    r = rk.apply_preview(doc, store=store, sink=sink, notices=copy.deepcopy(notices), today=TODAY,
                         analyzer=NewRules(), journal=journal)
    assert r["results"][0]["reason"] == "public_changed_since_preview" and r["results"][0]["interrupted"] is True
    assert sink.writes == [] and journal.get(key)["state"] == "aborted"

    # 2) 표시 있음(트랜잭션은 끝났고 'written' 전에 죽음) → 로컬만, 공개본이 그 뒤 없어졌어도 다시 쓰지 않음
    sink.reprocess_marks = {rk.mark_id(pid, nid): {"key": key}}
    journal = rk.Journal()
    journal.mark(key, **_writing_entry(e, pid, ops))
    local = copy.deepcopy(notices)
    r = rk.apply_preview(doc, store=store, sink=sink, notices=local, today=TODAY, analyzer=NewRules(), journal=journal)
    assert r["results"][0]["status"] == "resumed_local" and sink.writes == [] and sink.get_public(nid) is None
    assert local[key] == e["after"] and journal.get(key)["state"] == "done"


def test_public_missing_is_not_planned(world):
    """로컬은 게시 중인데 공개본이 없으면(운영자가 내림·같은 공고라 내려감) 미리보기에서 빼고 다시 게시하지 않는다."""
    store, sink, notices = world
    key = TARGETS[0]
    nid = notices[key]["notice_id"]
    sink.delete_public(nid)
    sink.writes.clear()
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "public_missing" and e["public"] is None
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.get_public(nid) is None and sink.writes == []


def test_crash_after_commit_then_takedown_is_not_republished(world):
    """게시 트랜잭션 직후 'written' 전에 멈추고 운영자가 내려도, 완료 표시가 있어 로컬만 맞추고 다시 게시하지 않는다."""
    store, sink, notices = world
    key = TARGETS[0]
    nid = notices[key]["notice_id"]
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal, on_disk = rk.Journal(), copy.deepcopy(notices)
    original_mark = journal.mark

    def crash_before_written(k, **fields):  # 게시 트랜잭션은 끝나고 'written'을 남기기 전에 프로세스가 죽음
        if fields.get("state") == "written":
            raise rk.ReprocessError("프로세스 종료")
        original_mark(k, **fields)

    journal.mark = crash_before_written
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal)
    assert r["results"][0]["status"] == "interrupted" and sink.get_public(nid) is not None
    journal.mark = original_mark
    sink.delete_public(nid)  # 운영자가 내림
    sink.writes.clear()
    again = rk.apply_preview(doc, store=store, sink=sink, notices=on_disk, today=TODAY, analyzer=NewRules(),
                             journal=journal)
    assert again["results"][0]["status"] == "resumed_local"
    assert sink.get_public(nid) is None and sink.writes == []


def test_incomplete_journal_entry_is_held_and_others_continue(world):
    """예전 형식 진행 기록(완료 표시 ID 등이 없음): 그 키만 보류하고 다음 키는 처리한다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal = rk.Journal()
    first = doc["entries"][0]
    journal.mark(first["key"], state="writing", after=first["after"], ops=[])  # public_before·mark_id 없음
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal)
    assert r["results"][0] == {"key": first["key"], "status": "held", "reason": "journal_entry_incomplete",
                               "missing": ["public_before", "mark_id"]}
    assert r["results"][1]["status"] == "applied" and r["stopped"] is None
    assert first["after"]["notice_id"] not in {n for _, n in sink.writes}


class TxSink(CountingSink):
    """Firestore 트랜잭션 흉내: commit_notice_ops 안에서 공개본을 다시 읽어 check한다. vanish면 그 직전에 다른 실행이 내린다."""

    def __init__(self, base: InMemorySink):
        super().__init__()
        self.public, self.review = base.public, base.review
        self.vanish = None
        self.marks = {}

    def commit_notice_ops(self, notice_id, check, ops, mark=None):
        if self.vanish == notice_id:
            self.public.pop(notice_id, None)  # 재분석하는 사이 운영자가 내림
        if not check(self.public.get(notice_id)):
            return False
        rk._replay(ops, self)
        self.marks[mark[0]] = mark[1]
        return True

    def get_reprocess_mark(self, mark_id):
        return self.marks.get(mark_id)


def test_public_removed_during_reanalysis_is_not_revived(world):
    """공개본 확인 뒤 재분석하는 사이에 내려가도, 쓰기와 같은 트랜잭션에서 다시 확인해 되살리지 않는다."""
    store, base, notices = world
    sink = TxSink(base)
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    nid = notices["wevity_contest:w1"]["notice_id"]
    sink.vanish = nid
    journal = rk.Journal()
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal)
    assert _held(r, "wevity_contest:w1")["reason"] == "public_changed_since_preview"
    assert sink.get_public(nid) is None and nid not in {n for _, n in sink.writes}
    assert journal.get("wevity_contest:w1")["state"] == "aborted"
    assert _held(r, "mjc_www_job:BD2")["status"] == "applied"
    bd2 = notices["mjc_www_job:BD2"]["notice_id"]
    assert sink.get_reprocess_mark(rk.mark_id(rk.preview_id(doc), bd2))["key"] == "mjc_www_job:BD2"  # 쓰기와 함께 표시
    assert rk.mark_id(rk.preview_id(doc), nid) not in sink.marks


def test_checkpoint_stops_before_next_key(world):
    """키마다 배치 시간을 다시 본다: 멈추면 남은 키는 쓰지 않는다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    calls = []

    def checkpoint():
        calls.append(1)
        if len(calls) == 3:  # 키마다 시작 전·쓰기 직전 두 번: 셋째는 둘째 키 시작 전
            raise rk.ReprocessError("정기 배치 시간")

    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                              checkpoint=checkpoint)
    assert result["stopped"] == "정기 배치 시간"
    assert [r["status"] for r in result["results"]] == ["applied", "not_run"]
    # 재분석 뒤 쓰기 직전에 멈추면(자정·배치 시간) 그 키도 쓰지 않는다
    sink.writes.clear()
    doc2 = rk.preview(TARGETS[1:], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    calls.clear()

    def before_write():
        calls.append(1)
        if len(calls) == 2:
            raise rk.ReprocessError("날짜가 바뀜")

    r2 = rk.apply_preview(doc2, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                          checkpoint=before_write)
    assert r2["stopped"] == "날짜가 바뀜" and [r["status"] for r in r2["results"]] == ["not_run"] and sink.writes == []
    assert notices["mjc_www_job:BD2"]["notice_id"] not in {n for _, n in sink.writes}
    with pytest.raises(rk.ReprocessError):
        rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                   checkpoint=lambda: (_ for _ in ()).throw(rk.ReprocessError("배치")))


def test_old_preview_format_refused(world):
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    doc.pop("format")
    with pytest.raises(rk.ReprocessError):
        rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())


def test_ended_duplicate_pair_is_not_reopened():
    """중복 공고 짝: 남는 쪽이 마감으로 끝났어도 재처리가 닫거나 뒤쪽을 새로 게시하지 않는다(닫기는 배치, D-074)."""
    store, sink, notices = InMemoryStore(), CountingSink(), {}
    title = "[합성 샘플] 제7회 합성 패키지디자인 공모전"
    body = "응모대상: 대학생\n접수기간: 2026-11-20 ~ 2026-12-01\n전자우편으로 제출"
    for src, nid in (("wevity_contest", "w9"), ("linkareer_contest", "l9")):
        run_external([ext(src, nid, title, body)], source_id=src, store=store, sink=sink, notices=notices, today=TODAY,
                     analyzer=OldRules())
    assert sink.get_public(notices["linkareer_contest:l9"]["notice_id"]) is None  # 뒤쪽은 게시하지 않음
    sink.writes.clear()
    keys = ["wevity_contest:w9", "linkareer_contest:l9"]
    later = date(2026, 12, 2)
    doc = rk.preview(keys, store=store, sink=sink, notices=notices, today=later, analyzer=NewRules())
    assert sink.writes == []
    by = {e["key"]: e for e in doc["entries"]}
    assert by["wevity_contest:w9"]["reason"] == "public_past_deadline"
    assert by["linkareer_contest:l9"]["reason"] == "public_missing"
    result = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=later, analyzer=NewRules())
    assert result["results"] == [] and sink.writes == []


def test_old_written_entry_finishes_local_without_mark_id(world):
    """예전 형식 'written' 기록(mark_id·public_before 없음)은 게시가 끝났다는 기록이라 로컬만 마무리한다."""
    store, sink, notices = world
    key = TARGETS[0]
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    after = doc["entries"][0]["after"]
    journal = rk.Journal()
    journal.mark(key, state="written", after=after, ops=[], public_after="x")  # c65b4d6 시절 기록 모양
    sink.writes.clear()
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal)
    assert r["results"] == [{"key": key, "status": "resumed_local"}] and sink.writes == []
    assert notices[key] == after and journal.get(key)["state"] == "done"
    # writing은 여전히 재시도용 칸을 요구한다
    journal2 = rk.Journal()
    journal2.mark(key, state="writing", after=after, ops=[])
    r2 = rk.apply_preview(doc, store=store, sink=sink, notices=copy.deepcopy(notices), today=TODAY,
                          analyzer=NewRules(), journal=journal2)
    assert r2["results"][0]["reason"] == "journal_entry_incomplete"


def test_journal_save_error_stops_run(world, tmp_path, monkeypatch):
    """진행 기록 저장 실패(디스크 가득 참)는 키 하나의 실패가 아니라 실행을 멈춘다. 쓰기 전이므로 게시 대상은 그대로."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    real = rk._write_json

    def full(path, data):
        if Path(path).name.startswith("journal"):
            raise OSError(28, "No space left on device")
        return real(path, data)

    monkeypatch.setattr(rk, "_write_json", full)
    journal = rk.Journal(tmp_path / "journal-x.json")
    sink.writes.clear()
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal)
    assert r["stopped"] and "No space left" in r["stopped"]
    assert [x["status"] for x in r["results"]] == ["not_run", "not_run"]  # 기록 못 남긴 키는 '쓰는 중'으로 보지 않음
    assert sink.writes == [] and journal.entries == {}


def test_notices_save_error_stops_cli_with_failure_code(world, tmp_path, monkeypatch, capsys):
    """notices.json 저장 실패: 다음 키로 넘어가지 않고 실패 종료 코드. 쓴 키는 완료 표시가 있어 다음 실행이 로컬만 마무리."""
    from dataclasses import asdict

    monkeypatch.delenv("GWITTIM_FIREBASE_PROJECT_ID", raising=False)
    store, _, notices = world
    (tmp_path / "pipeline").mkdir()
    (tmp_path / "pipeline" / "records.json").write_text(
        json.dumps({k: asdict(v) for k, v in store.records.items()}, ensure_ascii=False), encoding="utf-8")
    (tmp_path / "notices.json").write_text(json.dumps(notices, ensure_ascii=False), encoding="utf-8")
    keys = tmp_path / "keys.txt"
    keys.write_text("\n".join(TARGETS) + "\n", encoding="utf-8")
    assert rk.main(["--data-dir", str(tmp_path), "--keys", str(keys), "--dry-run", "--no-llm", "--today", "2026-11-21",
                    "--out", str(tmp_path / "p.json")]) == 0
    capsys.readouterr()
    monkeypatch.setattr(rk, "_now", lambda: datetime(2026, 11, 21, 14, 0, tzinfo=rk.KST))
    real = rk._write_json

    def full(path, data):
        if Path(path).name == "notices.json":
            raise OSError(28, "No space left on device")
        return real(path, data)

    monkeypatch.setattr(rk, "_write_json", full)
    before = (tmp_path / "notices.json").read_bytes()
    code = rk.main(["--data-dir", str(tmp_path), "--apply", str(tmp_path / "p.json"), "--no-llm"])
    out = json.loads(capsys.readouterr().out.strip().splitlines()[-1])
    assert code != 0 and out.get("interrupted") == 1 and out.get("not_run") == 1 and "notices.json" in out["stopped"]
    assert (tmp_path / "notices.json").read_bytes() == before


@pytest.mark.parametrize("bad_after", ["not-a-notice", None, "tampered"])
def test_written_entry_with_bad_after_is_held(world, bad_after):
    """written 기록의 새 공고가 객체가 아니거나 미리보기 결과와 지문이 다르면 notices에 저장하지 않고 그 키만 보류한다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    first = doc["entries"][0]
    if bad_after == "tampered":
        bad_after = dict(first["after"], interest_tags=["electronics_hw"])  # 다른 내용의 공고
    journal = rk.Journal()
    journal.mark(first["key"], state="written", after=bad_after)
    before = copy.deepcopy(notices[first["key"]])
    sink.writes.clear()
    saved = []
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal,
                         save_notices=lambda: saved.append(1))
    assert r["results"][0] == {"key": first["key"], "status": "held", "reason": "journal_after_mismatch"}
    assert notices[first["key"]] == before and journal.get(first["key"])["state"] == "written"
    assert first["after"]["notice_id"] not in {n for _, n in sink.writes}
    assert r["results"][1]["status"] == "applied" and len(saved) == 1  # 다음 키는 그대로 처리


def _newer_public(public, kind):
    """미리보기 전부터 공개본이 로컬과 어긋난 상태(배치가 공개본만 쓰고 멈춤, 다른 폴더의 배치, 운영자 조치 등)."""
    if kind == "extended_v2":
        deadline = dict(public["application_deadline"], date="2026-12-31", evidence="접수기간 연장: ~ 2026-12-31")
        return dict(public, notice_version=public["notice_version"] + 1, application_deadline=deadline)
    if kind == "removed":
        return dict(public, lifecycle_status="removed")
    if kind == "deadline_only":
        return dict(public, application_deadline=dict(public["application_deadline"], date="2026-12-31"))
    raise ValueError(kind)


@pytest.mark.parametrize("key", TARGETS)  # 교외(_external_notice)·학교(build_notice → publish) 두 경로
@pytest.mark.parametrize("kind,reason", [("extended_v2", "public_version_mismatch"), ("removed", "public_ended"),
                                         ("deadline_only", "public_deadline_mismatch")])
def test_newer_or_ended_public_is_not_overwritten(world, key, kind, reason):
    """공개본이 로컬보다 최신(마감 연장 v2)이거나 이미 removed면 미리보기에서 빼고 로컬 기준으로 덮지 않는다."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    sink.public[nid] = _newer_public(sink.public[nid], kind)
    public, local = copy.deepcopy(sink.public[nid]), copy.deepcopy(notices[key])
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == reason
    assert e["public"]["lifecycle_status"] == public["lifecycle_status"] and e["local"]["notice_version"] == 1
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == []
    assert sink.public[nid] == public and notices[key] == local


def test_interrupted_write_retried_after_deadline_is_held(world):
    """게시 직전 실패 → 마감이 지난 뒤 재시도: 기록해 둔 open 공고를 게시하지 않고 지금 날짜로 다시 판정해 보류한다.
    같은 날 재시도는 미리보기와 같으므로 이어서 쓴다."""
    store, sink, notices = world
    key = "mjc_www_job:BD2"  # 마감 12/10
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal = rk.Journal()
    flaky = FlakySink(sink, fail_at=2)  # w1은 쓰고 BD2 게시에서 실패
    result = rk.apply_preview(doc, store=store, sink=flaky, notices=notices, today=TODAY, analyzer=NewRules(),
                              journal=journal)
    assert [r["status"] for r in result["results"]] == ["applied", "interrupted"]
    interrupted = copy.deepcopy(journal.get(key))
    assert interrupted["state"] == "writing" and interrupted["after"]["lifecycle_status"] == "open"
    nid = notices[key]["notice_id"]
    public, local = copy.deepcopy(sink.public[nid]), copy.deepcopy(notices[key])
    sink.writes.clear()

    again = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=date(2026, 12, 15),
                             analyzer=NewRules(), journal=journal)
    held = _held(again, key)
    assert held["status"] == "held" and held["reason"] == "public_past_deadline" and held["interrupted"] is True
    assert _held(again, "wevity_contest:w1")["status"] == "already_applied"
    assert sink.writes == [] and sink.public[nid] == public and notices[key] == local
    assert journal.get(key)["state"] == "aborted"

    journal.mark(key, **interrupted)  # 같은 날 재시도
    same_day = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                                journal=journal)
    after = next(x for x in doc["entries"] if x["key"] == key)["after"]
    assert _held(same_day, key)["status"] == "resumed"
    assert sink.public[nid] == notices[key] == after


POSTER = "https://example.invalid/filled.png"


@pytest.mark.parametrize("key", TARGETS)
def test_public_only_poster_is_kept(world, key):
    """공개본에만 채운 포스터(D-069): 미리보기 공개본 전후에 포스터 변경이 없고, 적용 뒤에도 공개본에 남는다(로컬도 맞춤)."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    sink.public[nid] = dict(sink.public[nid], poster_url=POSTER)
    assert "poster_url" not in notices[key] and "poster_url" not in store.get(key).raw["source_fields"]
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "planned" and "poster_url" not in e["public_changes"]
    assert set(e["public_changes"]) <= set(e["changes"])  # 공개본 변경은 모두 미리보기에 보인다
    assert e["changes"]["poster_url"] == {"before": None, "after": POSTER}  # 로컬이 공개본 값으로 맞춰짐
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["counts"] == {"applied": 1}
    assert sink.public[nid]["poster_url"] == POSTER and notices[key]["poster_url"] == POSTER
    assert "electronics_hw" not in sink.public[nid]["interest_tags"]


@pytest.mark.parametrize("key", TARGETS)
def test_poster_filled_after_reprocess_is_not_removed_on_rerun(world, key):
    """적용 뒤 공개본에만 포스터를 채우고 다시 미리보기·적용해도 포스터를 지우는 쓰기(touch_public)가 생기지 않는다."""
    store, sink, notices = world
    rk.apply_preview(rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules()),
                     store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    nid = notices[key]["notice_id"]
    notices[key].pop("poster_url", None)
    sink.public[nid] = dict(sink.public[nid], poster_url=POSTER)
    sink.writes.clear()
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "no_tag_change" and e["public_changes"] == {}  # 포스터 지우는 쓰기 없음
    rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert sink.public[nid]["poster_url"] == POSTER and ("touch_public", nid) not in sink.writes


def _deadline_unknown(notice):
    return dict(notice, application_deadline=None, lifecycle_status="unknown")


@pytest.mark.parametrize("key,found", [("mjc_www_job:BD2", "2026-12-10"), ("wevity_contest:w1", "2026-12-18")])
def test_reanalysis_that_closes_notice_is_held(world, key, found):
    """로컬·공개본 모두 마감 미상인데 다시 분석하니 지난 마감을 찾음: 미리보기에서 빼고, 적용·재개에서도 쓰지 않는다(닫기는 배치)."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    notices[key] = _deadline_unknown(notices[key])
    sink.public[nid] = _deadline_unknown(sink.public[nid])
    public, local = copy.deepcopy(sink.public[nid]), copy.deepcopy(notices[key])
    later = date(2026, 12, 20)
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=later, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "closes_on_reanalysis"
    assert e["changes"]["lifecycle_status"] == {"before": "unknown", "after": "closed"}
    assert e["changes"]["application_deadline"]["after"]["date"] == found
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=later, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == []

    # 마감 전에 만든 미리보기를 마감 뒤에 적용(또는 쓰기 전에 멈춘 키를 재개)해도 쓰지 않는다
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "planned" and e["after"]["lifecycle_status"] == "open"
    journal = rk.Journal()
    journal.mark(key, **_writing_entry(e, rk.preview_id(doc), []))
    for j in (None, journal):
        r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=later, analyzer=NewRules(), journal=j)
        assert r["results"][0]["status"] == "held" and r["results"][0]["reason"] == "closes_on_reanalysis"
    assert r["results"][0]["interrupted"] is True
    assert sink.writes == [] and sink.public[nid] == public and notices[key] == local


@pytest.mark.parametrize("key", TARGETS)
def test_public_only_evidence_difference_is_not_overwritten(world, key):
    """공개본의 마감일은 같고 근거 문구만 다름: 공개본 전후에 근거 변경이 보이고, 그 키는 빼서 공개본 근거를 덮지 않는다."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    deadline = dict(sink.public[nid]["application_deadline"], evidence="공개본에만 있는 근거 문구")
    sink.public[nid] = dict(sink.public[nid], application_deadline=deadline)
    public = copy.deepcopy(sink.public[nid])
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "public_differs_outside_preview"
    assert e["public_changes"]["application_deadline"]["before"]["evidence"] == "공개본에만 있는 근거 문구"
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == [] and sink.public[nid] == public


class TouchBeforeCommitSink(TxSink):
    """쓰기 트랜잭션 직전에 다른 실행(정기 배치)이 공개본의 원문 확인 시각만 갱신한다."""

    def __init__(self, base, notice_id, verified_at):
        super().__init__(base)
        self.touch = (notice_id, verified_at)

    def commit_notice_ops(self, notice_id, check, ops, mark=None):
        nid, at = self.touch
        if notice_id == nid and nid in self.public:
            self.public[nid] = dict(self.public[nid], last_verified_at=at, last_collected_at=at)
        return super().commit_notice_ops(notice_id, check, ops, mark=mark)


@pytest.mark.parametrize("key", TARGETS)
def test_check_time_updated_right_before_write_is_not_rolled_back(world, key):
    """재분석 뒤 쓰기 직전에 확인 시각이 11/22로 갱신되면 11/21 값으로 덮지 않고 보류한다(다음 미리보기에서 다시 확인)."""
    store, base, notices = world
    nid = notices[key]["notice_id"]
    doc = rk.preview([key], store=store, sink=base, notices=notices, today=TODAY, analyzer=NewRules())
    assert doc["entries"][0]["status"] == "planned"
    newer = "2026-11-22T03:00:00Z"
    sink = TouchBeforeCommitSink(base, nid, newer)
    journal = rk.Journal()
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal)
    assert r["results"][0]["status"] == "held" and r["results"][0]["reason"] == "public_changed_since_preview"
    assert sink.public[nid]["last_verified_at"] == newer and sink.public[nid]["last_collected_at"] == newer
    assert "electronics_hw" in sink.public[nid]["interest_tags"] and sink.writes == []
    assert journal.get(key)["state"] == "aborted"
    # 같은 미리보기로 다시 적용하면 지금 공개본의 새 시각을 그대로 두고 쓴다
    r = rk.apply_preview(doc, store=store, sink=TxSink(base), notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"][0]["status"] == "applied"
    assert base.public[nid]["last_verified_at"] == newer and notices[key]["last_verified_at"] == newer
    assert "electronics_hw" not in base.public[nid]["interest_tags"]


def test_preview_from_previous_format_is_refused(world):
    """형식 4(9e700c0·608b71c 이전 계산) 미리보기는 공개본 근거 변경을 보이지 않았을 수 있어 받지 않는다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert doc["format"] == rk.PREVIEW_FORMAT
    doc["format"] = rk.PREVIEW_FORMAT - 1
    with pytest.raises(rk.ReprocessError):
        rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert sink.writes == []


@pytest.mark.parametrize("key", TARGETS)
def test_public_changes_not_shown_in_preview_are_held(world, key):
    """공개본 근거가 바뀌는데 승인된 미리보기의 공개본 전후에는 없었다(예전 계산으로 만든 파일): 쓰지 않고 보류한다."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    notices[key] = dict(notices[key], application_deadline=dict(notices[key]["application_deadline"], evidence="로컬 옛 근거"))
    sink.public[nid] = dict(sink.public[nid],
                            application_deadline=dict(sink.public[nid]["application_deadline"], evidence="공개본 근거"))
    public = copy.deepcopy(sink.public[nid])
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "planned" and e["public_changes"]["application_deadline"]["before"]["evidence"] == "공개본 근거"
    e["public_changes"].pop("application_deadline")  # 근거 변경을 보이지 않던 미리보기
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    held = r["results"][0]
    assert held["status"] == "held" and held["reason"] == "public_changes_differ_from_preview"
    assert "application_deadline" in held["public_changes_now"]
    assert sink.writes == [] and sink.public[nid] == public


@pytest.mark.parametrize("key", TARGETS)
def test_resume_local_keeps_newer_check_time(world, key):
    """게시는 끝났고 로컬 저장만 실패 → 그 사이 배치가 공개본·로컬 확인 시각을 11/22로 갱신 → 재개: 로컬도 11/22를 유지하고
    공개본에는 쓰지 않는다."""
    store, sink, notices = world
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    journal, on_disk = rk.Journal(), copy.deepcopy(notices)

    def blocked():
        raise rk.ReprocessError("notices.json이 실행 중 바뀜")

    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), journal=journal,
                         save_notices=blocked)
    assert r["results"][0]["status"] == "interrupted" and journal.get(key)["state"] == "written"
    nid = notices[key]["notice_id"]
    newer = "2026-11-22T03:00:00Z"
    assert journal.get(key)["after"]["last_verified_at"] < newer
    sink.public[nid] = dict(sink.public[nid], last_verified_at=newer, last_collected_at=newer)
    on_disk[key] = dict(on_disk[key], last_verified_at=newer, last_collected_at=newer)
    sink.writes.clear()
    again = rk.apply_preview(doc, store=store, sink=sink, notices=on_disk, today=TODAY, analyzer=NewRules(),
                             journal=journal)
    assert again["results"] == [{"key": key, "status": "resumed_local"}] and sink.writes == []
    assert on_disk[key]["last_verified_at"] == newer and on_disk[key]["last_collected_at"] == newer
    assert sink.public[nid]["last_verified_at"] == newer
    assert "electronics_hw" not in on_disk[key]["interest_tags"]


def test_sink_name_separates_emulator_from_production():
    """에뮬레이터에서 만든 미리보기를 같은 프로젝트 ID의 운영에 적용하지 못하게 이름이 다르다."""
    assert rk.sink_name("gwittim-dev", None) == "firestore:gwittim-dev"
    assert rk.sink_name("gwittim-dev", "127.0.0.1:8080") == "firestore:gwittim-dev@emulator:127.0.0.1:8080"
    assert rk.sink_name(None, None) == "memory"


@pytest.mark.parametrize("tamper", ["keys_shrunk", "duplicate_entry"])
def test_entries_outside_key_list_are_refused(world, tamper):
    """키 목록과 항목이 맞지 않는 미리보기(목록을 줄였거나 항목이 겹침)는 첫 쓰기 전에 거부한다. 상한도 항목 수로 본다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    if tamper == "keys_shrunk":
        doc["keys"] = doc["keys"][:1]
    else:
        doc["entries"].append(copy.deepcopy(doc["entries"][0]))
    with pytest.raises(rk.ReprocessError):
        rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert sink.writes == []


def test_duplicate_takedown_is_not_done_by_reprocess():
    """뒤쪽 출처 공고를 내리게 되는 키(D-048)는 미리보기에서 빼고 공개본을 지우지 않는다(중복 정리는 정기 배치)."""
    store, sink, notices = InMemoryStore(), CountingSink(), {}
    title = "[합성 샘플] 제8회 합성 패키지디자인 공모전"
    body = "응모대상: 대학생\n접수기간: 2026-11-20 ~ 2026-12-18\n전자우편으로 제출"
    for src, nid in (("linkareer_contest", "l8"), ("wevity_contest", "w8")):  # 뒤쪽이 먼저 게시돼 둘 다 공개본 있음
        run_external([ext(src, nid, title, body)], source_id=src, store=store, sink=sink, notices=notices, today=TODAY,
                     analyzer=OldRules())
    loser = notices["linkareer_contest:l8"]["notice_id"]
    assert sink.get_public(loser) is not None and sink.get_public(notices["wevity_contest:w8"]["notice_id"]) is not None
    public = copy.deepcopy(sink.public[loser])
    sink.writes.clear()
    doc = rk.preview(["linkareer_contest:l8"], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert doc["entries"][0]["status"] == "skipped" and doc["entries"][0]["reason"] == "would_unpublish"
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == [] and sink.public[loser] == public


@pytest.mark.parametrize("key", TARGETS)
def test_public_changed_fields_are_kept(world, key):
    """공개본의 변경 이력(changed_fields, 예: 마감 변경)을 꼬리표 정정으로 덮지 않는다. 미리보기 뒤에 바뀌었어도 그 값을 둔다."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    sink.public[nid] = dict(sink.public[nid], changed_fields=["application_deadline"])
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"][0]["status"] == "applied"
    assert sink.public[nid]["changed_fields"] == ["application_deadline"]
    assert "electronics_hw" not in sink.public[nid]["interest_tags"]


class ChangedFieldsBeforeCommitSink(TxSink):
    def __init__(self, base, notice_id):
        super().__init__(base)
        self.nid = notice_id

    def commit_notice_ops(self, notice_id, check, ops, mark=None):
        self.public[self.nid] = dict(self.public[self.nid], changed_fields=["application_deadline"])
        return super().commit_notice_ops(notice_id, check, ops, mark=mark)


def test_changed_fields_updated_right_before_write_is_held(world):
    store, base, notices = world
    key = TARGETS[0]
    nid = notices[key]["notice_id"]
    doc = rk.preview([key], store=store, sink=base, notices=notices, today=TODAY, analyzer=NewRules())
    sink = ChangedFieldsBeforeCommitSink(base, nid)
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"][0]["reason"] == "public_changed_since_preview" and sink.writes == []
    assert base.public[nid]["changed_fields"] == ["application_deadline"]


@pytest.mark.parametrize("key", TARGETS)
def test_first_apply_keeps_newer_local_check_time(world, key):
    """처음 적용: 로컬 확인 시각이 공개본보다 최신이면 로컬은 되돌리지 않는다(공개본 시각은 공개본 값 그대로)."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    newer = "2026-12-01T22:00:00Z"
    notices[key] = dict(notices[key], last_verified_at=newer)
    public_time = sink.public[nid]["last_verified_at"]
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"][0]["status"] == "applied"
    assert notices[key]["last_verified_at"] == newer and sink.public[nid]["last_verified_at"] == public_time


@pytest.mark.parametrize("key", TARGETS)
def test_local_poster_different_from_record_still_reanalyzes(world, key):
    """로컬·공개본에는 포스터가 있고 원문 기록에는 없음: 이전 분석을 재사용하지 않고 새 규칙으로 꼬리표를 고치며 포스터는 유지한다."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    notices[key] = dict(notices[key], poster_url=POSTER)
    sink.public[nid] = dict(sink.public[nid], poster_url=POSTER)
    assert key in {c["key"] for c in rk.select_candidates(notices, store)}
    analyzer = NewRules()
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=analyzer)
    e = doc["entries"][0]
    assert e["status"] == "planned" and e["tag_changes"] == ["interest_tags"] and analyzer.calls
    rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert sink.public[nid]["poster_url"] == POSTER and notices[key]["poster_url"] == POSTER
    assert "electronics_hw" not in sink.public[nid]["interest_tags"]
    assert key not in {c["key"] for c in rk.select_candidates(notices, store)}  # 다시 골라지지 않는다


def test_cli_apply_stops_when_date_changes(world, tmp_path, monkeypatch, capsys):
    """적용 중 자정이 지나면 쓰기 전에 멈춘다(시작 때 정한 오늘로 마감을 판정하지 않음)."""
    from dataclasses import asdict

    monkeypatch.delenv("GWITTIM_FIREBASE_PROJECT_ID", raising=False)
    store, _, notices = world
    (tmp_path / "pipeline").mkdir()
    (tmp_path / "pipeline" / "records.json").write_text(
        json.dumps({k: asdict(v) for k, v in store.records.items()}, ensure_ascii=False), encoding="utf-8")
    (tmp_path / "notices.json").write_text(json.dumps(notices, ensure_ascii=False), encoding="utf-8")
    keys = tmp_path / "keys.txt"
    keys.write_text("\n".join(TARGETS) + "\n", encoding="utf-8")
    assert rk.main(["--data-dir", str(tmp_path), "--keys", str(keys), "--dry-run", "--no-llm", "--today", "2026-11-21",
                    "--out", str(tmp_path / "p.json")]) == 0
    capsys.readouterr()
    times = iter([datetime(2026, 11, 21, 23, 59, tzinfo=rk.KST)] * 2)  # 시작·첫 키 시작 전까지 23:59, 쓰기 직전에 자정 지남
    monkeypatch.setattr(rk, "_now", lambda: next(times, datetime(2026, 11, 22, 0, 1, tzinfo=rk.KST)))
    before = (tmp_path / "notices.json").read_bytes()
    code = rk.main(["--data-dir", str(tmp_path), "--apply", str(tmp_path / "p.json"), "--no-llm"])
    out = json.loads(capsys.readouterr().out.strip().splitlines()[-1])
    assert code != 0 and "날짜" in out["stopped"]
    assert (tmp_path / "notices.json").read_bytes() == before


def test_key_pointing_to_other_notice_is_skipped(world):
    """로컬 기록의 키 A에 다른 공고 B의 공고·원문이 들어 있으면 A를 처리하지 않는다(목록 밖 공고 B에 쓰지 않음)."""
    store, sink, notices = world
    a, b = "wevity_contest:w1", "mjc_www_job:BD2"
    notices[a] = copy.deepcopy(notices[b])
    store.records[a] = store.records[b]
    public = copy.deepcopy(sink.public)
    doc = rk.preview([a], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert doc["entries"][0]["status"] == "skipped" and doc["entries"][0]["reason"] == "key_mismatch"
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == [] and sink.public == public


def test_missing_entry_for_listed_key_is_refused(world):
    """키 목록에 있는데 항목이 빠진 미리보기는 일부만 적용하지 않고 전체를 거부한다."""
    store, sink, notices = world
    doc = rk.preview(TARGETS, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    doc["entries"] = doc["entries"][:1]
    with pytest.raises(rk.ReprocessError):
        rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert sink.writes == []


@pytest.mark.parametrize("key", TARGETS)
def test_public_null_field_is_not_silently_removed(world, key):
    """공개본에만 'apply_url: null'처럼 칸이 있으면(로컬은 칸 없음) 공개본 전후에 보이고 그 키는 빼서 칸을 지우지 않는다."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    assert "apply_url" not in notices[key]
    sink.public[nid] = dict(sink.public[nid], apply_url=None)
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "public_differs_outside_preview" and "apply_url" in e["public_changes"]
    rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert "apply_url" in sink.public[nid] and sink.writes == []


@pytest.mark.parametrize("key", TARGETS)
def test_public_without_kept_fields_does_not_gain_them(world, key):
    """공개본에 변경 이력·확인 시각 칸이 없으면 적용 뒤에도 공개본에 새로 만들지 않는다(로컬은 로컬 값 유지)."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    sink.public[nid] = {k: v for k, v in sink.public[nid].items() if k not in ("changed_fields", "last_verified_at")}
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert doc["entries"][0]["status"] == "planned"
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"][0]["status"] == "applied"
    assert "changed_fields" not in sink.public[nid] and "last_verified_at" not in sink.public[nid]
    assert "electronics_hw" not in sink.public[nid]["interest_tags"] and "last_verified_at" in notices[key]


def test_key_without_tag_change_is_not_written(world):
    """꼬리표 세 칸이 그대로인 공고(정상 채용 BD1)는 요약·분석 버전만 바뀌어도 쓰지 않는다(D-075 선별 기준)."""
    store, sink, notices = world
    key = "mjc_www_job:BD1"
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "no_tag_change"
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == []


def test_date_guard_runs_inside_write_transaction(world):
    """마지막 checkpoint 뒤 쓰기 트랜잭션 중에 자정이 지나면 쓰지 않고 멈춘다(재개는 다음 실행이 지금 날짜로 다시 판정)."""
    store, base, notices = world
    key = TARGETS[0]
    nid = notices[key]["notice_id"]
    doc = rk.preview([key], store=store, sink=base, notices=notices, today=TODAY, analyzer=NewRules())
    sink = TxSink(base)
    public = copy.deepcopy(base.public[nid])
    journal = rk.Journal()

    def midnight():
        raise rk.ReprocessError("실행 중 날짜가 바뀌었습니다")

    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(),
                         journal=journal, guard=midnight)
    assert "날짜" in r["stopped"] and r["results"] == [{"key": key, "status": "interrupted"}]
    assert sink.writes == [] and base.public[nid] == public and rk.mark_id(rk.preview_id(doc), nid) not in sink.marks


@pytest.mark.parametrize("key", TARGETS)
def test_public_tags_already_current_is_not_written(world, key):
    """로컬에는 옛 꼬리표가 남았지만 공개본 꼬리표는 이미 새 규칙과 같음: 공개본에서 바뀔 꼬리표가 없으니 쓰지 않는다."""
    store, sink, notices = world
    nid = notices[key]["notice_id"]
    sink.public[nid] = dict(sink.public[nid], interest_tags=[t for t in sink.public[nid]["interest_tags"]
                                                             if t != "electronics_hw"])
    public = copy.deepcopy(sink.public[nid])
    doc = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "public_tags_already_current"
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == [] and sink.public[nid] == public


class NullFieldBeforeCommitSink(TxSink):
    def __init__(self, base, notice_id):
        super().__init__(base)
        self.nid = notice_id

    def commit_notice_ops(self, notice_id, check, ops, mark=None):
        self.public[self.nid] = dict(self.public[self.nid], last_verified_at=None)  # 다른 작성자가 칸을 null로 추가
        return super().commit_notice_ops(notice_id, check, ops, mark=mark)


def test_field_added_as_null_right_before_write_is_held(world):
    """확인 시각 칸이 없던 공개본에 쓰기 직전 'last_verified_at: null'이 생기면 감지해 보류하고 그 칸을 지우지 않는다."""
    store, base, notices = world
    key = TARGETS[0]
    nid = notices[key]["notice_id"]
    base.public[nid] = {k: v for k, v in base.public[nid].items() if k != "last_verified_at"}
    doc = rk.preview([key], store=store, sink=base, notices=notices, today=TODAY, analyzer=NewRules())
    assert doc["entries"][0]["status"] == "planned"
    sink = NullFieldBeforeCommitSink(base, nid)
    r = rk.apply_preview(doc, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    assert r["results"][0]["reason"] == "public_changed_since_preview" and sink.writes == []
    assert "last_verified_at" in base.public[nid] and base.public[nid]["last_verified_at"] is None


def test_new_preview_after_save_failure_skips_already_written_key(world):
    """앞선 실행이 공개본에 쓰고 notices.json 저장만 실패한 뒤 새 미리보기를 만들면, 공개본 꼬리표가 이미 맞으므로 그 키를 빼고
    공개본·완료 표시·로컬 모두 쓰지 않는다."""
    store, base, notices = world
    key = TARGETS[0]
    nid = notices[key]["notice_id"]
    sink = TxSink(base)
    on_disk = copy.deepcopy(notices)

    def blocked():
        raise rk.ReprocessError("notices.json이 실행 중 바뀜")

    first = rk.preview([key], store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules())
    rk.apply_preview(first, store=store, sink=sink, notices=notices, today=TODAY, analyzer=NewRules(), save_notices=blocked)
    assert "electronics_hw" not in base.public[nid]["interest_tags"] and len(sink.marks) == 1
    public, marks, local = copy.deepcopy(base.public[nid]), dict(sink.marks), copy.deepcopy(on_disk[key])
    sink.writes.clear()
    doc = rk.preview([key], store=store, sink=sink, notices=on_disk, today=TODAY, analyzer=NewRules())
    e = doc["entries"][0]
    assert e["status"] == "skipped" and e["reason"] == "public_tags_already_current"
    r = rk.apply_preview(doc, store=store, sink=sink, notices=on_disk, today=TODAY, analyzer=NewRules())
    assert r["results"] == [] and sink.writes == [] and sink.marks == marks
    assert base.public[nid] == public and on_disk[key] == local
