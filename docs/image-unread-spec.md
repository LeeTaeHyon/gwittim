# 포스터 이미지 미확인: 교외 '응모대상 제한 없음' 충족 판정 + 안내 줄 명세

- 작성: 2026-11-29, 팀장 결정(대화). 받는 사람: 구현 담당 에이전트
- 기준: `origin/main` 782a885
- 범위: 분석 규칙 한 곳, 공고 계약 필드 하나(선택), 앱 체크리스트 안내 한 줄, 결정 기록
- 커밋·PR·배포·재분석·APK 빌드는 하지 않는다. 구현과 검증까지 하고 §8 형식으로 보고한다

## 1. 왜

- 위비티 공고 「Build with Qwen: AutoRAG Hackathon 2026」(`wevity_contest`, ix=112518)
  - 사이트 칸: '응모대상: 제한없음'
  - 본문 '■ 지원 자격': "누구나 무료로 신청할 수 있습니다"
  - 그런데도 앱에는 '지원 조건 확인 필요'로 나온다
- 원인
  - 상세에 포스터 이미지가 1장 있고, 대체텍스트로 읽지 못했다
  - `_unread_images(raw) > 0`이면 `extraction_complete=false`가 된다(`backend/analysis/rules.py`, D-014)
  - 그래서 `explicitly_unrestricted=true`여도 `evaluate`가 needs_check로 떨어진다(`backend/recommendation/eligibility.py`)
- 규모(2026-11-29, `data/local/notices.json`)
  - `explicitly_unrestricted=true` 공고는 60건이다
  - 그중 44건이 '이미지 하나' 때문에 완전하지 않음으로 판정된다
  - 44건 모두 교외 사이트다: 링커리어 대외활동 14, 링커리어 공모전 17, 위비티 8, 공모전코리아 5
  - 같은 해커톤이라도 링커리어 366777(이미지 없음)은 충족, 366450·위비티 판은 확인 필요로 갈린다

## 2. 결정

1. **교외 사이트에서는 이미지 조건을 푼다.** 아래 다섯 가지가 모두 맞으면 읽지 못한 이미지가 있어도 `extraction_complete=true`로 둔다. 판정은 기존 `evaluate`대로 met이 된다.
   - `explicit`(본문에서 전체 제한 없음 줄을 찾았고 조건·실제 미해석 조건 없음)이 참
   - `raw["source_fields"]["audience"]`(사이트 '응모대상' 칸)가 있고, 그 값 자체가 전체 제한 없음으로 읽힘
   - 첨부파일 없음(`not raw["attachments"]`)
   - `blocking_headings(infos)` 아님
   - 위 조건 외의 기존 완전성 조건 그대로
2. **학교 공지는 바꾸지 않는다.** 학교 수집기는 `audience` 칸을 만들지 않으므로 1번 조건에서 자연히 빠진다. 별도 출처 목록을 두지 않는다.
3. **'이미지 미확인' 표시를 계약에 더한다.** `eligibility.image_unread`(boolean, 선택 필드)를 둔다.
   - 읽지 못한 본문 이미지가 하나라도 있으면 true다. 판정·완전성 결과와 상관없이 사실대로 적는다
   - 필드가 없으면 false로 읽는다(옛 데이터·다른 생산자 호환)
4. **충족 판정 화면에만 안내 줄을 보인다.** 체크리스트 판정이 met이고 `image_unread`가 true일 때, 우대 사항과 같은 회색 안내(`CheckState.info`) 한 줄을 둔다.
   - 제목: `이미지 미확인`
   - 설명: `포스터 이미지 속 내용은 읽지 못했습니다. 원문에서 한 번 확인해 주세요.`
5. **하지 않는 것**
   - 확인 필요 화면의 이유 문구 보완(나중에 따로)
   - 학교 공지의 이미지 규칙
   - 이미지 OCR
   - 맞춤 에이전트 외부 공고 찾기(`backend/agent/external.py`)의 판정

### 표시 방식을 `unresolved_conditions`의 note가 아니라 별도 필드로 둔 이유

- 대화에서는 D-056처럼 `unresolved_conditions`에 '이미지 미확인' note를 더하는 안을 말했다. 명세에서는 아래 두 가지 때문에 별도 필드로 바꾼다
  - `unresolved_conditions[].evidence`는 원문 구절이어야 하는데, 이미지 미확인에는 원문 구절이 없다
  - 지금 깔린 APK는 모르는 note를 '직접 확인' 줄로 보인다(`checkItems`). 별도 필드는 옛 APK가 그냥 무시한다

## 3. 먼저 읽을 것

- `AGENTS.md`, `SPEC.md` §5(`eligibility`, 149행 부근)·판정 규칙(249행 부근)
- `docs/decisions.md` D-014, D-056, D-057
- `backend/analysis/rules.py`
  - `ANALYSIS_VERSION`(21행)
  - `_unread_images`(721행)
  - 명시적 제한 없음·`complete` 계산(905~950행 부근)
  - 제한 없음 줄 판별(`tr.whole`, `UNRESTRICTED_OTHER`, `UNRESTRICTED_ALL`)
