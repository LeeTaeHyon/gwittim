# 공고 1건 지원 조건 판정 명세 (어느 경로로 열어도 같은 판정)

- 작성일: 2026-12-01 (Asia/Seoul), 같은 날 팀장 검토 반영(버전 일치·판정 대기 한도)
- 근거: 2026-12-01 UI 점검 1순위, 같은 날 팀장 결정("서버에 1건 판정 API"), [묶음 명세](ux-feedback-1201-spec.md) §A
- 상태: 명세만 작성. 구현 전. 이번 주 작업 중 **가장 먼저** 시작합니다(묶음 명세 §0.2).
- 공통 계약 변경(AGENTS.md §3): 앱·서버 인터페이스에 읽기 전용 경로 하나를 더한다. 팀장 승인 2026-12-01
- 이후 변경(2026-12-03, 팀장 승인): 응답에 선택 필드 `reason_codes`(추천 목록과 같은 계산)를 더함. 점수는 계속 없음. 1차 사용성 시험 반영 작업 D

## 0. 이 문서를 받은 에이전트에게

- 작업 폴더: 최신 `origin/main`에서 새로 만든 worktree `.claude/worktrees/eligibility-anywhere`, 브랜치 `feat/eligibility-anywhere`. 메인 폴더와 다른 worktree는 고치지 않습니다.
- 먼저 읽을 것: [AGENTS.md](../AGENTS.md), [SPEC.md](../SPEC.md) §5·§7, [contracts/README.md](../contracts/README.md), `contracts/recommendation_item.schema.json`, `backend/api/app.py`, `backend/recommendation/ranking.py`·`eligibility.py`, `apps/mobile/lib/data/models.dart`(`Recommendation`, `SharedNoticeItem.asRecommendation`), `repository.dart`·`api_repository.dart`·`cached_repository.dart`·`application_case.dart`(`CaseTrackingRepository`), `apps/mobile/lib/ui/report_screen.dart`.
- 커밋·푸시·PR·서버 배포는 하지 않습니다. worktree 폴더도 지우지 않습니다.
- 이 문서에 없는 것은 임의로 정하지 말고 보고에 '정하지 못한 것'으로 적습니다.

## 1. 문제

- 공고 리포트(`ReportScreen`)는 판정을 직접 받지 않고, 들어온 목록이 넘긴 `recommendation`만 씁니다.
- 홈·공고 탭에서 열면 판정이 있고, 저장함·달력(추천 목록에 없는 저장 공고)·관련 공고·알림에서 열면 없습니다.
- 판정이 없으면 결론 카드의 '조건' 줄이 빠지고, 체크리스트는 공고 원문 근거만 남깁니다('프로필 미입력' 같은 이유가 사라짐).
- 재현 기록: 2026-12-01 **Android 에뮬레이터에서 AI가 1회 점검**(게스트·프로필 미입력, 실제 학생 테스트 아님). 위비티 'HJC 헬멧 그래픽 디자인 공모전 2026'
  - 공고 탭에서 처음 열기: '확인 필요 1개 · 재학 상태', 체크리스트 '재학 상태 · 프로필 미입력'
  - 저장한 뒤 저장함에서 다시 열기: 조건 줄 없음, 체크리스트는 원문 근거만
- 앱에서 받아 둔 추천 목록(최대 50건)에서 찾는 방법은 50건에 들지 않는 공고가 그대로 남아 쓰지 않습니다.
- 이와 별개로, 지금도 판정과 공고 본문의 버전을 맞춰 보지 않습니다. 목록 응답(5분 캐시)의 판정이 조건 수정 전 버전이면 새 본문 옆에 이전 판정이 보일 수 있습니다(§4.3).

## 2. 목표

- 같은 프로필과 같은 공고 버전이면 어느 경로로 열어도 리포트의 결론 카드 '조건' 줄과 체크리스트가 같습니다.
- 화면에 보이는 판정은 언제나 화면에 보이는 공고 본문과 같은 버전입니다.
- 판정 응답이 늦어도 공고 본문과 원문 버튼은 기다리지 않고 쓸 수 있습니다.

