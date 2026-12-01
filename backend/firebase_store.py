"""Firebase Admin 구현: 서버 API(W13)의 저장소·토큰 검증과 게시(W4)의 NoticeSink.

- 로컬: FIRESTORE_EMULATOR_HOST / FIREBASE_AUTH_EMULATOR_HOST가 있으면 에뮬레이터에 붙는다(demo-* 프로젝트).
- Cloud Run: 서비스 계정 기본 인증(ADC)을 쓴다. 키 파일을 저장소에 두지 않는다 (SPEC §10).
컬렉션 이름은 backend/publish 와 firestore.rules 와 같다.
"""
from __future__ import annotations

import os
from datetime import date, datetime

import firebase_admin
from firebase_admin import auth, credentials, firestore
from google.auth.credentials import AnonymousCredentials

from backend.agent.credits import CreditState, Hold, LedgerEntry
from backend.api.deps import Caller
from backend.publish import NOTICES, REPROCESS_MARKS, REVIEW_QUEUE, SAVED, USERS
from backend.collectors.mjc_kakao.inbox import INBOX as KAKAO_INBOX

_PROFILE_FIELDS = ("university_id", "major_id", "grade", "enrollment_status", "interest_ids", "target_role_ids", "updated_at", "agent_consent")


class _EmulatorCredential(credentials.Base):
    """에뮬레이터 전용: 실제 Google 자격 증명 없이 접속한다."""

    def get_credential(self):
        return AnonymousCredentials()


def _using_emulator() -> bool:
    return bool(os.environ.get("FIRESTORE_EMULATOR_HOST") or os.environ.get("FIREBASE_AUTH_EMULATOR_HOST"))


def init_app(project_id: str, name: str = "[DEFAULT]") -> firebase_admin.App:
    try:
        return firebase_admin.get_app(name)
    except ValueError:
        cred = _EmulatorCredential() if _using_emulator() else None  # Cloud Run에서는 서비스 계정 ADC
        return firebase_admin.initialize_app(cred, options={"projectId": project_id}, name=name)


class FirebaseTokenVerifier:
    def __init__(self, app: firebase_admin.App):
        self.app = app

    def verify_caller(self, token: str) -> Caller | None:
        """익명 로그인 토큰(firebase.sign_in_provider == "anonymous")은 게스트로 본다 (D-054)."""
        try:
            claims = auth.verify_id_token(token, app=self.app)
            provider = (claims.get("firebase") or {}).get("sign_in_provider")
            return Caller(claims["uid"], guest=provider == "anonymous")
        except (ValueError, auth.InvalidIdTokenError, auth.ExpiredIdTokenError, auth.RevokedIdTokenError, auth.CertificateFetchError):
            return None


class _Base:
    def __init__(self, app: firebase_admin.App):
        self.db = firestore.client(app)


class FirestoreNotices(_Base):
    """NoticeReader: published 공고만 돌려준다."""

    def get(self, notice_id):
        snap = self.db.collection(NOTICES).document(notice_id).get()
        data = snap.to_dict() if snap.exists else None
        return data if data and data.get("publication_status") == "published" else None

    def list_published(self):
        query = self.db.collection(NOTICES).where(filter=firestore.FieldFilter("publication_status", "==", "published"))
        return [d.to_dict() for d in query.stream()]


class FirestoreProfiles(_Base):
    """users/{uid} 문서에 프로필 필드를 둔다."""

    def get(self, uid):
        snap = self.db.collection(USERS).document(uid).get()
        if not snap.exists:
            return None
        data = snap.to_dict()
        return {k: data[k] for k in _PROFILE_FIELDS if k in data} if "updated_at" in data else None

    def put(self, uid, profile):
        self.db.collection(USERS).document(uid).set(profile)

    def delete(self, uid):
        self.db.collection(USERS).document(uid).delete()


class FirestoreSaved(_Base):
    """users/{uid}/saved/{notice_id}"""

    def _col(self, uid):
        return self.db.collection(USERS).document(uid).collection(SAVED)

    def list(self, uid):
        return sorted((d.to_dict() for d in self._col(uid).stream()), key=lambda s: s["saved_at"], reverse=True)

    def get(self, uid, notice_id):
        snap = self._col(uid).document(notice_id).get()
        return snap.to_dict() if snap.exists else None

    def put(self, uid, saved):
        self._col(uid).document(saved["notice_id"]).set(saved)

    def delete(self, uid, notice_id):
        self._col(uid).document(notice_id).delete()

    def delete_all(self, uid):
        for doc in self._col(uid).list_documents():
            doc.delete()


CREDITS = "credits"  # users/{uid}/credits/state (문서 하나)
AGENT_REPORTS = "agent_reports"  # users/{uid}/agent_reports/{key}. 탈퇴 때 사용자 아래라 지우기 쉽고, 만료 삭제는 collection group 쿼리


