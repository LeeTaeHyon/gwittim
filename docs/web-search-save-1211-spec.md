# 웹에서 찾은 공고 저장: 카톡 넘기기와 구분 (2026-12-11 명세)

- 상태: 팀장 결정(12/11 대화, B안). 공통 계약 변경(입력 방법 `web_search` 추가, 이 입력의 동의 버전 생략) 승인 포함. 구현됨(미커밋, 12/11), 서버 배포·APK·폰 확인 전
- 기준: origin/main `9dcc4bb`(#253 병합 뒤). 작업 폴더 `.claude/worktrees/web-search-save`, 브랜치 `feat/web-search-save`(이 명세가 미커밋으로 들어 있음)
- 결정 번호: 병합 시점 main의 다음 번호(지금이면 D-095). D-070 2번(결과 저장 A안)의 일부를 바꾼다
- 범위: 서버(넘긴 공고 받기) + `contracts/` + 앱. 서버 배포 필요. 반영 순서는 서버 배포 → APK
- 계기: 12/11 팀장. 학교 밖 찾기(웹 검색) 결과를 '저장'하면 카톡 붙여넣기와 같은 넘긴 공고(입력 방법 `paste`)로 들어가서, 처음 저장할 때 '카톡 공고 넘기기 안내' 동의 화면이 뜨고, 저장함 '카톡에서 넘긴 공고'에 섞이고, 열면 출처 '카카오톡에서 넘긴 공고'·'넘긴 글' 칸·'본문 고치기'(누르면 "카카오톡에서 복사한 공고 글을 붙여넣어 주세요" 창)가 보임. D-070이 알려진 한계로 적어 둔 것. 12/18 부스에서는 게스트가 처음 저장하자마자 카톡 동의 화면을 만남

## 1. 결정

1. 넘긴 공고 입력 방법에 **`web_search`**를 더한다. 학교 밖 찾기 결과의 '저장'만 이 값으로 보낸다. 저장 장소(본인 계정의 넘긴 공고)·분석(규칙 분석기, LLM·크레딧 없음)·하루 30건 상한·삭제·탈퇴·게스트 30일 정리는 지금 그대로
2. **`web_search`는 카톡 넘기기 동의를 받지 않는다.** 보내는 글이 웹에 공개된 공고 요약(제목·주최·응모 대상·마감·원문 주소)뿐이고 AI로 보내지 않으므로, 일반 '저장'과 같은 성격으로 본다. 요청에 `consent_version`을 넣지 않고, 서버도 확인하지 않는다
3. `web_search` 항목은 **분류 모델 학습에 쓰지 않는다**(카톡 글이 아님, 넘기기 동의 없음). 지금 넘긴 공고를 학습용으로 내보내는 코드는 없으므로 SPEC 문장으로만 정하고, 나중에 내보내기를 만들 때 이 입력을 뺀다
4. 앱은 `web_search` 항목을 **'웹에서 찾은 공고'**로 따로 보인다. 저장함에서 따로 묶고, 결과 화면에서 카톡 표시('카카오톡에서 넘긴 공고'·'넘김'·'넘긴 글' 칸·'본문 고치기')를 빼고, 아래 버튼을 '원문에서 보기'로 한다
5. 일반 저장 공고처럼 준비 중·할 일·상세 분석을 붙이는 것(C안)은 이번 범위 밖

## 2. 지금 상태 (확인한 것, `9dcc4bb`)

- 저장: `external_search_screen.dart` `_save` → 카톡 동의 버전이 다르면 `ShareConsentScreen` → `api.submitShared(text: prepareShare(externalShareText(item)).masked, input: ShareInput.paste)` → 토스트 "저장함의 '넘긴 공고'에 담겼습니다." → 마감이 있으면 `reminders.afterShare`. `_canSave`는 `shareConsent != null && sharedApiOf(repository) != null`
- 보내는 글 `externalShareText`: 제목 / '주최: …' / '응모 대상: …' / '신청 마감: YYYY년 M월 D일까지' / '원문: URL'(마지막 줄). AI 이유 문장은 넣지 않음(D-070)
- 앱 요청 본문(`api_repository.dart` `submitShared`): `consent_version`을 늘 넣음
- `ShareInput.fromCode`는 모르는 값이면 `paste`로 읽음 → 예전 APK가 `web_search` 항목을 받아도 깨지지 않고 카톡 묶음에 보임
- 서버 `backend/shared_notices/service.py` `submit`: 계약 검사 → `consent_version != SHARE_CONSENT_VERSION`이면 `consent_required` → `kakao_kind`가 개인 알림·잡음(`NOT_ANALYZED`)이면 저장 안 함 → 가리기 → 같은 글(해시)이 있으면 기존 항목 반환 → 하루 상한 → `published.evidence`는 '카카오톡에서 넘긴 날 …' → 분석 → `shared_notice()`가 학교 사이트 주소가 없으면 글의 첫 웹 주소를 `apply_url`로 → 문서에 `consent_version` 저장
- Notice `source_id`는 늘 `user_share`
- 저장함(`saved_screen.dart`): 머리줄 '저장 N · 넘긴 공고 M', 저장 카드 아래 첫 1회 말풍선(`FirstTipId.savedShared`, '카톡에서 넘긴 공고가 여기 모입니다…') + `SharedNoticesSection`(`share_flow.dart`, 제목 '카톡에서 넘긴 공고', 줄 끝 '… · M월 D일 넘김'). 삭제 토스트 '넘긴 공고가 삭제되었습니다.' 넘긴 공고 묶음은 `widget.share != null && sharedApiOf(...) != null`일 때만
- 결과 화면(`report_screen.dart`, `shared:`가 있을 때): 출처 `sourceNames['user_share']` = '카카오톡에서 넘긴 공고', 날짜 '… 넘김', `SharedBodySection`('넘긴 글' 칸 + '본문 고치기'), 일정 칸 '넘김' 점과 "날짜가 틀리면 위 '본문 고치기'로…" 안내, 아래 버튼은 `applyUrl`이 있으면 '링크 열기'(학교 사이트면 '신청 사이트 열기'), 없으면 '카카오톡에서 넘긴 공고라 원문 링크가 없습니다…'

## 3. 계약 (`contracts/`)

### 3.1 `shared_notice_request.schema.json`

- `input` enum에 `web_search`
- `required`는 `["text", "input"]`로 줄이고, 조건 두 개를 `allOf`로 묶는다

```json
"allOf": [
  {
    "if": { "properties": { "input": { "const": "share_image_ocr" } } },
    "then": { "required": ["ocr_edited"] },
    "else": { "properties": { "ocr_edited": false } }
  },
  {
    "if": { "properties": { "input": { "const": "web_search" } } },
    "then": { "properties": { "consent_version": false } },
    "else": { "required": ["consent_version"] }
  }
]
```

- `title`·`description` 갱신: "넘긴 공고(카톡에서 넘긴 글, 학교 밖 찾기에서 저장한 결과)". `web_search`는 동의 버전을 넣지 않음, 글에 웹 주소가 있어야 함(서버 검사, §4) 문장 추가

### 3.2 `shared_notice_response.schema.json`

- 항목 `input` enum에 `web_search`. 목록 응답은 `$ref`라 따로 고칠 것 없음
- `description`에 "input이 web_search면 학교 밖 찾기에서 저장한 결과" 한 줄

### 3.3 fixtures

- `valid/shared_notice_request/web_search.json`: `consent_version` 없음, 합성 글(제목 / 주최 / 응모 대상 / 신청 마감 / '원문: https://example.org/…')
- `invalid/shared_notice_request/web_search_with_consent.json`: `web_search`인데 `consent_version` 있음
- `invalid/shared_notice_request/paste_without_consent.json`: `paste`인데 `consent_version` 없음
- `valid/shared_notice_response/web_search_item.json`: `input: web_search`, `notice.apply_url`이 글의 주소
- `_expect`의 `keyword`·`path`는 기존 계약 시험이 내는 값에 맞춘다(`false` 스키마의 키워드 이름은 검증기에 따라 다름)
- `contracts/README.md`(19행)·`fixtures/README.md`(26행) 설명에 `web_search` 추가
- 개인정보가 든 실제 글은 쓰지 않는다. 기존 fixture처럼 '[합성 샘플]'·example 주소

## 4. 서버 (`backend/shared_notices/service.py`)

- 상수 `WEB_SEARCH = "web_search"`
- 동의: `input != web_search`일 때만 `consent_version`을 비교(지금 그대로 `consent_required`). `web_search`는 건너뜀(계약이 이미 `consent_version`을 막음)
- 웹 주소 검사: `web_search`인데 가린 글에 `_web_url()`이 없으면 `invalid_argument`. 앱은 늘 '원문: URL'을 붙이므로 정상 요청은 걸리지 않는다. 원문 버튼이 비지 않게 하는 장치
- 개인 알림·잡음 거르기(`kakao_kind` → `NOT_ANALYZED`)는 `web_search`면 건너뛴다. 공개 웹 공고 요약이라 '미수강'·'출석' 같은 낱말 한 개로 저장이 거절되면 안 됨. 가리기(`mask`)는 하되 **원문 주소는 가리지 않는다**(12/11 검토): `web_search`만 글 안의 웹 주소(`_WEB_URL_RE`가 잡는 부분)를 그대로 두고 나머지만 `mask()`한다. 주소 안 날짜형 번호(`?seq=2025121101`)가 학번 규칙으로, 긴 숫자열 안 '010…'이 휴대폰 규칙으로 가려져 `_web_url()`이 잘린 주소를 만드는 것을 막는다. 카톡 입력은 지금 그대로
- `published.evidence`: `web_search`면 `f"웹에서 찾아 저장한 날 {today}"`. 나머지는 지금 그대로
- 문서: `web_search`면 `consent_version` 필드를 넣지 않는다. `input`은 `web_search`로 저장
- 같은 글 다시 보내기: 지금 그대로 입력 방법과 상관없이 기존 항목을 돌려준다. 예전(`paste`)으로 저장한 같은 글이면 `paste` 항목이 돌아온다(앱이 토스트로 알림, §5.1). 기존 항목의 입력 방법을 바꾸지 않는다
- 하루 상한·목록·삭제·`shared_notice()`(첫 웹 주소 → `apply_url`)·`notice_kind`·`benefits`는 그대로
- `source_id`는 `user_share` 그대로. `ACTIVITY_CLOSES`·`reprocess_keys` 등 출처 기준 코드는 건드리지 않음
- 모듈 docstring에 학교 밖 찾기 저장(D-095) 줄 추가

### 4.1 서버 시험 (`backend/shared_notices/tests/test_shared_notices.py`)

- `web_search` + `consent_version` 없음 → 200, 응답 `input == "web_search"`, `notice.apply_url`이 글의 주소, 저장 문서에 `consent_version` 없음
- `web_search` + `consent_version` 있음 → 400 `invalid_argument`
- `paste` + `consent_version` 없음 → 400 `invalid_argument`. `paste` + 옛 버전 → 403 `consent_required`(지금 시험 유지)
- `web_search` + 웹 주소 없는 글 → 400 `invalid_argument`
- `web_search` + `kakao_kind`가 개인 알림으로 볼 합성 글(예: '미수강' 낱말 포함) → 저장됨. 같은 글 `paste` → `{stored: false}`(지금 동작)
- `web_search` 저장 문서의 `notice.published.evidence`가 '웹에서 찾아 저장한 날 …'
- 목록 응답에 `web_search` 항목의 `input`이 그대로
- 계약 fixture 시험(기존 방식)이 새 fixture를 모두 통과

## 5. 앱

### 5.1 데이터·저장

- `models.dart` `ShareInput`에 `webSearch('web_search')`. `fromCode` 기본값(`paste`)은 그대로
- `SharedNoticeItem`에 `bool get fromWebSearch => input == ShareInput.webSearch`
- `api_repository.dart` `submitShared`: `input == webSearch`면 `consent_version`을 넣지 않는다(키 자체를 뺌). 다른 저장소 구현·시험용 가짜도 같은 모양으로
- `external_search_screen.dart`
  - `_save`: 카톡 동의 확인·`ShareConsentScreen`·`consentRequired` 처리 삭제. `input: ShareInput.webSearch`
  - `_canSave`는 `sharedApiOf(widget.repository) != null`만. 필요 없어진 `shareConsent` 인자는 지우고 `notices_screen.dart` 넘기는 곳·시험도 함께 고친다
  - 토스트: 돌아온 항목이 `fromWebSearch`면 "저장함의 '웹에서 찾은 공고'에 담겼습니다.", 아니면(예전 `paste`로 저장한 같은 글) "이미 저장함의 '카톡에서 넘긴 공고'에 있습니다."
  - 마감 알림 예약(`afterShare`)은 그대로
  - 파일 머리 주석·`_save` 주석의 'A안 넘긴 공고' 설명을 D-095로 갱신

- 앱도 `web_search`로 보낼 때 '원문:' 줄은 `prepareShare`로 가리지 않는다(나머지 줄만 가림). 서버와 같은 이유

### 5.2 저장함 (`saved_screen.dart`, `share_flow.dart`)

- 넘긴 공고 목록을 둘로 나눈다: `web = shared.where(fromWebSearch)`, `kakao = 나머지`
- 순서: 머리 → 마감 바뀐 공고 → 저장한 공고 → **웹에서 찾은 공고** → 카톡에서 넘긴 공고
- 두 묶음 모두 지금 `SharedNoticesSection` 모양(흰 카드, 열기·삭제)을 쓴다. `SharedNoticesSection`에 제목(`title`)을 받게 하고, 줄 끝 글의 '넘김'을 웹 묶음에서는 '저장'으로('… · 12월 11일 저장')
- 웹 묶음 제목 '웹에서 찾은 공고'. 카톡 묶음 제목은 그대로 '카톡에서 넘긴 공고'
- 묶음 보이는 조건: 웹 묶음은 `sharedApiOf(repository) != null`이면(기기 넘기기 기능 `widget.share`와 상관없음). 카톡 묶음은 지금 조건 그대로
- 첫 1회 말풍선(`FirstTipId.savedShared`, 카톡 안내 문구)은 카톡 묶음이 있을 때 그 위에만. 웹 묶음만 있으면 말풍선 없음
- 머리줄 건수(최종): 저장한 공고만 있으면 지금처럼 'N건', 그 밖에는 0인 칸을 빼고 '저장 N · 웹 K · 카톡 M'. 360dp 넘침 때문에 짧은 형 하나로 통일
- 빈 화면·'저장 카드 자리' 흰 카드 조건은 두 묶음을 합친 목록 기준(지금과 같음)
- 삭제 토스트: 웹 항목이면 '저장한 공고가 삭제되었습니다.', 카톡 항목이면 지금 그대로
- 묶음이 생기고 없어질 때의 움직임은 지금 `GwReveal`·`GwKeyedFlex` 방식을 그대로 쓴다(D-094)

### 5.3 결과 화면 (`report_screen.dart`, `shared` 항목이 `fromWebSearch`일 때만)

| 곳 | 지금 | 바꿈 |
|---|---|---|
| 출처 이름 | 카카오톡에서 넘긴 공고 | 웹에서 찾은 공고 |
| 날짜 옆 말 | 넘김 | 저장 |
| 일정 칸 게시일 점 | 넘김 | 저장 |
| '넘긴 글' 칸(`SharedBodySection`)·'본문 고치기' | 있음 | 없음 |
| "날짜가 틀리면 위 '본문 고치기'로…" 안내 | 날짜 있으면 있음 | 없음 |
| 아래 버튼(`applyUrl` 있음) | '링크 열기' | 판정이 확인 필요면 '원문에서 확인하기', 아니면 '원문에서 보기'(공용 교외 공고 버튼과 같은 말·같은 `GwSwap`) |
| 아래 글(`applyUrl` 없음, 서버 검사로 정상이면 생기지 않음) | 카카오톡에서 넘긴 공고라… | '원문 주소가 없습니다.' |

- 판정 카드·혜택·마감 알림 한 줄(D-092)·이 공고 알림 끄기·삭제 흐름은 그대로
- 카톡 항목(`share_text`·`share_image_ocr`·`paste`)은 하나도 바뀌지 않는다
- 웹 항목의 아래 버튼은 `isSchoolSite`와 상관없이 원문 버튼 말을 쓴다. 웹 결과 주소는 신청 사이트가 아니라 공고 원문이므로, 학교 사이트 주소여도 '신청 사이트 열기'로 바꾸지 않는다

### 5.4 문구 (D-020: 해요체 금지, 명사형·합쇼체)

- '웹에서 찾은 공고'(묶음·출처), '저장'(날짜 옆), "저장함의 '웹에서 찾은 공고'에 담겼습니다.", "이미 저장함의 '카톡에서 넘긴 공고'에 있습니다.", '저장한 공고가 삭제되었습니다.', '원문 주소가 없습니다.', 하루 상한(`rate_limited`) '오늘 저장할 수 있는 공고 수를 넘었습니다. 내일 다시 시도하십시오.'

### 5.5 앱 시험

- `external_search_test.dart`
  - 카톡 동의 기록이 없어도 동의 화면 없이 바로 저장, 보낸 입력 `webSearch`, 저장됨으로 바뀜, 토스트 문구
  - 돌아온 항목이 `paste`면 '이미 … 카톡에서 넘긴 공고' 토스트
  - 넘긴 공고 API가 없으면 저장 버튼 없음(지금 시험 유지). 기존 '저장: 넘긴 공고 동의가 없으면 동의 화면부터' 시험은 위 시험으로 바꾼다
- API 저장소 시험: `webSearch` 요청 본문에 `consent_version` 키 없음, `paste`에는 있음. `ShareInput.fromCode('web_search') == webSearch`
- 저장함: 웹·카톡 항목이 섞인 목록 → 두 묶음 제목·순서, 머리줄 건수, 웹 줄 끝 '저장', 웹만 있을 때 말풍선 없음, 웹 항목 삭제 토스트
- 결과 화면: 웹 항목 → 출처 '웹에서 찾은 공고', '넘긴 글'·'본문 고치기'·날짜 고치기 안내 없음, 버튼 '원문에서 보기'(확인 필요면 '원문에서 확인하기'). 카톡 `paste` 항목은 지금 그대로(기존 시험 유지)
- 전체 `flutter test`·`flutter analyze`, 서버 `pytest`(넘긴 공고·계약 시험 포함)를 돌리고 결과 수를 PR에 적는다

## 6. 문서 (같은 PR)

- `SPEC.md` 0.36: 머리 갱신 줄 '(D-095 학교 밖 찾기에서 저장한 결과는 입력 방법 `web_search`, 카톡 넘기기 동의 없음, 저장함 '웹에서 찾은 공고')'
  - 사용자 수동 전달(D-058) 문단 끝: 학교 밖 찾기에서 저장한 결과는 같은 저장소에 입력 방법 `web_search`로 들어가며, 넘기기 동의를 받지 않고, 분류 모델 학습에 쓰지 않는다
  - 외부 공고 찾기 문단(308행 근처): "넘긴 공고(입력 방법 `paste`, 넘긴 공고 동의 필요)" → "넘긴 공고 저장소에 입력 방법 `web_search`로(넘기기 동의 없음, 웹 주소 필수), 저장함 '웹에서 찾은 공고'"
- `docs/decisions.md`: D-095 추가(결정 §1, 이유: 카톡 흐름으로 보임·부스 게스트 첫 저장, 계약 변경, 알려진 한계 §8). D-070 2번에 "→ D-095로 바뀜(12/11)" 한 줄
- `docs/agent-privacy-spec.md` §12.1 예외(D-070) 줄: 넘긴 공고 동의를 받지 않고 `web_search`로 저장, 학습 미사용
- `docs/legal/privacy.md`(개정 초안): 수집 항목 표에 '학교 밖 찾기에서 저장한 공고(공고 요약 글·원문 주소, 분석 결과, 저장 시각) | 결과 카드에서 저장을 누를 때 | 내 지원 조건과 비교해 보여 주기' 줄, 보관 표에 '내가 지울 때까지(저장함 '웹에서 찾은 공고'), 탈퇴 시 삭제, 게스트는 30일 정리 때 삭제'. 게시본(구글 문서) 반영은 팀장 일(앱 밖 작업이라 이 PR 범위 아님, PR에 남은 일로 적음)
- `docs/handoff.md`: 상태 갱신

## 7. 호환성·반영 순서

- 예전 APK + 새 서버: 예전 앱은 `paste`+동의 버전을 보내므로 그대로 동작. 새 앱이 만든 `web_search` 항목을 예전 앱이 받으면 `fromCode`가 `paste`로 읽어 카톡 묶음에 보임(깨지지 않음)
- 새 APK + 예전 서버: `web_search`가 계약 검사에 걸려 저장 실패 → **서버 배포 먼저**, 그다음 APK
- 서버 배포·배치 폴더: 배치는 넘긴 공고를 다루지 않으므로 배치 폴더 갱신 불필요. 서버 배포는 팀장 요청 뒤(AGENTS §2). 되돌릴 곳은 배포 직전 리비전을 runbook §9에 기록
- 함께 열려 있는 미커밋 작업: `popup-polish`(share_flow.dart·saved_screen.dart 수정), `idle-home-motion`. 같은 파일을 고치므로 나중에 병합하는 쪽이 충돌을 푼다. 이 작업은 main 기준으로 하고 그 worktree는 건드리지 않는다

## 8. 알려진 한계

- 이미 `paste`로 저장된 웹 결과(이 변경 전 저장분)는 카톡 묶음에 그대로 남는다. 옮기지 않는다. 같은 결과를 다시 저장하면 그 예전 항목이 돌아오고 토스트로 알린다. 옮기려면 지우고 다시 저장
- 서버가 요약 글을 규칙으로 다시 분석하므로 마감·조건이 찾기 결과 카드와 다를 수 있다(D-070 한계 그대로)
- 서버는 `web_search`라는 입력을 믿는다. 다른 글을 `web_search`로 보내도 본인 계정에만 저장되고 학습에 쓰지 않으므로 넘기기 동의를 피해 생기는 피해는 본인 데이터에 그친다. 웹 주소 필수 검사가 최소 장치
- 저장함에서 일반 저장 공고와 웹에서 찾은 공고는 여전히 다른 묶음이다(준비 중·할 일·상세 분석은 일반 저장 공고만, C안은 범위 밖)

## 9. 완료 기준

- [ ] 계약·fixture·서버·앱 변경, 서버 `pytest`·앱 `flutter test`·`flutter analyze` 통과(명령과 결과 수를 PR에)
- [ ] 화면 확인: 웹 항목·카톡 항목이 섞인 저장함과 웹 항목 결과 화면을 렌더 스크립트(`apps/mobile/tool/ui_render/render.sh`와 `zz_*_render_test.dart` 방식) 또는 에뮬레이터로 캡처해 PR에 전후 비교(밝은·어두운 화면)
- [ ] 문서 §6 갱신
- [ ] PR 올림(본문은 변경점만 짧게). 병합·서버 배포·APK 설치·폰 확인은 팀장 지시 뒤
- [ ] (배포 뒤) 폰 확인: 게스트 또는 카톡 동의 없는 계정으로 학교 밖 찾기 1회 → 저장 시 동의 화면 없음·토스트 → 저장함 '웹에서 찾은 공고' → 열어 출처·버튼 확인 → 카톡 붙여넣기 항목은 그대로인지. 찾기 1회는 크레딧 2개와 DeepSeek 웹 검색 1건을 쓴다