## 3. 서버

### 3.1 경로

`GET /v1/notices/{notice_id}/eligibility` (논리 이름 `get_notice_eligibility`)

- 인증: 다른 사용자 경로와 같은 `current_uid`(게스트 포함)
- 공고: `deps.notices.get(notice_id)`. 없으면 `not_found`
- 프로필: `deps.profiles.get(uid) or _empty_profile()`(추천 목록과 같음)
- 판정: `evaluate(notice["eligibility"], profile)`를 그대로 부릅니다. 판정 함수를 새로 만들거나 고치지 않습니다.
- 추천 제외 규칙(마감 지남, 학교 출처 숨김, `not_met` 제외, 행정 공지, 오래된 마감 미상)은 적용하지 않습니다. 판정만 돌려줍니다. `not_met`이면 그대로 `not_met`입니다.
- `notice_version`은 판정에 쓴 공고 문서의 `notice_version`입니다(같은 읽기에서 꺼냄).
- 응답(200)

```json
{
  "notice_id": "…",
  "notice_version": 3,
  "eligibility_status": "needs_check",
  "condition_results": [ … ],
  "generated_at": "2026-12-01T00:00:00Z",
  "ranking_version": "rank-0.8"
}
```

- 점수·추천 이유(`score`, `reason_codes`)는 넣지 않습니다. 이 경로는 추천이 아니라 판정입니다.
- 서버에 아무것도 저장하지 않습니다. 로그에 프로필 값을 남기지 않습니다.

### 3.2 계약·문서

- `contracts/notice_eligibility_response.schema.json` 새로 만듦. 필드는 §3.1 여섯 개, 모두 필수, `additionalProperties: false`. `condition_results`의 항목은 `recommendation_item.schema.json#/$defs/condition_result`를 참조하고, `notice_version`·`eligibility_status`·`generated_at`·`ranking_version` 규칙도 그 스키마와 같게 둡니다.
- `fixtures/valid/notice_eligibility_response/`에 정상 예 2개(프로필 미입력 `needs_check`, 조건 충족 `met`), `fixtures/invalid/`에 비정상 예 2개 이상(`score` 같은 추가 필드, `notice_version` 빠짐). 폴더 규칙은 `contracts/README.md`를 따릅니다.
- `contracts/README.md` 스키마 목록에 한 줄.
- `SPEC.md` §7 표 `get_notice` 아래에 한 줄
  - `get_notice_eligibility | 인증 사용자, notice_id | 내 프로필 기준 지원 조건 판정(eligibility_status, condition_results, notice_version, generated_at, ranking_version) 또는 not_found. 추천 제외 규칙은 적용하지 않고 판정만 한다. 앱은 공고 본문과 notice_version이 같을 때만 판정을 보인다(D-0xx)`
- `docs/decisions.md` 맨 끝에 새 결정(다음 빈 번호. 지금 기준 D-073, 열린 PR과 겹치면 다시 매김)
  - 제목: 리포트는 어느 경로로 열어도 같은 지원 조건 판정 (2026-12-01)
  - 상태: 팀장 결정(팀원 확인 전)
  - 근거: 2026-12-01 UI 점검 1순위(에뮬레이터 AI 점검 1회)
  - 결정: §3.1 경로, §4 앱 동작(버전 일치, 판정 대기 한도 포함)
  - 생산자·소비자: 서버 API(`backend/api`), 계약·fixtures, 앱(모델·저장소·리포트). 수집·분석·추천 순위·`rules.py`는 바뀌지 않음
  - 호환: 경로 추가만. 기존 응답은 그대로. 새 서버 배포 전 앱은 이 경로가 `not_found`여도 지금처럼 판정 없이 보임(§4.6). 앱 `Recommendation`이 `notice_version`을 읽게 되지만 서버는 이미 보내고 있음
  - 역할 표: 팀장 결정 2026-12-01, 구현은 AI 에이전트, 팀원 검토 전