def _credit_state_to_dict(state: CreditState) -> dict:
    """datetime·date는 ISO 문자열로 저장한다."""
    return {
        "balance": state.balance,
        "last_charge_date": state.last_charge_date.isoformat(),
        "processed": [{"request_id": rid, "at": at.isoformat()} for rid, at in state.processed],
        "entries": [{"kind": e.kind, "amount": e.amount, "at": e.at.isoformat(), "ref": e.ref} for e in state.entries],
        "holds": [{"request_id": h.request_id, "kind": h.kind, "cost": h.cost, "at": h.at.isoformat()} for h in state.holds],
    }


def _credit_state_from_dict(data: dict) -> CreditState:
    return CreditState(
        balance=data["balance"],
        last_charge_date=date.fromisoformat(data["last_charge_date"]),
        processed=tuple((p["request_id"], datetime.fromisoformat(p["at"])) for p in data.get("processed", [])),
        entries=tuple(
            LedgerEntry(e["kind"], e["amount"], datetime.fromisoformat(e["at"]), e.get("ref")) for e in data.get("entries", [])
        ),
        holds=tuple(
            Hold(h["request_id"], h["kind"], h["cost"], datetime.fromisoformat(h["at"])) for h in data.get("holds", [])
        ),
    )


class FirestoreCredits(_Base):
    """users/{uid}/credits/state. 읽기·계산·쓰기를 트랜잭션 하나로 묶어 동시 요청(연타)을 막는다."""

    def _ref(self, uid):
        return self.db.collection(USERS).document(uid).collection(CREDITS).document("state")

    def update(self, uid, fn):
        ref = self._ref(uid)

        @firestore.transactional
        def run(transaction):
            snap = ref.get(transaction=transaction)
            state = _credit_state_from_dict(snap.to_dict()) if snap.exists else None
            new_state, result = fn(state)  # 트랜잭션이 재시도되면 다시 불리므로 fn은 부작용이 없어야 한다
            transaction.set(ref, _credit_state_to_dict(new_state))
            return result

        return run(self.db.transaction())

    def delete(self, uid):
        self._ref(uid).delete()


class FirestoreReports(_Base):
    """users/{uid}/agent_reports/{key}. created_at·expires_at은 Firestore 시각 값으로 저장한다(범위 쿼리용)."""

    def _col(self, uid):
        return self.db.collection(USERS).document(uid).collection(AGENT_REPORTS)

    def put(self, uid, doc):
        self._col(uid).document(doc["key"]).set(doc)

    def get_by_key(self, uid, key):
        snap = self._col(uid).document(key).get()
        return snap.to_dict() if snap.exists else None

    def latest_for_notice(self, uid, notice_id, now):
        # 한 공고에 저장본은 몇 개뿐이라 등호 조건 하나로 읽고 만료·최신은 여기서 가린다(복합 색인 불필요)
        query = self._col(uid).where(filter=firestore.FieldFilter("notice_id", "==", notice_id))
        live = [d for d in (s.to_dict() for s in query.stream()) if d["expires_at"] > now]
        return max(live, key=lambda d: d["created_at"], default=None)

    def delete_all(self, uid):
        for doc in self._col(uid).list_documents():
            doc.delete()

    def delete_expired(self, now):
        # collection group 쿼리: expires_at 단일 필드 색인을 컬렉션 그룹 범위로 켜 두어야 한다(배포 때 설정)
        query = self.db.collection_group(AGENT_REPORTS).where(filter=firestore.FieldFilter("expires_at", "<=", now))
        removed = 0
        for snap in query.stream():
            snap.reference.delete()
            removed += 1
        return removed


SHARED_NOTICES = "shared_notices"  # users/{uid}/shared_notices/{id}. 클라이언트 접근은 보안 규칙의 기본값으로 막힌다 (D-058)


class FirestoreSharedNotices(_Base):
    """사용자가 카카오톡에서 넘긴 공고. 가린 본문·분석 결과를 본인 경로 아래에만 둔다."""

    def _col(self, uid):
        return self.db.collection(USERS).document(uid).collection(SHARED_NOTICES)

    def put(self, uid, doc):
        self._col(uid).document(doc["id"]).set(doc)

    def list(self, uid):
        query = self._col(uid).order_by("created_at", direction=firestore.Query.DESCENDING).limit(50)
        return [d.to_dict() for d in query.stream()]

    def count_since(self, uid, since_iso):
        query = self._col(uid).where(filter=firestore.FieldFilter("created_at", ">=", since_iso))
        return sum(1 for _ in query.stream())

    def delete(self, uid, share_id):
        self._col(uid).document(share_id).delete()

    def delete_all(self, uid):
        for doc in self._col(uid).list_documents():
            doc.delete()


