# 1차 사용성 시험 피드백 반영 루프 명세

2026-12-03 작성 · 한국 시간 기준. 근거는 `1차_사용자테스트_기록지_AI_에뮬레이터_최종본`(AI 에뮬레이터 5회, 12/1~12/2)이다. 시험 APK 0.10.46은 f73ea3d 빌드라 #219·#220·#222·#223이 빠져 있다. 항목별 반영 여부는 `docs/decisions.md` D-079(이 worktree)에 적었다.

목표: 학생이 공고를 열고 저장한 뒤 다시 열 때까지 **보던 내용이 사라지거나 밀리지 않고, 확인할 조건이 첫 화면에 보인다**.

## MyBaton에 넣는 방법

프로젝트 `C:/Users/dlxog/Desktop/all/Code_Project/Gwittim`(이하 ‘루트’)을 선택한다. **병렬 작업 → 동시에 → 루프로 돌리기**, 작업자는 **Claude Code**, 검토자는 **Codex**로 설정한다. **‘작업마다 따로 작업 폴더’는 끈다.** 각 작업이 쓸 Git worktree를 아래에서 직접 지정한다. MyBaton이 새로 만든 폴더에는 A의 미커밋 구현이 빠진다.

다음 네 줄을 **작업 목록**에 붙여 넣는다. 한 줄이 한 작업이다. D의 계약 변경은 팀장이 2026-12-03 승인했다(D.1~D.4 그대로).

```text
- A 사용성 1차 반영 PR. C:/Users/dlxog/Desktop/all/Code_Project/Gwittim/.claude/worktrees/usability-round1/docs/usability-round1-loop-spec.md의 공통 지시와 작업 A를 수행하라. usability-round1 worktree의 미커밋 구현을 검토·커밋하고 초안 PR을 올려라. Codex는 그 worktree와 PR의 최신 커밋을 검토하라. 서버 배포·재처리는 하지 마라.
- B 상세 저장 뒤 화면 밀림 PR. C:/Users/dlxog/Desktop/all/Code_Project/Gwittim/.claude/worktrees/usability-round1/docs/usability-round1-loop-spec.md의 공통 지시와 작업 B를 수행하라. report-case-shift worktree에서 구현하고 저장 전후 화면을 검증해 초안 PR을 올려라. Codex는 스크롤 위치 측정과 테스트를 검토하라.
- C 달력 말풍선 가림 PR. C:/Users/dlxog/Desktop/all/Code_Project/Gwittim/.claude/worktrees/usability-round1/docs/usability-round1-loop-spec.md의 공통 지시와 작업 C를 수행하라. calendar-bubble worktree에서 먼저 재현하고 고친 뒤 전후 화면으로 초안 PR을 올려라. Codex는 전후 이미지와 테스트를 검토하라.
- D 저장함에서 연 상세의 추천 줄 PR. C:/Users/dlxog/Desktop/all/Code_Project/Gwittim/.claude/worktrees/usability-round1/docs/usability-round1-loop-spec.md의 공통 지시와 작업 D를 수행하라. eligibility-reasons worktree에서 계약·서버·앱·샘플을 함께 바꾸고 초안 PR을 올려라. Codex는 계약 호환과 소비자 검증을 검토하라. 서버 배포는 하지 마라.
```

## 공통 지시와 루프 종료 기준

- 작업 전 해당 worktree에서 `AGENTS.md`, `SPEC.md`, 이 명세, 관련 계약·테스트를 읽는다. 앱 화면을 고치면 `docs/ui-style.md`를 따른다. 앱 문구는 해요체를 쓰지 않는다(명사형·합쇼체, D-020. ‘~해 주세요’는 기존 문구대로 허용).
- 각 작업은 먼저 `git worktree list`, 브랜치, 같은 브랜치의 기존 PR을 확인한다. 폴더·브랜치가 없으면 **최신 `origin/main`에서** `.claude/worktrees/<이름>`과 아래 브랜치로 만든다. 메인 작업 폴더(루트)에는 사용자 변경이 있으므로 코드 수정과 Git 작업은 담당 worktree에서만 한다. 다른 worktree는 지우지 않는다.

| 작업 | worktree | 브랜치 |
|---|---|---|
| A | `.claude/worktrees/usability-round1`(있음, 미커밋) | `fix/usability-round1` |
| B | `.claude/worktrees/report-case-shift` | `fix/report-case-shift` |
| C | `.claude/worktrees/calendar-bubble` | `fix/calendar-bubble` |
| D | `.claude/worktrees/eligibility-reasons` | `feat/eligibility-reasons` |