- `schema_version`은 올리지 않습니다(기존 스키마 변경 없음).

## 4. 앱

### 4.1 모델·저장소

- `Recommendation`에 `noticeVersion`(`int?`)을 더하고 `notice_version`에서 읽습니다. 목록 응답·새 경로 모두 이 값을 가집니다. 값이 없는 응답(옛 샘플 등)은 `null`.
- `SharedNoticeItem.asRecommendation`은 `noticeVersion: notice.summary.noticeVersion`을 넣습니다(같은 응답에서 온 판정).
- `NoticeRepository`에 `Future<Recommendation?> getEligibility(String noticeId)`를 더합니다.
  - 돌려주는 `Recommendation`은 `score: null`, `reasonCodes: const []`, 서버의 `notice_version`·`eligibility_status`·`condition_results`입니다. 리포트가 이미 `Recommendation`을 받으므로 새 모델을 만들지 않습니다.
  - 공고가 없거나(`not_found`) 받지 못하면(`unavailable`, 시간 초과 등) `null`. 오류를 화면에 띄우지 않습니다.
- `ApiNoticeRepository`: §3.1 경로. **요청 제한은 8초**(`_send`의 `wait`. 일반 요청 15초와 따로). `not_found`는 `null`(`_orNullIfNotFound`).
- `CachedNoticeRepository`: 키 `eligibility:<id>`로 다른 응답과 같이 남깁니다. `updateProfile`이면 `eligibility:`로 시작하는 키를 모두 버립니다. `forget()`은 지금처럼 전부 버립니다. 버전이 어긋났을 때 한 공고의 `notice:<id>`·`eligibility:<id>`만 버리는 메서드(예: `forgetNotice(id)`)를 더하고, `forgetCached`처럼 감싼 저장소 안쪽까지 전합니다.
- `CaseTrackingRepository`: 안쪽 저장소에 넘기고, 받은 판정을 `_lastStatus[noticeId]`에도 적습니다(저장 경로와 상관없이 지원 건에 판정이 남게).
- `SampleNoticeRepository`: 샘플 추천 파일에서 같은 공고를 찾아 그 판정을 돌려주고, 없으면 `null`.
- 테스트의 가짜 저장소(`FakeInner`, `FailingRepository`, `FakeCaseRepository`, `SavedRepository`)에 `null`을 돌려주는 구현을 더합니다.

### 4.2 판정 고르기

- 후보 순서: `widget.recommendation`(목록에서 넘김) → `widget.shared?.asRecommendation`(넘긴 공고) → `getEligibility`로 받은 판정.
- 후보는 §4.3 버전 검사를 통과해야 씁니다. 목록에서 넘긴 판정이 버전 검사에서 떨어지면 `getEligibility`로 넘어갑니다.
- 넘긴 공고(`shared`)는 서버에 판정을 다시 묻지 않습니다.
- 고른 판정은 결론 카드(`_Verdict`), 체크리스트(`checklistRows`, `_Checklist`), 원문 버튼 이름('확인하기'/'보기'), 상세 분석 기다리는 화면의 조건 이름(`readingHints`), 상세 분석 리포트의 `eligibilityStatus`에 모두 같은 값으로 씁니다. 지금 `widget.recommendation`을 직접 읽는 곳을 모두 고른 판정으로 바꿉니다.
- 추천 이유(`_Reasons`)는 목록에서 넘긴 판정이 버전 검사를 통과했을 때만 그립니다.
- `checklistRows` 위 주석의 '추천을 거치지 않고 들어오면(저장 목록) 판정 없이' 문장을 새 동작에 맞게 고칩니다.

### 4.3 공고와 판정의 버전 일치

