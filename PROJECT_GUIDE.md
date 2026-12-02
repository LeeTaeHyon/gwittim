# 귀띔 프로젝트 안내서

- 작성일: 2026-11-25 (main `ed0778e` 기준)
- 목적: 코드를 처음 보는 사람이 서비스의 목적, 데이터 흐름, 핵심 규칙, 조심할 곳을 빠르게 잡도록 정리
- 근거: 실제 코드에 구현된 내용만 적음. 목표 동작의 기준 문서는 [SPEC.md](SPEC.md)
- 읽은 범위: SPEC, 백엔드의 수집·분석·게시·추천·API·크레딧 코드, 보안 규칙, 앱의 데이터 계층
- 읽지 않은 범위: 앱 화면 코드(`apps/mobile/lib/ui/`), 수집기별 파서, 외부 공고 찾기 내부

## 1. 한 줄 요약 및 기술 지도

### 무엇을 하는 서비스인가

- 학교 게시판·카카오톡 알림톡·공모전 사이트에 흩어진 공고를 대신 모아 주는 안드로이드 앱
- 학생이 학교·학과·학년·관심사를 넣으면 "지원할 수 있는지"와 "관심사에 맞는지"를 계산해 맞는 공고부터 표시
- 마음에 드는 공고는 저장해 마감까지 챙기고, 크레딧을 써서 AI 상세 분석과 외부 공고 찾기를 받음

### 폴더 구조

| 폴더 | 역할 |
|---|---|
| `apps/mobile/` | Flutter 안드로이드 앱 |
| `backend/collectors/` | 출처별 수집기와 공통 파이프라인(중복·변경 판정) |
| `backend/analysis/` | 공고 구조화(규칙 + 로컬 LLM)와 검증 |
| `backend/publish/` | 검증 통과 공고를 공개 저장소에 반영 |
| `backend/recommendation/` | 지원 조건 판정, 추천 점수, 정렬 |
| `backend/api/` | 앱이 부르는 서버 API (FastAPI, Cloud Run) |
| `backend/agent/` | AI 상세 분석, 외부 공고 찾기, 크레딧 |
| `backend/classifier/` | 알림톡 분류 모델 |
| `contracts/` | 모든 데이터의 모양을 정한 규격서(JSON Schema)와 공통 사전 |
| `fixtures/` | 규격 검증용 샘플 |
| `scripts/` | 팀장 PC 정기 배치 실행 스크립트 |
| `tools/` | 평가·정리용 도구 |
| `docs/` | 결정 기록, 인수인계, 명세 |

### 데이터 흐름

```mermaid
flowchart LR
  subgraph PC["팀장 PC 배치 (scripts/run_batch.ps1)"]
    C["수집기 backend/collectors<br/>명지·숭의 게시판, 위비티, 콘테스트코리아, 알림톡"]
    P["중복·변경 판정<br/>collectors/common/pipeline.py"]
    A["분석·검증 backend/analysis<br/>규칙 + 로컬 LLM(Ollama)"]
    PUB["게시 backend/publish"]
    C --> P --> A --> PUB
  end
  PUB -->|통과| N[("Firestore notices")]
  PUB -->|검증 실패| R[("review_queue (비공개)")]
  Phone["팀장 폰 알림톡 수집"] -->|수집 토큰| API
  API -->|받은편지함| K[("kakao_inbox")] --> C
  subgraph Server["Cloud Run 서버 (backend/api)"]
    API["FastAPI app.py"]
    REC["추천·조건 판정<br/>backend/recommendation"]
    AG["상세 분석·크레딧<br/>backend/agent"]
    API --> REC
    API --> AG
  end
  N --> API
  API <--> U[("Firestore users/{uid}<br/>프로필·저장·크레딧·리포트")]
  App["Flutter 앱 apps/mobile"] <-->|로그인 토큰 + HTTP| API
  App --- L["기기 저장: 신청 진행 상태 등"]
```

- 공고는 PC 배치가 쓰고, 앱은 서버 API를 통해서만 읽음. 앱 코드에 Firestore 직접 접근 없음
- 배치 순서: 명지 게시판 → 숭의 공지 → 교외 공모전 → 알림톡. 알림톡은 게시판 공고와 짝을 찾으므로 마지막
- 서버는 공개 공고 목록을 5분간 기억해 두고 재사용(Firestore 읽기 비용 절감)
- `contracts/`는 배치와 서버가 실제 검사에 쓰는 파일