- 산출물은 **작업당 초안 PR 1개**다. 커밋·푸시·초안 PR 작성까지 맡긴다. 서버 배포, 배치 폴더(`Gwittim-batch`) 갱신, 운영 데이터 재처리, 팀장 폰 조작은 하지 않는다.
- 커밋: 작성자는 저장소 설정 그대로(`Pican`), `--author`·`-c user.name` 금지, `Co-Authored-By`·‘Generated with’ 꼬리말 금지. 메시지는 짧은 한국어. 작업 파일만 명시해 담고 캡처·실제 공고 원문·`data/local`·로컬 설정은 커밋하지 않는다. `git status`, `git diff --staged`로 확인한다.
- PR 본문은 변경점과 검증 결과만 짧게 쓴다. 보류·평가 과정은 쓰지 않는다.
- Claude는 검토 요청마다 worktree 절대 경로·브랜치·비교 커밋, 변경 이유, 재현 입력, 기대값·관측값, 검사 명령과 결과를 남긴다. Codex는 커밋 전에는 `git diff HEAD`와 추적되지 않은 파일, 커밋 후에는 `git diff origin/main...HEAD`와 PR을 본다. 실패하면 **경로·재현 조건·기대값·관측값**을 돌려준다. Claude가 고치고 해당 회귀와 전체 검사를 다시 돌린 뒤 Codex가 마지막 커밋을 다시 본다.
- 검사: 앱은 `apps/mobile`에서 `flutter analyze --no-pub`, `flutter test --no-pub`. 서버·분석을 건드리면 루트 worktree에서 `uv run pytest -q`, `uv run python tools/validate_contracts.py`. 기준은 A 작업 시점 **pytest 1158 통과(4 건너뜀), flutter test 853 통과, analyze 0건**이다. 결과에는 실제 수치와 건너뛴 이유를 쓴다.
- 화면 확인: 에뮬레이터를 쓰기 전에 다른 세션이 쓰는지 확인한다. 쓸 수 없으면 `flutter test`로 PNG를 뽑는 테스트 렌더링을 쓴다. 증거마다 방법(에뮬레이터/테스트 렌더링)·폭·글자 배율·라이트/다크를 적는다. 기본 확인 폭은 360·411, 글자 1.0·1.3배.
- **루프 종료**: PR 링크·검토한 커밋·검사 결과가 있고, 재현된 차단 결함이 모두 해소됐을 때. 검토 수정은 같은 PR을 갱신한다. 승인·권한이 필요한 일은 ‘확인 필요’로 남기고 다른 일을 계속한다. 같은 테스트를 되풀이하며 기다리지 않는다.
- 공유 파일은 `docs/decisions.md`, `docs/handoff.md`, `docs/ui-style.md`다. A가 D-079를 쓴다. B·C는 새 결정 번호를 만들지 않고 PR 본문에 변경을 적는다(UI 규칙이 바뀌면 `ui-style.md`만). D는 PR에 결정 문안을 준비하고 앞 PR 병합 후 최신 main의 마지막 번호 다음으로 맞춘다. 뒤 PR은 충돌 해결 뒤 전체 검사를 다시 돌린다. 병합 순서는 **A → B → C → D**, `handoff.md`는 통합 담당이 한 번 합친다.

## 작업 A · 사용성 1차 반영(구현됨, 미커밋)

**산출물**은 이미 구현한 변경의 초안 PR이다. 기준은 `origin/main` 0afd24a.

변경 내용(재검토 대상):

1. 분석 `rule-0.20`(`backend/analysis/rules.py` `_segments`): ‘…우대’ 칸과 안내 제목만 ‘ / ’로 붙은 줄(‘- 군필자 우대 / 제출서류 및 채용진행 과정’)은 ‘…우대’ 칸을 우대 구절로 읽는다. 뒤 칸에 조건 단서가 있으면 예전처럼 모호. `_TAIL_NOTICE` = `INFO_LINE` + 제출서류·채용진행·진행과정.
2. 상세 결론 ‘확인 필요 N개 · …’: 항목 이름이 없는 직접 확인 줄은 원문 앞 14자(`verdictEvidenceChars`)로 보인다(`report_screen.dart` `verdictCondition`).
3. 관심 분야 단계: 학과 추천 칸에 나온 분야는 아래 목록에서 빼고 제목 ‘그 밖의 분야’.
4. 학교를 바꾸면 고른 학과가 새 학교 학과일 때는 남기고, 아니면 지운 뒤 학과 칸 아래 안내 ‘학교가 바뀌어 학과 선택을 지웠습니다. 학과를 다시 골라 주세요.’
5. 오늘 탭으로 돌아오면 홈을 다시 받는다(`main.dart` `_select`, 이미 오늘 탭이면 받지 않음).
6. 홈 구역 이름 ‘마감이 먼 맞춤 공고’ → ‘그 밖의 맞춤 공고’(구역 규칙은 그대로). `ui-style.md` 함께 바꿈.