- **판정은 `recommendation.noticeVersion == notice.summary.noticeVersion`일 때만 보입니다.** 목록에서 넘긴 판정, 캐시에서 온 판정, 새로 받은 판정 모두 같습니다. `noticeVersion`이 `null`인 판정은 어긋난 것으로 봅니다(넘긴 공고 제외).
- 받은 판정(`getEligibility`)이 공고와 어긋나면: 그 공고의 `notice:<id>`·`eligibility:<id>` 캐시를 버리고 **공고와 판정을 한 번만** 다시 받습니다. 그래도 어긋나면 판정 없이(지금 화면) 보이고 오류 문구는 띄우지 않습니다. 무한 반복하지 않습니다.
- 공고 본문이 다시 받은 새 버전으로 바뀌면 화면 전체가 새 본문으로 그려집니다(본문과 판정이 다른 버전으로 섞이지 않게).
- 목록 화면(홈·공고 탭)의 판정 표시는 이번에 바꾸지 않습니다. 이 검사는 리포트에만 둡니다.

### 4.4 판정이 느릴 때: 대기 한도

- `getNotice`와 `getEligibility`(필요할 때)를 **함께** 시작합니다.
- **첫 그림 대기 한도: 공고 응답이 온 뒤 최대 1.5초.** 그 안에 판정이 오면(또는 실패가 확정되면) 한 번에 그립니다.
- 1.5초가 지나도 판정이 안 오면 공고 본문을 먼저 그립니다. 본문·포스터·원문 버튼·저장 버튼·상세 분석 버튼은 바로 쓸 수 있습니다.
  - 결론 카드의 '조건' 줄 자리와 '지원 전 체크리스트' 자리는 같은 높이의 자리표시(기존 스켈레톤 모양)로 둡니다. 원문 근거만 있는 체크리스트를 먼저 그렸다가 바꾸지 않습니다.
  - 원문 버튼 이름은 판정이 오기 전에는 '보기'이고, `needs_check` 판정이 오면 '확인하기'로 바뀝니다.
  - 판정이 오면 자리표시를 판정으로 바꿉니다. 실패·8초 초과·`null`이면 자리표시를 지금의 판정 없는 체크리스트로 바꿉니다. 오류 알림은 없습니다.
- 바로 실패하는 경우(`not_found`·`unavailable`이 1.5초 안에 옴)는 기다리지 않고 판정 없는 화면을 바로 그립니다.
- 공고 응답 자체는 지금 규칙(15초, 실패 시 오류 화면·다시 시도) 그대로입니다. 다시 시도도 같은 방식으로 둘 다 받습니다.
- 숫자(1.5초, 8초)는 상수 하나씩으로 두고 주석에 이 명세를 적습니다.

### 4.5 바꾸지 않는 것

- 판정 규칙, 체크리스트 줄 모양·순서·문구, 결론 카드 모양
- 저장함·달력·홈 목록 화면, 추천 목록 요청 횟수

### 4.6 새 서버 배포 전

앱이 먼저 깔리고 서버가 옛 버전이면 새 경로는 `not_found`입니다. 이때 `null`로 보고 지금 화면 그대로 둡니다(바로 실패 경로, 기다림 없음). 오류 알림·다시 시도 버튼을 띄우지 않습니다.

## 5. 테스트

**서버** (`backend/api/tests/`)
- 프로필 없는 사용자: 학적 조건 공고 → `needs_check`, 해당 줄 `unknown_reason: profile_missing`
- 프로필 있는 사용자: 같은 공고 → 추천 목록 응답의 같은 공고 판정과 `notice_version`·`eligibility_status`·`condition_results`가 같다
- 공고 조건을 고쳐 `notice_version`이 오른 뒤 부르면 새 버전과 새 판정을 돌려준다
- 추천에서 빠지는 공고(마감 지남, 다른 학교 출처, `not_met`)도 판정을 돌려준다
- 없는 공고 → `not_found`. 응답이 새 스키마를 통과한다

**앱: 저장소**
- `Recommendation.fromJson`이 `notice_version`을 읽는다. 없으면 `null`
- `ApiNoticeRepository.getEligibility`: 200 → 판정, 404 → `null`, 503 → `null`, 8초 넘김 → `null`
- `CachedNoticeRepository`: 두 번 불러도 한 번 요청, 프로필을 고치면 다시 요청, 한 공고 버리기는 그 공고의 두 키만 버린다