## 2. 핵심 데이터 모델

| 데이터 | 위치 | 비유 |
|---|---|---|
| RawNotice | 팀장 PC `data/local/pipeline/records.json` | 게시판에서 떼어 온 전단지 원본. 버전 번호와 "원문이 연속 몇 번 안 보였는지"가 함께 기록됨 |
| Notice | Firestore `notices/{notice_id}` | 원본을 읽고 정리한 안내 카드: 분류, 관심사 꼬리표, 마감일, 지원 조건, 상태(open / closed / unknown / removed) |
| UserProfile | Firestore `users/{uid}` | 학생이 직접 쓴 자기소개 카드: 학교, 학과, 학년, 재학 상태, 관심사, 희망 직무, AI 동의 기록 |
| SavedNotice | Firestore `users/{uid}/saved/{notice_id}` | 책갈피. 저장 당시의 공고 버전과 마감일 사본을 함께 보관 |
| Credits | Firestore `users/{uid}/credits/state` | 쿠폰 지갑: 잔액, 사용 내역, 처리 중이라 잡아 둔 쿠폰 |

그 밖의 저장 위치:

- `users/{uid}/agent_reports/{key}`: 받은 AI 상세 분석 저장본
- `review_queue/{notice_id}`: 검증에 실패한 공고(앱에 보이지 않음)
- `kakao_inbox`: 팀장 폰이 올린 알림톡 받은편지함
- `ops/llm_spend_YYYY-MM`: 월별 AI 비용 누적(원)
- 기기(SharedPreferences): 신청 진행 상태, 브리핑 표시 기록, 화면 테마 등

### 연결 관계

- RawNotice → Notice: `출처 ID:공고 ID`가 열쇠, 이 열쇠를 해시한 값이 `notice_id`
- Notice ↔ 저장·리포트·크레딧 내역: 모두 `notice_id`로 공고를 가리킴
- Notice ↔ UserProfile: 직접 연결 없음. 요청 때마다 서버가 둘을 비교해 추천 결과를 만들고, 결과는 저장하지 않음
- 사용자 ID는 로그인 토큰에서만 얻음. 요청 본문의 사용자 ID는 받지 않음

### 접근 권한 (`firestore.rules`)

- 공개 공고: 로그인 사용자 읽기만
- 프로필·저장: 본인 읽기만
- 쓰기: 모든 컬렉션에서 클라이언트 금지, 서버만
- 그 외 전부: 클라이언트 접근 금지

## 3. 핵심 비즈니스 규칙 5가지

### 3.1 지원 자격은 3단계로 판정

- 위치: `backend/recommendation/eligibility.py`
- 조건 하나라도 확실히 안 맞으면 "미충족"
- 모르는 것이 하나라도 있으면 "확인 필요" (프로필 미입력, 해석 못 한 조건, 불완전한 추출, 조건을 못 찾음)
- 전부 확인되고 맞을 때만 "충족"
- 이유: 지원 못 하는 공고를 "가능"이라고 알려 주는 것이 가장 큰 사고

### 3.2 추천 점수는 가중 평균

- 위치: `backend/recommendation/scoring.py`, `config.py`
- 가중치: 관심사 40, 직무 35, 학과 통계 20, 전공 15, 마감 시기 10
- 마감 시기 값: 0~14일 1.0, 15~30일 0.6, 31일 이상 0.3
- 평가할 수 없는 항목은 분모에서 제외 → 프로필을 덜 채운 학생이 불리해지지 않음
- 예외: 학생이 관심사·직무를 골랐는데 공고에 그 꼬리표가 없으면 0점, 마감일 없는 공고의 시기 점수도 0점
- 관심사·직무·전공을 하나도 안 넣었으면 점수 없이 최신순
- 이유: 정보가 없는 공고가 정보가 확인된 공고보다 위로 올라가는 것을 막음

### 3.3 추천에서 빼는 공고