할 일:

1. diff를 다시 읽고 위 6개 외 변경이 없는지 확인한다. 화면 읽기(Semantics)에서 결론 줄 앞 14자 잘림이 ‘…’로 읽혀도 뜻이 통하는지, 36자 넘는 원문·괄호로 끝나는 원문에서 이상한 자름이 없는지 본다.
2. 12/1 사본(루트 `data/local/interest_tag_1202/copy/pipeline/records.json`)에서 예전·새 규칙의 줄 역할을 비교해 **바뀐 공고 1건(에이치티솔루션)** 을 다시 확인한다. 비교 스크립트는 커밋하지 않는다.
3. 1(관심 분야), 2(결론 줄), 4(학교·학과), 6(홈 구역) 화면을 360 폭·1.3배 글자로 렌더링해 잘림·겹침을 확인한다.
4. Codex는 rule-0.20이 `has_required_location`·`is_llm_condition`·완전성(`extraction_complete`) 판단에 주는 영향, 탭 전환 시 홈 다시 받기가 브리핑·프로필 입력 안내를 다시 띄우지 않는지(`_maybeSetupProfile`·`_maybeShowBriefing`), 다른 탭에서 프로필을 바꾼 경우를 본다.
5. 운영 반영(rule-0.20 서버 배포·재처리)은 이 PR에서 하지 않는다. PR 본문에 ‘운영 재처리 필요(rule-0.19와 함께)’만 적는다.

## 작업 B · 상세에서 저장하면 보던 내용이 아래로 밀림

**관찰(4회)**: 체크리스트를 보다가 저장을 누르자 결론 카드 아래에 ‘내 지원’ 카드(`_CaseCard`)가 생기며 보던 내용이 아래로 밀렸다.

**산출물**: 저장·저장 취소 때 보던 줄이 화면에서 움직이지 않는 상세 화면 PR.