**앱: 리포트 — 같은 판정**
- 저장함 경로(`recommendation` 없이 열기): 받은 판정으로 결론 카드 '확인 필요 1개 · 재학 상태'와 체크리스트 '프로필 미입력'이 보인다
- 같은 공고를 목록 판정으로 연 화면과 받은 판정으로 연 화면의 체크리스트 줄이 같다
- 목록에서 넘긴 판정(버전 같음)이 있으면 `getEligibility`를 부르지 않는다. 넘긴 공고도 부르지 않는다

**앱: 리포트 — 버전 일치**
- 목록 판정 v1 + 공고 v2(조건 수정 뒤 저장함에서 다시 열기): v1 판정을 보이지 않고 `getEligibility`의 v2 판정을 보인다
- 캐시 판정 v1 + 공고 v2: 두 캐시를 버리고 한 번 다시 받아 v2 판정을 보인다. 다시 받는 횟수는 1번
- 다시 받아도 어긋남: 판정 없는 화면, 오류 문구 없음, 더 부르지 않음
- `noticeVersion`이 `null`인 목록 판정은 쓰지 않는다

**앱: 리포트 — 대기 한도** (가짜 저장소 + `Completer`, `tester.pump(Duration)`로 시간을 움직임)
- 판정이 1.5초 안에 옴: 스켈레톤 다음 한 번에 판정 있는 화면, 자리표시 없음
- 판정이 늦음(예: 5초): 공고 응답 + 1.5초에 본문·원문 버튼이 보이고 누를 수 있다, 조건 줄·체크리스트는 자리표시, 5초에 판정으로 바뀐다
- 판정이 8초를 넘김: 자리표시가 판정 없는 체크리스트로 바뀐다, 오류 문구 없음
- 판정이 바로 실패(404·503): 공고 응답 직후 기다림 없이 판정 없는 화면
- 자리표시 상태에서도 화면 읽기 순서가 깨지지 않는다
- `text_scale_test.dart`, `theme_test.dart` 그대로 통과

## 6. 검증 절차

1. 저장소 루트: `uv run pytest -q -p no:cacheprovider` → 전부 통과, 건수 기록
2. `uv run python tools/validate_contracts.py` → 스키마·정상·비정상 수 기록
3. `apps/mobile`: `flutter analyze --no-pub` 문제 0개, `flutter test --no-pub` 전부 통과, 건수 기록
4. 호환성: 새 경로가 없는 서버(옛 서버 흉내: 경로가 404)로 리포트를 여는 테스트가 §4.6대로 지나간다
5. 로컬 서버 + 에뮬레이터(가능하면): 프로필 없는 계정으로 공고 탭에서 공고 저장 → 저장함에서 다시 열기 → 결론 카드와 체크리스트가 처음 연 화면과 같은지. 못 하면 '미실행'과 이유
6. 서버 배포·APK 설치는 하지 않습니다(팀장 지시 때 따로).

## 7. 완료 기준

- §5 테스트가 있고 통과한다
- 어느 경로로 열어도 같은 판정이 보인다(저장함·달력·관련 공고 경로 테스트)
- **화면의 판정과 공고 본문의 `notice_version`이 늘 같다.** 목록 판정·캐시 판정 모두 검사하고, 조건 수정 뒤 저장함에서 다시 여는 경우를 테스트한다
- **판정이 늦어도 공고 응답 + 1.5초 안에 본문·원문 버튼을 쓸 수 있다.** 바로 실패와 늦은 응답을 각각 테스트한다
- SPEC §7·계약·fixtures·decisions가 코드와 맞는다
- 옛 서버에서도 앱이 지금처럼 동작한다(§4.6 테스트)
- 커밋·푸시·PR·배포 없음

## 8. 보고 형식

AGENTS.md §5대로 짧게: 변경 파일과 요약, 실행한 검증(명령과 실제 결과, 못 한 것은 '미실행'과 사유), 정하지 못한 것·명세와 다르게 한 곳과 이유, 남은 문제.