SPEND_COLLECTION = "ops"  # ops/llm_spend_YYYY-MM. 사용자 데이터와 분리한 운영용 문서(보안 규칙 기본값으로 클라이언트 접근 차단)


def _spend_doc_id(month: str) -> str:
    return f"llm_spend_{month}"


class FirestoreSpend(_Base):
    """월별 LLM 비용 누적(원). Increment로 더해 동시 호출에도 값이 유실되지 않는다."""

    def _ref(self, month):
        return self.db.collection(SPEND_COLLECTION).document(_spend_doc_id(month))

    def add(self, month, krw):
        self._ref(month).set({"month": month, "krw": firestore.Increment(krw)}, merge=True)

    def get(self, month):
        snap = self._ref(month).get()
        data = snap.to_dict() if snap.exists else None
        value = (data or {}).get("krw", 0)
        return float(value) if isinstance(value, (int, float)) else 0.0


class FirestoreSink(_Base):
    """NoticeSink: 공개 공고와 검토 대기."""

    def get_public(self, notice_id):
        snap = self.db.collection(NOTICES).document(notice_id).get()
        return snap.to_dict() if snap.exists else None

    def put_public(self, notice):
        self.db.collection(NOTICES).document(notice["notice_id"]).set(notice)

    def delete_public(self, notice_id):
        self.db.collection(NOTICES).document(notice_id).delete()

    def touch_public(self, notice_id, fields):
        if "poster_url" in fields and fields["poster_url"] is None:
            fields = dict(fields, poster_url=firestore.DELETE_FIELD)
        self.db.collection(NOTICES).document(notice_id).update(fields)

    def put_review(self, notice, issues):
        self.db.collection(REVIEW_QUEUE).document(notice["notice_id"]).set({"notice": notice, "issues": issues})

    def delete_review(self, notice_id):
        self.db.collection(REVIEW_QUEUE).document(notice_id).delete()

    def commit_notice_ops(self, notice_id, check, ops, mark: tuple[str, dict] | None = None) -> bool:
        """한 공고의 쓰기 묶음을 트랜잭션 하나로: 공개본을 읽어 check(공개본 또는 None)가 참일 때만 ops를 모두 쓴다.

        선별 재처리(reprocess_keys)용. 확인과 쓰기 사이에 다른 실행이 공개본을 바꾸면 Firestore가 트랜잭션을 다시 돌려
        check를 다시 본다. ops는 같은 공고에 대한 put_public·delete_public·touch_public·put_review·delete_review 기록이다.
        mark=(문서 ID, 내용)이면 같은 트랜잭션에서 reprocess_marks에 완료 표시를 남긴다(쓰기와 표시가 함께 되거나 둘 다 안 됨).
        """
        public = self.db.collection(NOTICES).document(notice_id)
        review = self.db.collection(REVIEW_QUEUE).document(notice_id)

        @firestore.transactional
        def run(transaction):
            snap = public.get(transaction=transaction)
            if not check(snap.to_dict() if snap.exists else None):
                return False
            for op in ops:
                kind = op["op"]
                if op["notice_id"] != notice_id:
                    raise ValueError("다른 공고의 쓰기")
                if kind == "put_public":
                    transaction.set(public, op["notice"])
                elif kind == "delete_public":
                    transaction.delete(public)
                elif kind == "touch_public":
                    fields = op["fields"]
                    if "poster_url" in fields and fields["poster_url"] is None:
                        fields = dict(fields, poster_url=firestore.DELETE_FIELD)
                    transaction.update(public, fields)
                elif kind == "put_review":
                    transaction.set(review, {"notice": op["notice"], "issues": op["issues"]})
                elif kind == "delete_review":
                    transaction.delete(review)
                else:
                    raise ValueError(kind)
            if mark is not None:
                transaction.set(self.db.collection(REPROCESS_MARKS).document(mark[0]), mark[1])
            return True

        return run(self.db.transaction())

    def get_reprocess_mark(self, mark_id):
        snap = self.db.collection(REPROCESS_MARKS).document(mark_id).get()
        return snap.to_dict() if snap.exists else None


class FirestoreKakaoInbox(_Base):
    """팀장 폰 수집기가 올린 알림톡 받은편지함 (D-036). 클라이언트 접근은 보안 규칙의 기본값으로 막힌다."""

    def put(self, doc_id, doc):
        from google.api_core.exceptions import AlreadyExists, Conflict

        try:
            self.db.collection(KAKAO_INBOX).document(doc_id).create(doc)  # 같은 알림을 다시 올리면 처음 것을 둔다
        except (AlreadyExists, Conflict):
            return False
        return True

    def list(self):
        return [snap.to_dict() for snap in self.db.collection(KAKAO_INBOX).stream()]