- `backend/analysis/llm.py` 236~241행(LLM은 완전성을 내리기만 함)
- `backend/recommendation/eligibility.py` `evaluate`
- `contracts/common.schema.json` `eligibility`(152행 부근, `additionalProperties: false`)
- `apps/mobile/lib/data/models.dart` `Eligibility`(92~125행)
- `apps/mobile/lib/ui/report_screen.dart` 체크리스트 줄 만들기(140~200행)
- 수집기의 `audience` 칸: `wevity`, `wevity_activity`, `linkareer`, `contestkorea`, `allcon_contest`, `thinkgood_contest` adapter

## 4. 작업 순서

1. **worktree**: `origin/main`에서 새 브랜치 `feat/image-unread`, 위치 `.claude/worktrees/image-unread`
2. **분석 규칙** (`rules.py`)
   - 사이트 칸 판별 함수: `site_unrestricted(raw) -> bool`
     - `source_fields.audience`를 본문 제한 없음 줄과 같은 기준으로 읽는다
     - '제한없음', '제한 없음', '누구나', '대상 제한 없음'처럼 전체 제한 없음만 참이다
     - 한정어가 붙은 '누구나'(D-057 3.4)와 항목 제한 없음('학년 무관')은 거짓이다
     - 새 정규식을 만들기보다 기존 판별(`tr.whole`·`UNRESTRICTED_OTHER`)을 재사용한다
   - `complete`의 `and not _unread_images(raw)`를 `and (not _unread_images(raw) or (explicit and site_unrestricted(raw)))`로 바꾼다
   - 반환 dict에 `"image_unread": _unread_images(raw) > 0`을 더한다
   - `ANALYSIS_VERSION`을 `rule-0.16`으로 올리고, 앞 설명에 한 줄 더한다
     - 예: "0.16: 교외 사이트 응모대상 칸과 본문이 모두 전체 제한 없음이면 읽지 못한 포스터 이미지는 완전성을 막지 않음, image_unread 표시(D-065)"
   - 업무 공지 경로(756행 부근)는 읽지 않은 공고이므로 `image_unread`를 넣지 않는다(없으면 false)
3. **LLM 합치기** (`llm.py`)
   - `fields["eligibility"]`를 그대로 이어 쓰므로 `image_unread`가 보존되는지만 확인한다. 지우거나 바꾸지 않는다
4. **계약**
   - `contracts/common.schema.json` `eligibility.properties`에 `"image_unread": {"type": "boolean", "description": "본문 이미지 중 읽지 못한 것이 있음. 판정·완전성과 별개의 표시. 없으면 false (D-065)"}`
   - `required`에는 넣지 않는다
   - `SPEC.md` §5 `eligibility` 문단에 한 문장 더한다
     - "교외 사이트의 응모대상 칸과 본문이 모두 전체 제한 없음이면 읽지 못한 이미지는 완전성을 막지 않는다. 읽지 못한 이미지가 있으면 `image_unread`를 true로 둔다(D-065)."
   - `fixtures/`의 공고 샘플 중 하나에 `image_unread: true` 예를 둔다. 계약 검사가 통과해야 한다
5. **판정** (`eligibility.py`)
   - 바꾸지 않는다. `extraction_complete`가 참이 되면 기존 줄(`explicitly_unrestricted and extraction_complete and not unresolved → met`)로 met이 된다
6. **앱**
   - `models.dart`: `Eligibility`에 `final bool imageUnread;`를 두고 `m['image_unread'] as bool? ?? false`로 읽는다. 샘플·시험용 생성자도 맞춘다
   - `report_screen.dart` 체크리스트: 판정이 met(체크리스트 상단 상태가 충족)일 때만 아래 줄을 더한다
     ```
     CheckRow(CheckState.info, '이미지 미확인', note: '포스터 이미지 속 내용은 읽지 못했습니다. 원문에서 한 번 확인해 주세요.')
     ```
     - 순서는 `sortCheckRows` 규칙(안내는 맨 뒤)을 따른다. needs_check·not_met 화면에는 보이지 않는다
   - 문구는 기존 체크리스트 안내와 같은 말투다. 해요체 새 문장을 만들지 않는다(D-020, `docs/ui-style.md`)