- 위치: `backend/recommendation/ranking.py`
- 끝남·삭제됨·검토 대기 공고
- 행정 공지(교직원 채용, 시설 안내 등)
- 마감일을 모른 채 게시 60일이 지난 공고
- 자격 미충족 공고
- 다른 학교의 학교 공지. 학교를 안 고른 학생은 교외 공고만 봄
- 이유: 남의 학교 공지나 이미 끝난 공고는 학생에게 소음

### 3.4 근거가 원문에 없으면 공개하지 않음

- 위치: `backend/analysis/notice.py`, `backend/publish/publisher.py`, `backend/collectors/common/pipeline.py`
- 분석이 뽑은 날짜·조건의 근거 문구가 원문에 실제로 있어야 함
- 신청 시작이 마감보다 늦거나, 마감 연도가 게시 연도와 맞지 않으면 실패
- 하나라도 걸리면 공개본을 내리고 검토 대기로 보냄
- 삭제는 원문이 서로 다른 실행에서 연속 3번 없을 때만 확정. 일시 오류는 횟수에 넣지 않음
- 같은 원문·같은 분석기 버전이면 이전 분석을 재사용
- 이유: AI가 지어낸 마감일이나, 접속 장애 한 번으로 공고가 사라지는 일을 막음

### 3.5 크레딧은 잡아 두고, 성공해야 차감

- 위치: `backend/agent/credits.py`, `backend/agent/service.py`
- 지급: 가입 5개(게스트 3개), 매일 1개 충전(게스트 없음), 최대 5개
- 사용: 상세 분석 1개, 외부 공고 찾기 2개
- AI를 부르기 전에 잡아 두고, 실패하면 돌려줌. 10분 넘게 잡혀 있으면 자동 환불
- 같은 요청 번호는 두 번 차감하지 않음
- 월 AI 비용이 상한(기본 30,000원)에 닿으면 새 분석을 막음. 저장본 재사용은 상한과 무관
- 동의 기록이 없으면 분석 거절. 동의를 철회하면 저장된 리포트 모두 삭제
- 이유: 실패나 연타로 학생이 크레딧을 잃지 않게 하고, 팀의 AI 비용이 터지지 않게 함

## 4. 가장 위험한 파일 3개

### 4.1 `backend/collectors/common/identity.py` — 공고의 주민등록번호를 만드는 곳

- 열쇠 만드는 방식을 바꾸면 모든 공고가 "새 공고"가 되어 `notice_id`가 전부 바뀜
- 그 결과 학생들의 저장 목록과 리포트가 가리키는 공고가 사라짐
- 해시 계산을 바꾸면 모든 공고가 "변경됨"이 되어 전부 다시 분석됨

### 4.2 `contracts/notice.schema.json` (짝: `backend/publish/publisher.py`) — 공개 여부를 가르는 문

- 게시 단계가 이 규격으로 공고를 검사하고, 어긋나면 공개본을 지움
- 규격을 조금만 엄격하게 바꿔도 다음 배치에서 기존 공고가 앱에서 한꺼번에 내려갈 수 있음
- 앱의 `apps/mobile/lib/data/models.dart`도 같은 모양을 읽으므로 필드 이름이 바뀌면 화면이 깨짐
- 변경 절차는 [AGENTS.md](AGENTS.md) §3 공통 계약 변경 절차를 따름

### 4.3 `backend/recommendation/eligibility.py` — 51줄이지만 세 기능이 함께 쓰는 판정 함수

- 추천 목록, AI 상세 분석, 외부 공고 찾기가 모두 이 함수의 결과를 씀
- 조건 한 줄을 잘못 고치면 "지원 불가"가 "가능"으로 바뀌어 세 곳에 동시에 나감

### 다음 후보

- `backend/agent/credits.py`와 `backend/firebase_store.py`의 크레딧 저장 형식: 저장된 지갑 모양과 맞지 않게 바꾸면 기존 사용자의 크레딧을 읽지 못함
- `backend/analysis/rules.py`의 `ANALYSIS_VERSION`: 올리면 모든 공고를 다시 분석함
- `backend/recommendation/config.py`: 가중치·제외 기준을 바꾸면 모든 학생의 추천 순서가 바뀜. 바꿀 때 `RANKING_VERSION`을 함께 올림