1. 재현 테스트를 먼저 쓴다: 상세(`ReportScreen`)를 체크리스트가 화면 위쪽에 오도록 스크롤한 뒤 저장 → 저장 직전 화면 안에 있던 기준 줄(예: 체크리스트 첫 줄)의 화면 y 좌표를 저장 전후로 잰다. 지금은 카드 높이만큼 내려가는 것을 확인한다.
2. 고치는 방향(추천): 카드가 **현재 보이는 영역보다 위에** 생기거나 사라지면 같은 프레임에 스크롤 위치를 카드 높이만큼 보정해 기준 줄이 그대로 있게 한다. 카드가 화면 안에 보이는 위치(스크롤 맨 위 근처)면 지금처럼 그 자리에 나타나도 된다. 애니메이션 줄이기 설정을 따른다. 다른 방법(카드 자리 미리 비우기 등)을 쓰면 이유를 PR에 적는다.
3. 지켜야 할 것: ‘달력에서 보기’ 스낵바, 첫 저장 알림 안내 창(#214), 판정 늦게 도착(`_eligPending`) 시 자리표시가 바뀌는 경우에도 기준 줄이 크게 튀지 않는다. 판정 도착에 따른 높이 변화는 이번 범위 밖이면 그대로 두고 PR에 적는다.
4. 완료 기준: 저장·저장 취소 각각 기준 줄 y 변화 ≤ 1px(스크롤 맨 위가 아닐 때), 맨 위일 때는 카드가 보인다. 360·411 폭, 1.0·1.3배 글자에서 테스트 통과.

## 작업 C · 달력 저장 공고 말풍선이 첫 주를 가림

**관찰(4회)**: 12/2 기준, 저장 2건(12/11, 12/31 마감) 상태에서 상세에서 저장 → 달력에서 12월 31일 ‘마감’ 표시를 확인할 때 저장 공고 말풍선이 첫 주(오늘 포함)를 가렸다.

**산출물**: 말풍선이 오늘이 든 주와 마감일 칸을 가리지 않는 달력 PR.

1. 먼저 재현한다. `calendar_screen.dart`의 띠·말풍선(`_bubbleOn`, 말풍선 위치 계산 `bubbleDay`)을 읽고, 기준일 2026-12-02, 마감 12/31(달 마지막 주)·12/11 저장 상태와 ‘달력에서 보기’로 들어온 경우를 테스트 렌더링으로 그려 어느 칸을 가리는지 기록한다. 재현이 안 되면 조건(폭·글자 배율·한 달 6주 배치)을 바꿔 보고, 끝내 안 되면 그 사실과 시도 조건을 PR 대신 보고한다.
2. 고치는 방향(추천): 말풍선은 대상 칸의 위·아래 중 **오늘이 든 주와 마감일 칸을 가리지 않는 쪽**에 둔다. 둘 다 가리면 달력 아래 영역(달력 밖)에 붙인다. 말풍선 표시 시간·띠 애니메이션(D-066)은 바꾸지 않는다.
3. 완료 기준: 12월(6주 배치 포함)·마감이 첫 주·마지막 주인 경우, 360·411 폭, 1.0·1.3배 글자, 라이트·다크에서 오늘 칸과 마감일 칸이 말풍선에 가리지 않음을 테스트로 확인(말풍선 사각형과 두 칸 사각형이 겹치지 않음). 전후 PNG를 PR 검토 요청에 첨부 경로로 남긴다(커밋하지 않음).

## 작업 D · 저장함·달력에서 연 상세의 ‘추천’ 줄 (팀장 승인 2026-12-03)

**관찰(3·4·5회)**: 공고 탭에서 연 상세에는 결론 카드 ‘추천 ○○ 관련’ 줄이 있는데, 저장함에서 다시 열면 사라진다.

**원인**: 목록을 거치지 않은 상세는 판정을 `GET /v1/notices/{id}/eligibility`(D-073)로 받는다. 이 응답에는 `reason_codes`가 없어(D-073이 ‘점수·추천 이유 없음’으로 정함) `homeReason`이 빈 값을 낸다. ‘추천 이유’ 구역(`_Reasons`)은 `_recFromList`일 때만 보인다. 앱의 `Recommendation.fromJson`은 이미 `reason_codes`가 있으면 읽는다.

**공통 계약 변경**이며 D-073의 일부를 바꾼다. 팀장 승인(2026-12-03, 이 절 D.1~D.4) 받음. AGENTS.md §3 나머지 절차를 따른다: 이유·영향(생산자 API, 소비자 앱)·호환성을 PR에 적고, 같은 PR에서 아래를 모두 바꾼다. 결정은 새 번호(최신 main 마지막 다음)로 남기고 D-073 상태 줄에 ‘이유 코드는 D-0xx로 추가’를 덧붙인다.

### D.1 계약·문서

- `contracts/notice_eligibility_response.schema.json`: `properties`에 `reason_codes` 추가(`$ref: recommendation_item.schema.json#/properties/reason_codes`), **`required`에는 넣지 않음**(옛 서버 응답도 유효). description의 ‘추천 점수·이유 없음’ → ‘추천 점수 없음. 추천 이유는 선택’. `score`는 계속 금지
- 응답에 `schema_version` 필드는 없다. 선택 필드 추가라 버전은 올리지 않는다(SPEC `unconfirmed_values` 선례)
- `fixtures/invalid/notice_eligibility_response/extra_reason_codes.json` → `fixtures/valid/notice_eligibility_response/needs_check_with_reasons.json`으로 옮기고 `_expect` 제거. 비정상 예로 `reason_codes`에 모르는 코드(`eligibility_not_met` 등)를 넣은 파일 추가. `extra_score.json`은 그대로
- `SPEC.md` §7 표 `get_notice_eligibility` 줄에 ‘reason_codes(선택, 추천 목록과 같은 계산)’ 추가. `contracts/README.md` 설명 줄 같은 취지로. `docs/eligibility-anywhere-spec.md` 머리에 이후 변경 한 줄

### D.2 서버

- `backend/recommendation/ranking.py`: `recommend()` 안 이유 코드 계산(관심·직무·전공 일치, 졸업생 진로 `major_prior_match`, `deadline_timing`, `eligibility_*`)을 함수 하나(예: `reason_codes_for(notice, profile, status, today)`)로 빼고 `recommend()`도 그 함수를 쓴다. 목록 응답은 바이트 단위로 그대로여야 한다(기존 테스트로 확인)
  - 맞춤 모드가 아니거나(`has_personal_input` 거짓) 점수가 없으면 개인 이유 없이 `eligibility_*`만
  - `not_met`이면 `eligibility_*` 코드를 넣지 않는다(목록은 not_met을 빼서 해당 코드가 없음, 새 코드는 만들지 않음)
- `backend/api/app.py` `get_notice_eligibility`: `reason_codes_for(notice, profile, status, deps.today_kst())`를 응답에 넣는다. 추천 제외 규칙(학교 공지 숨김·마감 지남 등)은 지금처럼 적용하지 않는다
- 테스트 `backend/api/tests/test_notice_eligibility.py`: (1) 같은 공고·프로필로 `/v1/recommendations` 항목과 판정 응답의 `reason_codes`가 같다, (2) 프로필 없음 → 개인 이유 없음, (3) not_met 공고 → `eligibility_*` 없음, (4) 스키마 통과

### D.3 앱

- `report_screen.dart` 919행 `_Reasons` 조건에서 `_recFromList`를 빼고, 대신 개인 이유 코드가 있을 때만(`reasonParts(rec).$1`가 비지 않거나 `major_prior_match`) 보인다. 공유 글(`widget.shared`)은 그대로 제외
- 결론 카드 ‘추천’ 줄(`homeReason(rec, personalized: true)`)은 그대로. 옛 서버(필드 없음)면 지금처럼 줄이 없다
- `cached_repository.dart`의 판정 캐시가 프로필 저장 뒤 비워지는지 확인(안 비면 이유가 옛 프로필 기준으로 남음). 안 비면 프로필 저장 때 판정 캐시도 버린다
- `models.dart` 주석 ‘판정 응답에는 reason_codes가 없다’ → ‘있을 수도 없을 수도 있다’
- 테스트: 같은 공고를 목록 경로(`recommendation` 넘김)와 판정 경로(`getEligibility`가 `reason_codes` 포함)로 열어 결론 카드 세 줄(조건·마감·추천)과 ‘추천 이유’ 구역 문장이 같다. 판정 응답에 `reason_codes`가 없으면 ‘추천’ 줄·구역 없음. 가짜 저장소는 `test/` 안의 기존 판정 가짜를 넓힌다

### D.4 완료 기준과 운영

- `uv run pytest -q`, `uv run python tools/validate_contracts.py`, `flutter analyze --no-pub`, `flutter test --no-pub` 통과. 결과 수치를 적는다
- 서버 배포는 하지 않는다. 배포 순서는 서버 먼저(옛 앱은 새 필드를 무시) → 앱 빌드. PR에 ‘배포 뒤 저장함에서 연 상세의 추천 줄 확인, 되돌릴 곳은 배포 직전 리비전’을 적는다

## 이번 루프에 넣지 않는 것

- **운영 반영**: rule-0.19 꼬리표 재처리(D-075 선별 재처리, 미리보기 팀장 확인)와 rule-0.20을 A 병합 뒤 함께 한다. 서버 배포·배치 폴더 갱신은 팀장 지시로 통합 단계에서.
- **같은 링커리어 공고 두 게시글**(다산크루 367193·367139, 제목이 많이 달라 #202 규칙에 안 걸림): 교외 중복 판정 규칙 변경이라 오탐 위험 측정이 먼저. 동결 뒤.
- **학교 채용 게시판 공통 ‘필독 공지사항’ 그림이 포스터로 뽑힘**: 글마다 새 주소로 올라와 주소로 거를 수 없음(해시 제외는 11/24 결정). 동결 뒤.
- **졸업 예정자 대상 여부가 체크리스트에 없음**: 원문에 없으면 추정하지 않는다(데이터 정확성 규칙).

## 통합 · 루프가 끝난 뒤

밤 루프 목록에 넣지 않는다. 병합된 PR을 담은 최신 main으로 앱 검사를 다시 돌리고, `docs/deploy-runbook.md` §6대로 APK를 빌드해 전용 에뮬레이터에서 기록지의 5개 장면(게스트 프로필 없음 저장, 프로필 입력→브리핑→저장, 관심 분야·학교 입력, 오늘 탭 새 맞춤 공고 저장, 공고 탭 저장 뒤 오늘 탭)을 다시 본다. 결과는 루트 `data/local/user_test_round1/`의 기록지를 복사해 2차로 쓴다. 보고에는 **로컬 검증 / 실제 운영 반영 / 실제 기기 확인 / 남긴 일**을 나눠 적는다.