7. **결정 기록**: `docs/decisions.md`에 D-065를 더한다
   - 날짜 2026-11-29
   - 결정: §2의 1~4
   - 이유: §1의 44건
   - 하지 않는 것: §2의 5
   - 번호: 열린 PR(#179 D-061 등)과 겹치면 병합 때 다시 매김
8. **handoff**: `docs/handoff.md`의 해당 절에 상태 한 줄(구현 완료·배포 전)

## 5. 시험

- `backend/analysis/tests/`
  - 교외: audience '제한없음' + 본문 '누구나 신청' + 이미지 1장(대체텍스트 없음) → `extraction_complete` true, `explicitly_unrestricted` true, `image_unread` true
  - 교외: audience '대학생' + 본문 '누구나' + 이미지 → 지금과 같음(완전하지 않음)
  - 교외: audience 없음 + 본문 '응모대상: 제한없음' + 이미지 → 지금과 같음
  - 교외: audience '제한없음' + 첨부파일 있음 + 이미지 → 지금과 같음
  - 교외: audience '제한없음' + 본문에 실제 미해석 조건 + 이미지 → 지금과 같음
  - 학교 공지 + 본문 '누구나' + 이미지 → 지금과 같음
  - 이미지를 모두 대체텍스트로 읽음 → `image_unread` false
  - 한정어 '누구나'(예: '재학생 누구나')인 audience → 사이트 제한 없음 아님
- `backend/recommendation` 시험: 위 첫 경우의 eligibility로 `evaluate` → met
- LLM 합치기 시험: 규칙 결과의 `image_unread`가 LLM 합친 뒤에도 남음
- 앱 시험: met + imageUnread → '이미지 미확인' 줄 있음 / needs_check + imageUnread → 없음 / met + false → 없음 / JSON에 필드 없음 → false
- 전체 실행
  - `uv run pytest -q -p no:cacheprovider --basetemp=./.pt_tmp`(끝나면 `.pt_tmp` 삭제)
  - 계약 검사
  - `flutter analyze`
  - `flutter test`

## 6. 저장 데이터로 확인 (배포·Firestore 쓰기 없음)

- `data/local/pipeline/records.json`의 원문을 새 규칙으로 다시 분석해 `data/local/notices.json`(옛 결과)과 비교한다. 결과는 `data/local/image_unread_check/`에만 쓴다
- 보고할 숫자
  - `explicitly_unrestricted` true 중 완전하지 않음: 44 → 몇 건, 출처별
  - 판정이 바뀐 공고 수: needs_check→met 몇 건, 그 밖의 변화. 그 밖의 변화가 있으면 공고별로 이유를 적는다
  - 학교 출처에서 바뀐 공고 수(0이어야 함)
  - `image_unread` true 공고 수(출처별)
- 표본 3건(위비티 AutoRAG 포함)의 바뀌기 전후 eligibility를 붙인다

## 7. 반영 순서 (팀장 지시가 있을 때 Claude가 진행)

1. PR 병합
2. **서버 배포 먼저** (runbook §3·§4)
   - `eligibility`가 `additionalProperties: false`라 옛 서버·옛 검사가 새 필드를 모를 수 있다. 배치가 새 필드를 쓰기 전에 서버가 먼저 새 계약을 알아야 한다(D-057 때와 같은 순서 조건)
   - 배포 뒤 401·ERROR 0·시작 로그를 확인한다. 되돌릴 곳은 그때의 직전 리비전
3. **재분석** (runbook §7)
   - 배치 폴더 `Gwittim-batch`를 병합한 main으로 맞춘다(`git fetch` → `git checkout --detach origin/main` → `uv sync --frozen`)
   - 다음 09:00 정기 배치가 분석 버전 `rule-0.16`으로 교외 공고를 다시 분석한다. 교외 분석은 Gemma 대기열(D-063)을 거치므로 끝나는 데 시간이 걸린다
   - `data/local/batch.log`와 Firestore에서 44건의 `analysis_version`·판정을 확인한다
   - 정기 배치 범위 밖에 남은 게시 공고가 있으면 11/26처럼 일회성 재분석을 한다. 이것도 팀장 지시로만 한다
4. **APK 빌드** (runbook §6): 서버 뒤에 빌드한다(runbook §6-5). 버전을 올리고 폰에 설치한다(무선 adb, `-s` 지정)
5. **폰 확인**
   - 위비티 AutoRAG 공고: 상단 조건 '충족', 체크리스트에 '누구나 지원 가능'과 '이미지 미확인' 안내
   - 이미지가 있는 확인 필요 공고: 안내 줄 없음
   - 학교 공지: 변화 없음
6. **배포 기록**: runbook §9 표와 handoff에 리비전·커밋·재분석 건수·APK 버전을 적는다

- 지금 깔린 APK는 `image_unread`를 무시한다. 그래서 2~3단계 뒤에는 APK를 바꾸기 전에도 44건이 '충족'으로 보이고, 안내 줄만 아직 없다

## 8. 보고 형식

- 바꾼 파일과 요약
- 실행한 검증: 명령과 실제 결과. 못 한 것은 '미실행'과 사유
- §6 숫자·표본
- 명세와 다르게 한 것과 이유
- 남은 문제

## 9. 금지

- 커밋·푸시·PR·서버 배포·Firestore 쓰기·배치 실행·APK 빌드
- 유료 API 호출
- 명세 밖 파일 수정(포맷 일괄 변경 포함)
- 측정용 평가 도구(`tools/agent_eval_*`) 커밋
