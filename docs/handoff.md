# 인수인계 (handoff)

마지막 갱신: 2026-12-13 (홈 첫 화면에 지난 추천 목록 표시, D-097 추가 결정), 2026-12-11 (홈 대기 움직임 D-097 #263·달력 저장 표시 #262 병합, 시연 APK 0.10.73 폰 설치), 2026-12-11 (외부 찾기 지어낸 결과 막기 #258, 서버 00037), 2026-12-11 (학교 밖 찾기 저장을 web_search로 구분 D-095, PR #256 병합·서버 00036·폰 확인), 2026-12-11 (교외 같은 공고 추천 목록 하나만, D-096, PR 검토 중), 2026-12-11 (움직임 빈 곳 채우기, PR #253 검토 중), 2026-12-06 (넘긴 공고 마감 알림 한 줄·끄기, PR 검토 중), 2026-12-06 (넘긴 공고 결과 화면 본문 칸·본문 고치기 D-091), 2026-12-04 (앱 버전 표시를 빌드 버전으로, 기능 첫 1회 말풍선 D-085, 알림 받을 때 고르기·넘긴 공고 알림 D-084), 2026-12-03 (2차 화면 정리 D-081~D-083·판정 추천 이유 D-080, 통합 APK 0.10.48), 2026-12-03 (1차 사용성 시험 반영 D-079), 2026-12-02 (공고 탭 필터·정렬 D-077), 2026-12-01 (12/1 UI 점검 반영 A–D: 판정 유지 D-073 병합·서버 00030, 첫 저장 창 #214, 브리핑 범위 D-051 #216, 저장함 D 진행 중, 통합 APK 0.10.45·에뮬레이터 확인), 2026-11-30 (카톡 캡처 인식 정리·안내 글 구분 D-068 PR #198 검토 수정, 이미지 미확인 D-065 반영·서버 00021~00024 배포 기록, 서버 00018·00019·00020 배포 기록, 카톡 후속 D-060, 카카오톡 공고 수동 전달 #172, 교외 출처 확대 #173)

## 홈 첫 화면에 지난 추천 목록 표시 (2026-12-13, feat/home-last-list, D-097 추가 결정)

- 앱만 변경했다. Firebase uid가 확인되는 세션에서 기본 추천 응답 원문 한 건을 shared_preferences에 저장한다. 검색·분류 결과는 제외한다.
- 홈 첫 요청 전에 저장본을 동기로 한 번 읽는다. 같은 계정의 3일 이내 기록만 쓰고, 첫 프레임부터 기기에 기록한 지원 상태를 반영한다. 서버 응답과 오류가 우선한다. 로그아웃·탈퇴 뒤 늦게 온 응답은 저장하지 않는다.
- 포스터 확대 시험은 스크롤 위치가 화면에 반영된 후 누르도록 시험 코드만 수정했다.
- 앱 디렉터리에서 `flutter analyze` 이슈 없음. `flutter test` 1,277건 통과, 로컬 API 미설정으로 2건 건너뜀. 합성 데이터 로컬 API를 `GWITTIM_LIVE_API`로 지정해 `flutter test` 재실행, 1,279건 모두 통과. 큰 글자 시험에서 `CoverStrip` 스와이프 경고 1건이 남았다.
- 팀장 검토와 병합 대기. APK 빌드·폰 확인은 별도 지시 전까지 미실행. 부스의 새 게스트는 저장본이 없어 서버 응답을 기다린다.

## 홈 대기 움직임 (2026-12-11, feat/idle-home-motion, D-097)

- 상태: PR #263 main 병합(2fc64ab, 12/11). 결정 번호는 main에 D-094~096이 먼저 들어가 D-097. 명세 `docs/idle-home-motion-1211-spec.md`. 앱만, 서버·계약 변경 없음
- `home_idle_motion.dart`(`HomeIdleMotion`): 1.5초 박자 하나로 카드 넘김(홀수 박자)·배지 튀기(4박자마다). 조건은 `HomeScreenState`가 알려 줌(`active`·위 화면 없음·앞에 있음·받기 끝·애니메이션 줄이기 꺼짐). `HomeShell`이 `active: _tab == 0`을 넘김
- 스크롤 컨트롤러는 7일 안 주 카드 줄에만 붙임('다음 마감' 한 장 줄에는 없음)
- 시험: `test/flutter_test_config.dart`가 모든 시험에서 `homeIdleMotionEnabled`를 끄고 `home_idle_motion_test.dart`만 켬
- 알아둘 것: 시험에서 타이머가 시작한 움직임은 다음 프레임부터 흐름 → 시간을 보낼 때 50ms씩 나눠 pump
- 시험 설정은 `tool/flutter_test_config.dart`에도 있음(ui_render·wrap_probe 캡처에 움직임이 섞이지 않게)
- 시험 APK: `data/local/apk/gwittim-0.10.64+70-demo-idle-home-motion-wip.apk`(0.10.64+70, 릴리스, 개발 서버, `GWITTIM_DEMO=true`, 커밋 전 작업 트리), SHA-256 `a5eb707c2b2142587da2bd7e7272f9ef17af2938732c528ff6ee63ef5d078ad9`. 12/11 02:07 팀장 폰에 덮어 설치(0.10.63 motion-gaps → 0.10.64, 팀장 승인)
- 폰 확인(12/11, 화면 녹화 30초를 ffmpeg freezedetect로 잼): 손 뗀 뒤 5.1초에 배지 0.47초 튐, 그 1.5초 뒤 카드 0.44초 넘김, 카드 3초·배지 6초 간격, 8초 누르고 있는 동안 움직임 없음, 손 뗀 뒤 약 5초에 배지부터 다시 시작. 배지 프레임에서 올라갔다 내려오는 모양 확인
- 로고 보내기(12/11 팀장 결정 '웅크렸다 내뱉기'): 4박자마다 묶음 컨트롤러 하나(810ms)를 돌려 로고(0~560ms, `homeLogoSend`)·배지(330~810ms)를 `Interval`로 나눔. `_Header`에 `send`·`logoKey`(목록 머리줄만, 불러오는 동안 머리줄은 안 움직임). 조건 `canCue` = 브리핑 있음 + 로고·캡슐 둘 다 절반 넘게 보임
- 로고 넣은 APK: `data/local/apk/gwittim-0.10.65+71-demo-idle-home-motion-wip.apk`(0.10.65+71), SHA-256 `fdd7312f2b316ed88863c84fd87f23f53f71198954a12e1e3c63d564b49f4e2a`. 12/11 02:44 폰에 덮어 설치(0.10.64 → 0.10.65). 녹화로 로고 0.52초(움츠림·왼쪽 기욺 → 부풂·오른쪽 기욺 → 제자리) → 0.31초 뒤 배지 0.48초 → 로고 시작 1.49초 뒤 카드, 6초 간격 확인
- '5초 지나도 안 움직임' 보고(12/11) 결론: 기능 문제 아님. 새벽 2:52는 motion-gaps 작업이 같은 번호 0.10.65+71을 덮어 설치(02:46 빌드)했고, 20:44는 폰에 main 기준 0.10.72+78(ee97694, 16:56 설치)이 깔려 있었다. 둘 다 대기 움직임 코드가 없는 빌드. 기록 빌드 0.10.68+74(c421162 + idle-home + popup-polish, worktree idle-log-build)에서 12분 사용 동안 멈춤 없음, 다만 새벽 3:00에 카드 줄만 멈춘 경우 1회(카드 줄이 절반 넘게 안 보인다고 판단, 재현 안 됨). 임시 기록 줄은 걷음. 이 기능이 폰에 남으려면 main 병합이 필요(다른 작업이 main 기준 APK를 덮어 깔면 사라짐)
- 검증(로고 추가 뒤): `flutter test` +1205 ~2 -2(기존 실패 2건 그대로, 새 시험 23개 중 로고 관련 3개 추가), `flutter analyze` 0건, `flutter test tool/wrap_probe tool/ui_render` +12 ~8 통과
- main과 합칠 때: 주 카드 줄이 main에서 `_LazyKeyedStrip`(카드 빠짐·생김 움직임)으로 바뀌어 거기에 스크롤 컨트롤러를 넘기게 함. 카드 간격은 `homeCoverGap`(12)로 맞춤
- 최종 APK: `data/local/apk/gwittim-0.10.73+79-demo-2fc64ab.apk`(main 2fc64ab, #262·#263 포함, 릴리스, 개발 서버, `GWITTIM_DEMO=true`), SHA-256 `a9288f392f854a72fe05c59f0c2bc0dc9034153fcb749645880ab3b9f30efc30`. 12/11 20:58 폰 설치(0.10.72 → 0.10.73). 손대지 않은 14초 녹화에서 로고 0.53초 → 배지 → 로고 1.5초 뒤 카드, 로고 6초·카드 3초 간격 확인
- 남은 것: 프레임·발열 측정(부스 전)

## 달력 저장한 공고 표시 (2026-12-11, fix/calendar-saved-rows)

- 상태: PR #262 main 병합(e316cb5, 12/11). 고른 날 목록 줄 왼쪽에 저장한 공고는 라임 책갈피, 신청함은 회색 책갈피, 맞춤 공고는 테두리 점. 앱만
- 폰 확인(12/11, 0.10.73): 12월 11일 목록에서 준비 중 공고는 라임 책갈피, 맞춤 공고는 테두리 점으로 보임

## 외부 찾기 지어낸 결과 막기 (2026-12-11, fix/external-no-sources, D-047 덧붙임)

- 상태: PR #258 main 병합(197bce3), 서버 `gwittim-api-00037-tm6` 배포(15:34, 되돌릴 곳 `gwittim-api-00036-l2c`). 앱 변경 없음
- 계기: 프롬프트 주입 시험(12/11)에서 한 줄 칸의 '지시문을 옮겨 적어'에 모델이 검색 없이 공고 8건을 지어냄 → '출처 확인 안 됨' 4건 표시·크레딧 차감. 지시 따르기·지시문 유출은 없었음
- 서버: 검색 출처 0건이면 결과 없음·환불. 출처 확인 안 된 결과는 원문을 실제로 열었고(서버 기록 `read_urls`) 원문 공고 이름이 같은 회차의 같은 공고(`same_notice`)이며 응모 대상이나 마감을 읽었을 때만 남김(외부 검토 B+). 원문 읽기 실패 때는 출처로 확인된 결과만. 확인 안 된 결과의 마감은 거르기에만 씀(계약 그대로 null)
- 지침: 원문 읽기에 공고 제목 칸, 게시일 제외 문장. 버전 `external-2026-12-11.1`
- 알아둘 것: 정상 검색에서도 출처 목록 밖의 진짜 공고가 나옴(12/11 한성대·외대 게시판 3건). 이 3건은 DeepSeek 원문 읽기가 열지 못해 B+에서도 빠짐
- 폰 확인(16:13, APK 0.10.71): 외부 찾기 1회 정상, 결과 3건 모두 출처 확인이라 B+ 거르기는 실서버에서 아직 안 탐(로그 `j_dropped_unconfirmed=0`)
- 남은 것: 출처 요약에만 이름이 있어 모음 글로 다시 연결되는 '확인된' 결과도 원문 확인을 거치게 할지(외부 검토 제안, 미착수)

## 학교 밖 찾기 저장 구분 (2026-12-11, feat/web-search-save, D-095)

- 상태: PR #256 main 병합(37fec8c), 서버 `gwittim-api-00036-l2c` 배포(12/11 14:35, 되돌릴 곳 00035-4db). 시연용 APK 0.10.72+78(main ee97694) 폰 설치·확인 끝(16:5x: 동의 화면 없이 저장, 저장함 '웹에서 찾은 공고', 결과 화면, 원문 열기, 시험 글 삭제). 명세 [web-search-save-1211-spec.md](web-search-save-1211-spec.md)
- 계기: 웹 찾기 결과 '저장'이 카톡 붙여넣기(`paste`)와 같이 들어가 카톡 동의 화면·'카톡에서 넘긴 공고'·'본문 고치기'가 보임(D-070 한계)
- 계약: `shared_notice_request` 입력 방법 `web_search`(동의 버전 넣지 않음, 그 밖은 필수), 응답 `input`에 `web_search`, fixture 4개
- 서버: `web_search`는 동의 비교·개인 알림 거르기 건너뜀, 웹 주소 필수, 원문 주소는 가리지 않고 주소 밖만 가림(주소 안 'YYYYMMDDNN' 번호가 학번으로 가려지던 것), evidence '웹에서 찾아 저장한 날', 문서에 동의 버전 없음. 학습 미사용
- 앱: 저장 때 카톡 동의 화면 없음, 저장함 '웹에서 찾은 공고' 묶음(저장한 공고 → 웹 → 카톡), 결과 화면 출처 '웹에서 찾은 공고'·'저장'·본문 칸 없음·'원문에서 보기/확인하기', 하루 상한 문구 따로, 머리줄 '저장 N · 웹 K · 카톡 M'(0인 칸 뺌). 공용 `ScreenHeader`는 제목 한 줄 고정·오른쪽 글 줄어듦(360·1.3배에서 '저장한 공고'가 접혀 잘리던 것)
- 문서: SPEC 0.36, D-095(D-070 2번 바뀜 표시), agent-privacy-spec §12.1, legal/privacy.md 초안, kakao-manual-share-spec, contracts·fixtures README
- 검증: `uv run pytest` 1241 통과·4 건너뜀, `validate_contracts` 통과, `flutter analyze` 0건, `flutter test` 1234 통과·2 건너뜀·2 실패(text_scale 포스터 확대 기존 실패). 렌더 `tool/ui_render/zz_web_search_render_test.dart`(360 × 1.0·1.3 × 라이트·다크, 예외·넘침 0, 출력 `data/local/web_search_save_1211`, paste 항목을 변경 전 모습으로 함께 뽑음). 에뮬레이터·폰 미확인
- 반영 순서: 서버 00036 → APK 0.10.72 끝. 예전 APK는 새 서버에서 그대로 동작
- 남은 것: 게시된 처리방침(구글 문서) 반영(팀장). 예전에 `paste`로 저장된 웹 결과는 카톡 묶음에 남음(옮기지 않음)
- 겹침: 미커밋 worktree `popup-polish`(share_flow.dart·saved_screen.dart)·`idle-home-motion`(main.dart)과 같은 파일을 고침. 나중에 병합하는 쪽이 충돌을 푼다

## 교외 같은 공고 추천 목록 하나만 (2026-12-11, claude/dedupe-external-af46ea, D-096)

- 서버만(`external_match.same_notice` 보강, `recommend`에서 같은 교외 공고 건너뜀, rank-0.9). 계약·저장 데이터 변경 없음
- 알아둘 것: 로컬 `data/local/notices.json`의 `publication_status`는 D-048로 Firestore에서 내린 중복도 published로 남는다. 공개 목록을 흉내 낼 때 이 칸만 믿지 말 것
- 검증: `uv run pytest` 전체 통과, 12/11 Firestore 공개본·로컬 기록으로 세 프로필 상위 10·50 중복 0
- 남은 것: Cloud Run 배포(부스 전), 배치 폴더 갱신 여부 결정, 마감이 다른 같은 공고(메카이브 Y.Class 두 글)는 그대로

## 움직임 빈 곳 채우기 (2026-12-11, feat/motion-gaps, D-094)

- 상태: 구현·시험 끝, PR #253 검토 중(worktree `.claude/worktrees/motion-gaps`, origin/main c421162 기준)
- 공용 위젯(`components.dart`): `GwMotion`(220ms), `GwReveal`(펼침·접힘), `GwKeyedFlex`(줄 빠짐·생김), `GwSize`, `GwSwap`(글자 바뀜: 옛 글이 사라진 뒤 새 글, 겹치지 않음), `GwFade`(내용 교체), `GwIconSwap`, `GwChevron`. `AnswerChip`·`Pill` 색, `SoftButton` 글, `SectionTitle` 건수, `ScreenHeader` 오른쪽 글도 움직임
- 화면: 내 정보(마감 알림 '알림 받을 때', 권한 안내, 동의 철회 줄, 크레딧 숫자, 프로필 입력 단계·안내), 크레딧, 첫 1회 말풍선 닫기, 로그인 ↔ 앱 전환, 브리핑 진로 추천 답, 공고 탭(칩 색·글, 검색 칸, 목록 교체), 외부 찾기 단계 전환·저장 버튼, 공고 상세(저장 아이콘, 내 지원 카드, 다음 할 일, 충족 펼침, 근거 더 보기, 넘긴 글 전체 보기, 알림 끄기), 넘기기·저장함(미리 보기·주의 줄, 줄 삭제, 북마크), 달력(고른 날 색, 목록 교체, 달 넘김 밀림, 오늘 버튼), 상세 분석(할 일 체크, 내 지원 상자, 받은 분석 버튼), 홈(커버 카드 빠짐, 구역 교체, 브리핑 숫자, 펼침 글, 안내 카드 닫기, 첫 할 일 '저장 중')
- 손대지 않음: 탭마다 바뀌는 바탕색(들어오는 화면 바탕이라 탭 전환과 함께 바로 바뀜), 화면 처음 열 때 뼈대 → 내용, 이미 명세로 움직이던 장면들
- 검증: `flutter analyze` 이슈 없음, `flutter test` 1219 통과·2 실패(text_scale '포스터 상세 확대·복귀' light·dark, origin/main c421162에서도 같은 실패)
- 학교 밖 기회 찾기 '찾는 중'을 상세 분석 기다림 화면처럼(말풍선·진행 띠·단계 3줄·칩·'찾기 완료'). 공용 조각 `wait_steps.dart`(상세 분석도 같이 씀). 상세 분석 진행 띠가 안 보이던 것·칩이 줄 폭으로 늘어나던 것도 함께 고침
- 화면 없이 그린 장면(411 폭)으로 확인: 내 정보 마감 알림 끔·켬 0~260ms, 찾는 중 0.3·2·5.5·11초와 응답 뒤 0.2·0.65초(라이트·다크). 임시 시험은 지움
- 시험 APK: `data/local/apk/gwittim-0.10.65+71-demo-motion-gaps.apk`(0.10.65+71, 릴리스, 개발 서버, `GWITTIM_DEMO=true`, feat/motion-gaps), SHA-256 `39e92adf58ec24da090ac4d98bb94598f08a86a432a1e649c93ea18b8e97953d`. 12/11 팀장 폰에 덮어 설치. 폰 화면 녹화로 달력을 밀어 넘길 때 오른쪽 위 'N월 마감 N건'이 옛 글이 사라진 뒤 새 글이 나타나는 것(겹치지 않음) 확인
- 폰(0.10.64): 지금 계정이 프로필 없는 상태라 내 정보는 첫 질문 화면, 외부 찾기는 프로필이 있어야 시작돼 두 곳은 폰에서 못 봄(프로필을 넣지 않음)
- 남은 것: 프로필 있는 계정으로 폰 화면·프레임 확인, PR 검토·병합

## 안내 글 줄바꿈 정리 (2026-12-08, fix/tip-line-breaks)

- 앱만, 서버·계약 변경 없음. 본선 체험 세션 전 다듬기
- 공용 위젯 `GuideText`(`components.dart`)와 `guideSentences`(`format.dart`): 문장마다 새 줄, 여러 줄 문장은 줄 길이를 고르게. 규칙은 `docs/ui-style.md` §2 줄바꿈
- 적용: 첫 1회 말풍선, `TipBubble` 설명, 내 정보(프로필 카드 안내·화면 모드·마감 알림·알림 받을 때·탈퇴 안내), 상세 분석 안내, 브리핑 안내 2곳, 크레딧 내역 안내, 외부 찾기 개인정보 안내, 공고 필터 안내, 프로필 시작 화면 설명, 홈 넘기기 안내 스낵바, 체크리스트 메모·자격 미확인 안내
- 문구 줄임(내 정보 > 마감 알림): '저장하거나 넘긴 공고에 알림이 옵니다. 알림 예약은 이 기기에만 저장됩니다.', 알림 받을 때 '알림은 모두 오전 9시에 옵니다. 오전 10시 전 마감은 전날 저녁 8시에 옵니다. 할 일이 남은 '준비 중' 공고는 7·3일 전에도 옵니다.'(D-084 문구를 줄임, 12/8 팀장 확정. 360 폭에서 문장마다 한 줄)
- 검증: `flutter analyze` 0건, `flutter test` 1167 통과(2 건너뜀, 새 시험 4), `tool/wrap_probe`로 360·384·393·412 폭 줄 확인. 폰 확인 미실행
- 알아둘 것: 시험에서 안내 글은 `findText`로 전체 글을 찾는다(`find.text`로는 문장 단위만 잡힘)

## 넘긴 공고 결과 화면 마감 알림 한 줄·이 공고 알림 끄기 (2026-12-06, feat/shared-reminder-line)

- 명세: `docs/shared-reminder-line-1206-spec.md`. 앱만, 서버 배포 없음. 공통 계약 변경은 PR #250에서 팀장 승인 → SPEC 0.35(D-061 문단 한 줄)·D-092 기록
- 예약기(`reminders.dart`): 기기 기록 `reminder_muted_shared`, 끈 넘긴 공고는 예약 입력에서 뺌, 목록에 없는 id는 refresh 때 정리, 본문 고치기로 id가 바뀌면 끔을 옮김(`moveSharedMute`), `lineFor(item)`은 최종 예약 계획(상한 60) 안 시각만 셈, 끝나지 않은 저장 공고와 겹치면 겹침으로 알림
- 화면: 일정 칸 아래 `SharedReminderLine`(마감 알림 N개·첫 알림 / 이 공고 알림 꺼짐·다시 켜기 / 내 정보 끔·권한 없음 안내, 안내 글·예약 0개·저장 겹침·예약기 없음이면 없음), 날짜가 있고 본문 고치기가 있으면 '본문 고치기' 안내 캡션
- 검증: `flutter analyze` 0건, `flutter test` 1163 통과(2 건너뜀, 새 시험 15). 폰 확인 미실행
- 알아둘 것: 위젯 시험에서 예약기를 `runAsync`나 `setUp`에서 만들면 끝나지 않음 → 시험 본문(가짜 시간 영역)에서 만든다

## 넘긴 공고 결과 화면 본문 칸·본문 고치기 (2026-12-06, feat/shared-body-edit, D-091)

- 명세: `docs/shared-body-edit-1206-spec.md`. 시연 #4(카톡 캡처 넘기기)에서 결과 화면에 본문이 없던 문제
- 서버·계약: `_item()`이 저장된 가린 본문을 `text`로 줌(없거나 빈 예전 문서는 필드 생략). `shared_notice_response` `$defs/item`에 선택 `text`(minLength 1), `schema_version` 그대로. 샘플 `item_with_text`·`empty_text`. SPEC 0.34
- 앱: `SharedNoticeItem.text`, 결과 화면 결론 카드 아래 `SharedBodySection`(6줄 접힘·'전체 보기'/'접기', 캡처 글만 오탈자 안내, `text` 없으면 칸 없음). 줄 수 측정은 테마 기본 글 스타일을 합쳐 잼(검토 반영)
- 본문 고치기: `ReportScreen(share:)`가 있으면 '본문 고치기' → `ShareConfirmScreen(editing:)`(제목 '넘긴 글 고치기', 버튼 '고쳐서 다시 분석', 캡처 글이면 `ocrEdited: true`). 새 id면 예전 항목 지우기(실패 시 한 번 더, 그래도 실패면 둘 다 남김) → 결과 화면 교체·스낵바 '고친 글로 다시 분석했습니다.' / 같은 id면 확인 화면만 닫음 / 개인 알림·오류면 확인 화면에 기존 안내. 저장함은 넘긴 공고 결과 화면에서 돌아오면 다시 읽음. 넘기기 직후 결과 화면(share_flow)·저장함에서 연 결과 화면 모두 버튼 있음
- 예전 id 연결 확인: 넘긴 공고 기기 알림은 `ReminderController`가 `sharedLoader` 목록으로 다시 맞춤 → 지운 뒤 `afterShare(새 notice_id)`(안내 글이면 `refresh`)로 예전 알림 거둠. 넘긴 공고는 저장·지원 건 기록·상세 분석(할 일 체크)이 없어(`widget.shared == null` 조건) 옮길 것 없음. 홈에는 넘긴 공고 목록 없음
- 검증: `pytest backend` 1230 통과(4 건너뜀), `tools/validate_contracts.py` 정상 샘플 59 통과·잘못된 샘플 69 거부, `flutter analyze` 0건, `flutter test` 1148 통과(2 건너뜀, 본문 칸 8·고치기 9 포함). 에뮬레이터·폰 화면 확인 미실행
- 시험 APK: `data/local/apk/gwittim-0.10.56-demo-shared-body-edit-wip.apk`(0.10.56+61, `GWITTIM_DEMO=true`, 커밋 전 작업 트리), SHA-256 `72d7d8d930aa3ed9cdd01381182ba781cf226028d003fad941118719fc2e376b`. 12/6 16:03 팀장 폰에 덮어 설치(0.10.55 → 0.10.56)·실행 확인. 실서버(00033)는 `text`를 주지 않아 넘긴 공고 결과 화면은 예전 그대로(본문 칸 숨김) 확인, 캡처 `data/local/shared_body_1206/`
- 남은 것: 서버 배포 뒤 폰에서 본문 칸·본문 고치기 확인, 커밋·PR, 시연 #4 다시 녹화(배포 뒤)
- 미커밋(worktree `.claude/worktrees/shared-body-edit`). pytest 임시 폴더 `pytest-of-dlxog/`가 worktree에 남아 있음(삭제 미결정, 커밋 금지)

## 앱 버전 표시 = 빌드 버전 (2026-12-04, fix/app-build-name)

- 문제: 내 정보 '버전'이 `app_info.dart` 상수 `0.10.27`(pubspec 값)로 고정. APK는 `--build-name`으로 버전을 올려 0.10.51 APK에서도 0.10.27로 보임
- 고침: `appVersion = appBuildName ?? '미상'`. `appBuildName`은 Flutter(services)가 빌드 때 넣는 값으로, `--build-name`을 주면 그 값, 안 주면 pubspec version. 새 패키지 없음
- 이제 버전을 올릴 때 `app_info.dart`를 고치지 않음. 시험은 `flutter test`에서 pubspec version이 나오는지 확인

## 기능 첫 1회 말풍선 (2026-12-04, feat/first-tips, D-085)

- 출발: 팀장 12/4 "앱 내에서 기능이 처음 뜨면 알기 힘드니" → 기능 첫 1회 말풍선, 12/5 동결 전. `feat/reminder-choice`(D-084) 위에 만듦
- 앱: `lib/ui/first_tips.dart`(본 기록 `FirstTips`·`FirstTipScope`·`FirstTip`), `main.dart`에서 시작 때 기기 기록을 읽어 앱 전체에 둠. 홈 넘기기 아이콘·지금 할 일, 공고 상세 결론 카드·AI 상세 분석, 저장함 넘긴 공고 다섯 곳
- 시험·샘플(`FirstTipScope` 없음)에서는 뜨지 않음
- 검증(D-084 위): `flutter analyze` 0건, `flutter test` 1094 통과(2 건너뜀, 서버 연동)
- 시험 APK: `data/local/apk/gwittim-0.10.50-demo-first-tips-wip.apk`(0.10.50+55, D-084+D-085, 커밋 전 작업 트리), SHA-256 `381d7fc9ad153689b36446fb89d0c8591e011ae8b4080c70f3244849356b4cb1`. 12/4 팀장 폰에 덮어 설치(0.10.49 → 0.10.50). 테스트 렌더(411 폭, 라이트·다크)로 모양 확인. 12/4 04:1x 폰에서 다섯 곳 확인: 홈 넘기기 아이콘(꼬리가 아이콘을 가리킴) → 닫으면 지금 할 일 → 상세 결론 카드 → 닫으면 AI 상세 분석 → 저장함 넘긴 공고(꼬리 아래)
- 촬영 때 말풍선을 다시 보이려면 앱을 지우고 설치(덮어 설치는 본 기록이 남음)

## 알림 받을 때 고르기 · 넘긴 공고 알림 (2026-12-04, feat/reminder-choice, D-084)

- 출발: 12/9 최종 점검 계획 T2(알림 A안, 팀장 12/3 결정). 결정은 [decisions.md](decisions.md) D-084, SPEC 0.32
- 앱: `lib/data/reminders.dart`(시점 고르기 `reminderChoices`·`defaultReminderTimings`, 1일 전, 넘긴 공고 입력, 예약 확인 알림), `local_notifier.dart`(`showNow`, 예약만 지우기), 내 정보 '알림 받을 때' 칩, 넘김(`share_flow`)·외부 찾기 저장 뒤 `afterShare`, 저장함 넘긴 공고 지움 뒤 다시 맞춤
- 검증: `flutter analyze` 0건, `flutter test` 1080 통과(2 건너뜀, 서버 연동)
- 시험 APK: `data/local/apk/gwittim-0.10.49-demo-reminder-choice-wip.apk`(0.10.49+54, 릴리스, 개발 서버, `GWITTIM_DEMO=true`, 커밋 전 작업 트리), SHA-256 `a3a2d49dd58620c140ae173883acf620aaa5e355b01a52aeef794f99bfce6fa5`. 12/4 03:3x 팀장 폰에 덮어 설치(0.10.48 → 0.10.49). 폰에서 내 정보 '알림 받을 때' 칩 표시·선택 확인: '1일 전'을 켜면 기기 알람에 1/26 09:00(1/27 마감 공고)이 더해지고 끄면 빠짐, 확인 뒤 처음 값으로 되돌림
- 12/4 04:13 폰(0.10.50)에서 저장 직후 예약 확인 알림 확인: '마감 알림 1개 예약 / 2026 힐링충남 관광 정책 아이디어 공모전 · 첫 알림 12월 4일(금) 오전 9시', 누르면 그 공고 상세가 열림. 저장 취소하니 12/4 09:00 기기 알람도 빠짐(시험 저장은 취소해 되돌림)
- 남은 일: 넘긴 공고 알림은 폰 미확인(넘기면 서버에 글이 남아 하지 않음). 서버·계약 변경 없음

## 2차 화면 정리 · 판정 추천 이유 (2026-12-03, D-080~D-083)

- 출발: 12/3 팀장 피드백(SEED Design 참고 시선 순서, 공고 상세 배치, 채용공지 공통 안내 그림). 결정은 [decisions.md](decisions.md) D-080~D-083, 화면 세부는 [ui-style.md](ui-style.md)
- D-080 1건 판정 응답 `reason_codes` 선택 필드(#228, 서버 00032 배포): 저장함에서 연 상세에도 추천 줄
- D-081 명지 채용공지 공통 '[필독 공지사항]' 그림은 포스터로 쓰지 않음(#231, SPEC 0.31). 목록 `backend/collectors/mjc_www/common_images.py`는 사람 확인분만 손으로, 미리보기 `python -m backend.collectors.mjc_www.common_images_preview <notices.json>`. 배치 폴더 3303e21, 기존 10건 운영 반영·12/3 18시 배치 뒤 Firestore 10/10 유지 확인(배포 기록 #232)
- D-082 공고 탭 흰 목록·도구/고르기 칩, 홈 첫 할 일 카드·'그 밖의 맞춤 공고' 한 구역·같은 이유는 구역 아래 한 줄(#233), 홈 첫 화면 병렬 불러오기·미리보기(#234)
- D-083 공고 상세: 판단 → 요약 → 조건 → 일정 → 포스터 순서, 마감은 머리 상태 줄 한 번('모집 중 · 12월 10일 마감(D-8)', null은 '마감일 미상', 미확인은 '상태 미확인'), '확인 필요' 아래 원문 근거 이유 한 줄, 상세 분석 예시 2배속(#235)
- 검증(main 5db2e91 기준): `flutter analyze` 0건, `flutter test` 1069 통과(2 건너뜀). 서버 쪽은 main 6335165에서 `uv run pytest` 1190 통과(4 건너뜀)·`validate_contracts` 통과(이후 서버 변경 없음)
- 통합 APK: `data/local/apk/gwittim-0.10.48-demo-5db2e91.apk`(0.10.48+53, 릴리스, 개발 서버, `GWITTIM_DEMO=true`, main 5db2e91), SHA-256 `e7e3023ea7318d078331a37767a5cf56b8f8144936d38e59f95076f2228b351e`. 에뮬레이터 Medium_Phone(1080×2400, 라이트, 글자 1.0, 전자공학과 2학년 프로필·저장 건 있음)에 덮어 설치해 확인: 홈 '그 밖의 맞춤 공고' 아래 '관심 분야 전자·하드웨어 관련 3건'과 다른 이유 줄만 셋째 줄, 공고 탭 도구/고르기 칩·흰 목록·채용공지 포스터(공통 그림 아님), 상세 머리 상태 줄('모집 중 · 12월 10일 마감(D-7)', '상태 미확인 · 마감일 미상')·'내 지원' 날짜 없음·'직접 확인 · 경력: … 외 2개'. 첫 할 일 카드(저장 없는 프로필)·다크·1.3배·상세 분석 애니메이션은 에뮬레이터에서 안 봄(테스트 렌더로만). 폰 미설치
- 남은 일: 팀장 폰 설치·확인, 동결 뒤 과제(교외 중복 다산크루, 졸업 예정자 여부, 요약 '얻는 것' 지침, 상세 추천 줄 '관심·직무·전공' 줄임말, 공고 탭이 없어진 포스터를 남기는 한계)

## 1차 사용성 시험 반영 (2026-12-03, fix/usability-round1, D-079)

- 출발: AI 에뮬레이터 사용성 시험 5회 기록지. 항목별 반영 여부·보류는 [decisions.md](decisions.md) D-079
- 분석 rule-0.20(' / '로 붙은 '…우대' 칸), 앱 5건(결론 줄 이름·관심 분야 중복·학교 바꿀 때 학과·오늘 탭 다시 받기·'그 밖의 맞춤 공고')
- 결론 줄 원문 앞부분은 `verdictEvidenceName`: 글머리표를 떼고, 열린 괄호 안에서 잘리면 괄호 앞에서, 끝 쉼표·공백을 지운 뒤 '…'
- 12/1 사본(1293건) 줄 역할 비교: 바뀐 공고는 에이치티솔루션 1건('군필자 우대 / 제출서류 및 채용진행 과정' 모호 → 우대). `has_required_location`·`is_llm_condition`·완전성 결과는 그대로
- 검증: `uv run pytest` 1158 통과(4 건너뜀: Firestore·Auth 에뮬레이터 필요), `validate_contracts` 통과, `flutter analyze` 0건, `flutter test` 854 통과(2 건너뜀: 실서버 시험). 테스트 렌더링 360 폭·1.3배·라이트로 관심 분야·결론 줄·학교/학과·홈 구역 잘림·겹침 없음. 에뮬레이터·실기기 화면 확인 안 함. 서버 배포·운영 재처리 안 함(rule-0.20은 rule-0.19와 함께)

## 공고 탭 필터·정렬 (2026-12-02, feat/notices-filter-sort, D-077)

- 공고 탭 칩 줄에 '필터' 칩, 가운데 팝업 '필터·정렬': 정렬(추천순·마감 임박순), 지원 조건, 마감, 출처. 앱이 받은 목록 안에서만 거르고 늘어놓음(서버·계약 변경 없음). `lib/ui/notice_filters.dart`, `test/notices_filter_test.dart`
- 검증: `flutter analyze` 0건, `flutter test` 전체 통과. 에뮬레이터·실기기 화면 확인 안 함(라이트·다크·1.3배 글자 미확인)
- 남은 일: 팀장 검토, PR #219(`feat/list-declutter`)와 `notices_screen.dart`가 겹쳐 나중에 병합하는 쪽이 충돌 정리, 추천 50건 밖은 필터에 안 잡힘(필요하면 서버 파라미터로)

## iOS 캡처 고르기 종료 #224 (2026-12-03)

- 원인: `google_mlkit_text_recognition` 1.0.3 iOS SwiftPM은 라틴만 의존 → 한국어 요청이 라틴으로 대체되고, 앱 번들에 모델 묶음이 없어 `MLKTextRecognizer` 초기화에서 네이티브 예외(SIGSEGV). Runner에 한국어 제품만 더해서는 플러그인 안의 `canImport` 판정이 바뀌지 않음
- 고침: 플러그인 사본 `apps/mobile/third_party/google_mlkit_text_recognition`(Package.swift에 `MLKitTextRecognitionKorean` 추가), `pubspec.yaml` `dependency_overrides`. 맥 Runner 설정 2가지는 사본 `README.gwittim.md`·[ios-test-build-spec.md](ios-test-build-spec.md) §9
- 확인: `flutter analyze` 문제 없음, `flutter test` 통과, Android 플러그인 모듈 컴파일 통과. 앱 APK 빌드는 작업 폴더에 `google-services.json`이 없어 미실행. iOS 빌드·시뮬레이터 확인은 맥에서 해야 함(미실행)

## 1차 사용성 기록 5번째 칸 (2026-12-02, AI 에뮬레이터)

- 최종본 병합(12/2): 사용자가 제공한 `MyBaton/data/uploads/977562892473a28f.html`의 4회 기록을 그대로 반영하고 1~3회·5회 본문을 유지했다. `data/local/user_test_round1/1차_사용자테스트_기록지_AI_에뮬레이터_최종본.html`과 기존 작성본을 같은 내용으로 저장했다. 1쪽은 1~3회, 2쪽은 4~5회이며 4회는 재시험 없이 제공 기록을 병합한 것임을 명시했다. `python data/local/user_test_round1/emulator_ai5_1202/finalize_sheet.py`에서 각 회차 원문 일치·5개 행·두 사본 일치 검증 통과.
- `data/local/user_test_round1/1차_사용자테스트_기록지_AI_에뮬레이터_작성본.html`의 5번째 행 작성. Medium_Phone, 설치 앱 0.10.46(51), 기존 명지전문대학 전자공학과 2학년 재학 프로필을 유지한 탐색이다. 1~4번째 기록 내용은 유지하고, 고정 A4 높이에 마지막 행이 잘려 최소 높이로 변경했다.
- ADB 터치·화면 캡처로 벤처포럼 공고 상세 → 체크리스트 → 링커리어 원문 → 책갈피 저장 → 저장함 3건 → 상세 재조회(조건 충족 유지) → 달력 12월 10일 저장 표시 확인. 화면 증거는 `data/local/user_test_round1/emulator_ai5_1202/`.
- 관찰: 저장 후 오늘 탭 복귀 시 ‘지금 할 일’은 기존 12월 11일 공고와 ‘그 외 1건·다음 마감 12월 31일’로 남아 저장함·달력과 차이가 있었다. 저장함에서 연 상세는 추천 이유 줄이 사라졌다. 원인·재실행 후 갱신·알림 수신은 미검증. 사람 참가자 발화·소요 시간·실제 신청 시험은 아니다.
- 다음 작업: 홈 저장 상태 갱신을 별도 재현하고 개선 여부 판단. 이번 작업은 앱 코드를 수정하지 않았다.

## 홈 첫 로딩 (2026-12-02, codex/home-startup-latency)

- 홈 머리줄을 즉시 표시하고 추천·저장 목록·프로필·기기 피드백을 병렬로 읽는다. 추천이 먼저 도착하면 해당 공고를 열 수 있고, 나머지 응답이 끝나면 저장 상태와 브리핑을 반영한 홈으로 전환한다.
- `flutter test --no-pub --reporter expanded` 838건 통과. 로컬 API 주소 미설정으로 연동 시험 2건은 건너뜀.
- SM-S938N 실기기 확인. 설치된 데모 APK와 보관본의 해시가 일치해 해당 소스(f73ea3d)에 홈 변경을 적용한 릴리스 0.10.46-home.1+51을 빌드하고 서명 확인 후 `adb install -r` 성공. 프로세스를 종료한 뒤 실행했을 때 약 2초에 프로필 입력 안내가 보였고 ‘나중에’ 선택 후 홈의 ‘곧 마감되는 공고’와 저장 버튼을 확인했다. 안내가 홈을 덮어 첫 공고의 표시 시점과 개선 전후 차이는 측정하지 못했다.

## 12/1 UI 점검 반영 A–D (2026-12-01, D-073·D-051)

- 출발: 12/1 Android 에뮬레이터에서 AI가 게스트로 1회 점검한 피드백 4건. 명세 [ux-feedback-1201-spec.md](ux-feedback-1201-spec.md)(B·C·D, 통합 확인 §0.3), [eligibility-anywhere-spec.md](eligibility-anywhere-spec.md)(A). 이 세션이 구현하고 Codex가 단계마다 검토·병합
- A 지원 조건 판정 유지(D-073): PR #215 병합(38fd173). 서버 `GET /v1/notices/{id}/eligibility`, 계약 `notice_eligibility_response`, 리포트가 목록 판정이 없거나 버전이 어긋나면 이 경로로 받음(공고 `notice_version`과 같을 때만 표시, 공고 뒤 1.5초 넘으면 본문 먼저·자리표시, 판정 요청 시작부터 8초 한도). 서버 `gwittim-api-00030-pxs` 배포(12/1 20:24), 개발용 게스트로 판정 경로 확인. 기록은 deploy-runbook §9
- B 첫 저장 창: PR #214 병합(0d52212). 제목 '공고를 저장했습니다', 그 아래 '마감 알림을 받으시겠습니까?'
- C 브리핑 범위·게스트 홈(D-051): PR #216 병합(aa79ccb). 브리핑은 오늘 마감·신청 시작·마감 변경·새 공고·졸업생 진로 추천만, 홈 한 줄과 같은 목록(`TodayNews`). 프로필을 미룬 홈은 '곧 마감되는 공고' 아래 '프로필 입력하고 맞춤 추천 받기' 한 줄
- D 저장함: PR #217(`feat/saved-order`, 병합 전). 저장한 공고가 첫 카드, 카톡 넘기기는 머리줄 아이콘(홈과 같은 바텀시트), 넘긴 공고 묶음은 저장 목록 아래, '공고 원문을 다시 확인할 때마다', 삭제된 공고는 모든 화면 '원문에서 삭제됨'
- 통합 APK(A–D): `data/local/apk/gwittim-0.10.45-ff612b6.apk`(0.10.45+50, 릴리스, 개발 서버, D 브랜치 ff612b6), SHA-256 `0eb92e1a13594c3353ed97e8b134b48a3b32dc0227ac23f14185e8368a0602cf`. 폰 미설치
- 에뮬레이터 확인(AI, 실기기 아님): 전용 AVD에서 게스트 → 프로필 미룸 → (브리핑 없음, 홈 두 값 0·0) → 공고 탭 '확인 필요' HJC 공모전 → 상세 판정 → 첫 저장 창 '나중에' → 저장함 첫 카드·넘기기 아이콘 → 저장함에서 다시 연 상세의 조건 줄·배지·안내·사유가 처음과 같음(서버 버전 1=1). 다크·1.3배 넘침 없음. 화면·표본·한계는 `data/local/user_test_round1/emulator_abcd_1201/README.md`
  - emulator-5554는 같은 시각 다른 세션이 앱을 설치·데이터 지우기·강제 종료해 결과로 쓰지 않았다(같은 README). 에뮬레이터를 함께 쓸 때는 세션마다 전용 AVD를 쓰는 편이 안전
- 남은 일: D PR 검토·병합, 팀장 폰 통합 확인(ux-feedback-1201-spec §0.3: 지우기 전 알림 설정 기록 → `pm clear` → 다섯 단계 → 게스트 끝내기 → 알림 설정 되돌리기), 브리핑이 뜨는 날의 머리 숫자·본문 실화면 확인
- 알려진 한계: 저장하지 않은 추천 공고는 오늘 마감 시각이 지나도 그날은 오늘 마감에 남음(D-067 날짜 기준), 졸업생 진로 추천만 있는 날은 홈 한 줄이 0·0인데 눌러서 열림, 첫 저장 때 '달력에서 보기' 알림이 창 뒤에서 닫힐 수 있음, 리포트의 '학교 공지에서 삭제되었거나…' 문구는 그대로

## 카톡 캡처 인식 정리·안내 글 구분 (2026-11-30, fix/capture-ocr, D-068)

- 명세 [kakao-capture-ocr-spec.md](kakao-capture-ocr-spec.md) §1~§4 구현. PR #198(커밋 0b52b13·eca2d32, worktree `.claude/worktrees/capture-ocr`), 병합 전·서버 배포 전.
- 기기: 캡처 픽셀로 말풍선을 묶어 본문 말풍선 하나만 확인 화면에 넣음(`ocr_cleanup.dart` `SurfaceProbe`, `text_ocr.dart`), 색을 못 읽으면 비율 자르기+시각·구분선·kakao·알림톡 도착·경고 띠 제외. 넘기기 '○○○님' 1회 가림·계정 표시 이름 가림, 호칭 47개 추가(파서와 같음, 알림톡 내보내기 665건·695건 수집 결과 변화 0). 캡처 입력 주소는 링크로 안 씀.
- 서버·계약: `notice_kind`(application|info, 선택)·`benefits`(선택), 예전 문서는 조회 때 계산. SPEC 0.28(0.27은 D-069), `shared_notice_response` fixtures 6개(올바름 4·틀림 2).
- 앱: 안내 글이면 체크리스트·조건 줄·마감 미상 문구 숨김, '안내 글' 칩, 저장 탭 카드 '안내 글'.
- 후속 수정 3건: 넘긴 공고 제목이 제목형 `[…]` 한 줄이면 괄호를 벗겨 씀(`shared_notices/service.py` `shared_title`, 파서·알림톡 수집은 그대로), 확인 화면 가림 안내를 실제 가린 종류별 개수로(`share_prepare.dart` `maskedSummary`, `<계좌>`도 가림 표지로 셈), 캡처에서 주소 바로 앞 영문 한 글자 이모지 조각 제거(`ocr_cleanup.dart`).
- 1130 캡처 40장 측정 후속: PC 재현 도구 `tool/ocr_replay_test.dart`(폰 ML Kit JSON + PC 이미지 디코딩, 수정 전 폰 결과와 40/40 일치), 본문 고르기 실패 4장 수정(아래 '<'로 읽힌 '맨 아래로' 버튼을 고정 요소로 보지 않음, 화면 폭 카드=메뉴 시트·입력칸부터 고정 영역, 20자 미만 묶음 제외, 잘리지 않은 후보가 없으면 잘린 묶음 중 고름), 줄 머리 `0 `/`O `/`o `+한글 → `○`, 캡처 입력 글에 주소가 있으면 입력칸 아래 주소 확인 안내. 출력 `data/local/kakao_share_captures/1130_replay_before`·`_after`.
- 폰 확인(11/30, APK 0.10.27 운영 서버): 캡처 6장 본문 고르기 전부 맞음, 이름 가리기 확인. 안내 글 화면은 adb reverse + 로컬 서버로 확인(안내 글 칩·체크리스트 숨김, 신청 글은 그대로)
- 혜택 표시(11/30): 넘긴 공고 응답·저장에 `benefits`(최대 3개), 혜택 줄이 `deadline_note`로 잡혔으면 넘긴 공고만 null(`shared_notices/service.py`, 예전 문서는 조회 때 계산). 앱 결론 카드 마감 줄 아래 '혜택' 줄. 1130 캡처 40장(분석 36장): 혜택 8장·11개, 놓침 0·오검출 0, deadline_note 정리 1장(135755). 결과 `data/local/kakao_share_captures/1130_benefits.json`. 서버 배포 전이라 폰 미확인
- PR #198 검토 수정(11/30, 작업 트리·미커밋): 고른 말풍선 안 본문 줄('<특강 안내>'·'14:00~16:00'·'오후 2:00'·'▶ 신청 바로가기')이 빠지던 문제, 화면 맨 위 꺾쇠 제목을 뒤로 가기 줄로 보던 문제, `[공지]`·`[안내]` 첫 줄이 제목이 되던 문제, 캡처 입력 주소를 서버도 null로, 긴 캡처는 줄여서 풀기, 이름 앞에 한글이 붙은 '님', 호칭 23개 추가. 자세한 것은 D-068 'PR #198 검토 수정'
- 남은 일: 팀장 확인 뒤 검토 수정 커밋·병합, 서버 배포(notice_kind·제목 규칙·혜택·캡처 주소), PC 재현(1130 40장)으로 검토 수정 전후 비교, 폰에서 주소 확인 안내·다크·글자 2배 확인, 수정분을 넣은 APK 재설치

## 홈 개편 (2026-11-29, D-067, 앱 구현 끝·main 병합 11/30)

- 구현(2026-11-30, `feat/home-v2` worktree, PR #197로 main 병합 11/30): `home_sections.dart`(구역 계산·두 숫자·조정 상수), `home_widgets.dart`(브리핑 캡슐·지금 할 일·커버 카드·색 썸네일·포스터 층), `home_screen.dart`, 공용 `CaseSteps`(`components.dart`), `Notice`에 `interest_tags`·`related_roles`·`related_majors`, 분류색 3개 한 단계 진하게(`theme.dart`), 리포트 '신청 완료 표시'. `main.dart`는 홈의 '저장함에서 모두 보기'를 저장함 탭(3)으로 잇는 `onShowSaved` 한 줄만. 서버·계약·Firestore 규칙은 안 건드림. 시험: `test/home_v2_test.dart` 추가, 홈 관련 기존 시험을 새 구성에 맞게 고침. 에뮬레이터·실기기 확인은 안 함(팀장 지시 대기)
- 알려진 한계: 브리핑 화면 머리의 숫자 줄은 그대로. 포스터 이미지는 `Image.network`라 오프라인이면 색 면 유지
- 명세 [home-v2-spec.md](home-v2-spec.md), 전후 비교 사용자 테스트 [home-v2-user-test.md](home-v2-user-test.md)
- 1차 테스트(12/1~2)는 개편 후 화면(0.10.33)으로, 한 장 메모 방식(11/30 저녁 팀장 확정): [user-test-round1.md](user-test-round1.md) 맨 위·[user-test-round1-sheet.md](user-test-round1-sheet.md)
- 2차 두 폰 비교는 보류(다음 주에 정함). 1차 의견 중 작은 것은 12/4~5에 반영하고 반영 버전을 기록지 '반영 기록' 표에
- 함께 바뀌는 것: 리포트 '내 지원' 카드 버튼 '신청함' → '신청 완료 표시', 스낵바 '신청 완료로 표시했습니다.'

## 움직임 다듬기 (2026-11-29, feat/motion-polish, D-066)

- 명세 [motion-polish-spec.md](motion-polish-spec.md) M1~M6 구현(앱만, 서버·계약 변경 없음): 상세 분석 카드(로그인 소개 장면처럼 약 8.8초 재생, 리포트 미리보기), 분석 기다리는 화면(진행 띠·읽는 것 칩·완료 장면), 리포트 칸 차례 등장, 요약 말풍선 등장, 저장 스낵바 '달력에서 보기', 달력 오늘~마감 띠·말풍선·띠 걷힘과 저장 공고 마감 알약('마감'/'마감 N', 저장 점 대신).
- 폰(S25 Ultra) 라이트·다크·애니메이션 끔 화면 확인, 띠 걷힘 녹화 확인. 미확인: 기기 프레임 측정(명세 §10), 달력 맨 위 줄 말풍선(테스트로만).

## 교외 이미지 미확인 충족 판정 (2026-11-29, feat/image-unread, D-065)

- 반영 완료: PR #189 병합(91f1fd0). 교외 사이트 응모대상 칸과 본문이 모두 전체 제한 없음이면 읽지 못한 이미지가 완전성을 막지 않음(`rules.py` `site_unrestricted`, `rule-0.16`), `eligibility.image_unread` 계약·앱 체크리스트 안내 줄. 명세 [image-unread-spec.md](image-unread-spec.md).
- 서버 `gwittim-api-00024-bvx`, 배치 폴더 `Gwittim-batch` → 91f1fd0, 대상 40건 일회성 재분석(39건 충족), 시연용 APK `0.10.24+28` 폰·태블릿 설치·폰 확인. 기록은 deploy-runbook §9
- 정기 배치는 분석 버전이 바뀌어도 기존 교외 공고를 다시 분석하지 않는다(`analyze_queue` 재분석 금지). 규칙을 바꿔 기존 공고에 반영하려면 대상만 대기열에 넣고 분석 단계를 한 번 돌린다
- 남은 것: 단종문화제 슬로건 공모전처럼 Gemma가 대상 나열('유치원, …, 일반인, 외국인')을 미해석 조건으로 더하는 공고는 확인 필요로 남음. 확인 필요 화면의 이유 문구 보완은 나중에

## 카톡 넘긴 공고 후속 수정 (2026-11-26, fix/kakao-share-followup, D-060)

- 명세 [kakao-share-followup-spec.md](kakao-share-followup-spec.md) 1~5번을 로컬 작업 트리에 구현(커밋·PR·배포 전).
- 가리기(`parser.mask`·`maskPersonal`): 계좌번호·예금주 추가, 골든 3건, 알림톡 665건 결과는 계좌 줄 말고 바뀌지 않음(0건 변경). 분석 `rule-0.15`(보낸 단체 소개 제외). 서버 같은 글 묶기. 앱 일정 '행사'·'행사일'·'지난 행사'. `shared_preferences_android` 2.5.5.
- 남은 일: 팀장 확인 후 병합, 서버 재배포(가리기·묶기·rule-0.15 반영), 릴리스 APK `flutter clean` 뒤 폰 확인, 이미 저장된 글은 다시 가려지지 않음.

## 카카오톡 공고 수동 전달 (2026-11-26, feat/kakao-share, D-058)

- 명세 [kakao-manual-share-spec.md](kakao-manual-share-spec.md) 구현. PR #172 병합(0322a9d).
- 서버: `POST/GET /v1/shared-notices`, `DELETE /v1/shared-notices/{id}` (`backend/shared_notices/service.py`). 가린 글을 한 번 더 가리고 알림톡 분석기(Gemma 없음)로 분석, 본인 경로 `users/{uid}/shared_notices/{id}`에 저장(인메모리·Firestore 저장소). 출처 `user_share`(학교·시간대 null), 하루 30건(`rate_limited`), 동의 버전 불일치 `consent_required`, 탈퇴·게스트 정리에 포함. LLM·크레딧 없음.
- 계약: `shared_notice_request/response/list_response` 스키마 3개, `api_error`에 `rate_limited`, fixtures 정상 7·비정상 8, SPEC 0.23, 결정 D-058(D-057은 #171 몫).
- 앱(Android): `MainActivity.kt`가 ACTION_SEND(text/plain, image/*)를 받아 MethodChannel로 넘김(콜드 스타트·onNewIntent). 확인 화면(수정·가림 미리보기) → 첫 전달 동의 화면 → 결과 화면(`ReportScreen`의 `shared`). 저장 탭에 '카톡 공고 넘기기' 진입(붙여넣기)과 '카톡에서 넘긴 공고' 묶음(삭제). 새 패키지 `google_mlkit_text_recognition` 하나, 한국어 인식기는 앱 `build.gradle.kts`에 직접 의존성(`text-recognition-korean`)과 R8 `proguard-rules.pro` 필요.
- 동의는 프로필 `agent_consent`가 아니라 요청마다 보내는 `consent_version`(기기에 기억, 서버가 확인·저장)으로 구현. 바꾸려면 팀장 판단(D-058).
- 남은 일(팀장): 처리방침 게시본 반영(`docs/legal/privacy.md` 초안 갱신됨), 서버 배포(새 API), 보안 규칙은 변경 없음(기본 거부, 테스트만 추가), APK 빌드 버전 정하기, 실제 카톡 학교 채널 메시지·캡처로 폰 확인.
- 미확인: 실제 카톡 메시지·실제 캡처 5장 OCR 정확도(합성 이미지 5장으로 대체 측정), 라이트 모드 화면, 실기기(S25 Ultra).

## 교외 출처 확대 (2026-11-26, feat/external-expand, D-059)

- 링커리어 공모전·대외활동, 위비티 대외활동 어댑터 추가(`backend/collectors/linkareer`·`linkareer_contest`·`linkareer_activity`·`wevity_activity`), 중복 우선순위 확장, `scripts/run_batch.ps1` 교외 목록에 추가, 앱 출처 이름 3개 추가, SPEC 0.24. 명세 [external-source-expansion-spec.md](external-source-expansion-spec.md)
- 씽굿(목록 JSON POST)·올콘(목록 폼 POST) 추가, 요청기에 POST 지원. 정기 배치 상한을 메뉴별 목록 5페이지·상세 50건으로 올리고(사이트 합 30건 상한 폐지), 수동 백필 `--backfill` 추가(로컬 사본만). 씽유는 약관 재확인 못 해 미구현(D-059)
- 남은 일: 병합 뒤 `Gwittim-batch` 갱신, 첫 운영 배치 확인, 앱 APK 재빌드(출처 이름), 백필 실행 시점 결정(링커리어 대외활동은 약 55분), 씽유 약관 확인
- PR #173

## 홈 마감 목록·공고 리포트 알아보기 쉽게 (2026-11-25, feat/home-report-clarity, D-055)

- 홈 '이번 주 마감'은 '전체 N건 >'(달력) 대신 카드 안 'N건 더 보기' 펼침, 줄 오른쪽 화살표. 리포트는 제목 아래 결론 카드(조건 → 마감 → 추천), 체크리스트 확인할 것 먼저·충족 접기, 일정이 추천 이유 앞. 명세 [home-report-clarity-spec.md](home-report-clarity-spec.md). 서버·계약 변경 없음. PR 병합·APK 빌드 전

## 명지 게시판 상세 포스터 (2026-11-24, feat/notice-poster)

- 팀장 승인으로 이슈 없이 구현한 로컬 작업 트리. 선택 필드 `poster_url`과 원문 해시 제외 규칙은 SPEC §5, RawNotice·Notice 스키마와 명지 샘플에 반영했다. 기존 계약 버전 1.0을 유지한다.
- `mjc_www/parser.py`·`adapter.py`가 본문 편집기 이미지 첫 장을 고른다. `common/identity.py`·`pipeline.py`, `analysis/notice.py`, `publish/publisher.py`·`firebase_store.py`가 포스터만 추가·교체·제거하면 기존 버전·요약·지원 조건·마감·변경 이력을 보존한다. 기존 대체텍스트나 본문 자체가 바뀌면 종전 수집 규칙을 따른다. 첫 후보가 공통 채용 안내 이미지일 수 있다.
- 앱의 `models.dart`, `report_screen.dart`, `notice_poster.dart`, `theme.dart`가 상세 미리보기·확대와 실패 처리를 담당한다. 목록 모델은 포스터를 읽지 않는다. UI 규칙과 결정은 ui-style·decisions에 기록했다.
- 전체 검사: `uv run pytest -q -p no:cacheprovider --basetemp=data/local/tests-06` 631 통과·3 건너뜀, `uv run python tools/validate_contracts.py` 스키마 16개·정상 38개·비정상 51개 통과. `flutter analyze --no-pub` 이상 없음, `flutter test --no-pub` 449 통과·2 건너뜀. 포스터 변경 시 분석기가 호출되면 실패하는 테스트를 일반·폴백 분석 결과 모두에 적용했다.
- 로컬 실제 데이터 시험: 게시판 네 곳에서 6건을 재수집해 저장 표본과 모두 일치했다. 기존 공고 사본을 채운 결과는 6건 확인·5건 갱신·0건 실패. chzzk_pixel에서 세로·가로 포스터, 닫기와 Android 뒤로 가기, 미표시·404, 라이트·다크·글자 2배를 확인했다. 기존 8765 포트가 사용 중이라 로컬 검증 서버는 8766을 사용했다. 작업 트리의 git 제외 폴더 `data/local/poster-check.png`에 여섯 화면을 모았고 `data/local/zoom-check.png`에서 전체·핀치 확대·이동 결과를 비교할 수 있다. 최종 디버그 빌드 설치와 화면 조작은 성공했다. `flutter run`의 VM 서비스 자동 연결이 지연되어 실제 화면은 ADB로 확인한 뒤 검증 프로세스를 종료했다.
- 기존 공고 채우기: 정기 배치는 최근 목록 창만 읽는다. 작업 트리에서 `uv run python -m backend.collectors.mjc_www.backfill_posters data/local/notices.json data/local/notices-with-posters.json`으로 새 로컬 사본을 만든다. 원본과 비교해 바뀐 필드, 갱신·실패 건수를 확인한다. 게시본 반영은 코드 검토와 신규 계약 적용 후 별도 승인으로 배치와 겹치지 않는 시간에 같은 명령에 `--firestore-project <프로젝트 ID>`를 더하고 새 출력 경로를 지정한다. 공개 문서의 포스터 필드만 부분 갱신하며, 수집 중 게시본이 수정되면 덮어쓰지 않고 실패로 기록한다. 운영 반영·배포는 미실행.

## 현재 상태

- SPEC 0.2(D-001~006 확정: 2026-10-18 팀장 결정으로 확정), `contracts/` 스키마·사전(draft)·`fixtures/` 합성 샘플.
- 백엔드(Python 3.12 + uv): 수집 파이프라인(W1), 명지전문대 www 어댑터(W2), 규칙 기반 분석·검증(W3), 게시 모듈(W4), 추천 함수(W12), 서버 API(W13). `uv run pytest` 87건 통과.
- 보안 규칙: `firestore.rules`, Emulator 규칙 테스트 7건 통과(`tests/firestore-rules`).
- 앱(Flutter 3.47.7): 피드·상세·원문(W5), 프로필·저장·마감 목록(W14). 합성 샘플 Repository로 동작. `flutter test` 17건 통과, 디버그 APK 빌드 성공.
- Firebase·Cloud Run 미생성, 배포 없음, CI 없음, 확정된 환경변수 없음.
- #7~#13은 2026-10-18 main에 병합했습니다.
- **#18 (긴급):** `.gitignore`의 `data/` 규칙이 `apps/mobile/lib/data/`를 가려서 `models.dart`·`repository.dart`가 main에 없습니다. 그래서 깨끗한 체크아웃에서는 앱이 컴파일되지 않습니다. #18이 이를 고치고, 웹 화면 확인 중 찾은 프로필 동시 로드 버그와 합성 공고 요약 오류도 함께 고칩니다. 가장 먼저 병합하세요.
- 이후 열린 PR (2026-10-18):
  - #14 W9 운영값(D-006)
  - #15 W6 서버(Firebase Admin, 에뮬레이터 검증)
  - #16 W6 앱(API Repository, #14 위에 쌓임, #18 포함)
  - #17 W8 LLM 분석기 코드
  - 권장 병합 순서: #18 → #14 → #16 → #15 → #17
  - #14와 #17은 `backend/collectors/mjc_www/__main__.py`를 함께 고치므로 #17 병합 때 충돌을 정리해야 합니다.
- 목록에 없는 학교(2026-11-22, D-043): 학교 사전 `unlisted` 추가, 프로필에서 `unlisted`면 `major_id`는 null(서버 `invalid_argument`·`validate_contracts.py`), 추천은 `unlisted` 학생에게 학교 출처 공지를 제외하고 교외 공고만 보임(rank-0.7). 앱은 학교 기본값 명지를 없애고 선택 안 함·목록에 없는 학교를 지원. 남은 것: 다른 학교 이름 조건 분석(rules.py·llm.py), 학교 null 학생에게 명지 공지를 보일지 결정.
- 앱 화면 규칙(2026-10-25): [ui-style.md](ui-style.md). 색·글자·모양·움직임·누름 반응·팝업을 정리했습니다. 새 화면과 위젯은 이 문서를 따르고, 규칙을 바꾸면 코드와 함께 고칩니다.

## GitHub 초기 설정 결과 (2026-10-16)

- 저장소: https://github.com/LeeTaeHyon/gwittim — 비공개(`PRIVATE`), 기본 브랜치 `main`.
- 인증 계정: `LeeTaeHyon`. `gh auth status` 성공. 계정 API의 `plan`은 null로 반환되어 요금제 이름을 확정하지 않았습니다.
- 동명 저장소 조회에서 HTTP 404를 확인한 뒤 새 저장소를 생성했습니다.
- `.github/pull_request_template.md`를 작업 지시서 원문대로 생성했습니다.
- 초기 커밋 `23f3b06`을 `main`에 최초 푸시했습니다. 포함 파일은 `SPEC.md`, `README.md`, `AGENTS.md`, `.gitignore`, `.env.example`, `.github/pull_request_template.md`, `docs/handoff.md`의 7개뿐입니다.
- `SPEC.md`와 `.env.example` 등 기존 파일의 내용은 초기 커밋에서 변경하지 않았습니다. `Claude outputs/`는 추적하지 않는 로컬 참고 자료로 남겨 두었습니다.
- `protect-main` ruleset 생성과 조회 모두 HTTP 403으로 실패했습니다. 강제 푸시 금지·브랜치 삭제 금지·PR 및 승인 필수 설정은 적용되지 않았습니다. 브랜치 API에서도 `protected: false`를 확인했습니다.
- 실패 응답 원문(생성·조회 공통):

  ```json
  {"message":"Upgrade to GitHub Pro or make this repository public to enable this feature.","documentation_url":"https://docs.github.com/rest/repos/rules#create-a-repository-ruleset","status":"403"}
  ```

  조회 실패의 `documentation_url`은 `https://docs.github.com/rest/repos/rules#get-all-repository-rulesets`입니다.

- 비공개 상태를 유지했습니다. 팀원은 초대하지 않았습니다.
- 개인 저장소 협업자는 쓰기 권한을 받으므로, 현재 설정에서는 팀원의 `main` 직접 푸시를 기술적으로 막을 수 없습니다. README·AGENTS.md의 PR 경유 규칙으로 운영합니다. 보호를 강제하려면 팀장이 Pro 업그레이드 또는 공개 전환 여부를 결정해야 합니다.
- 이번 결과 기록은 `docs/github-setup-handoff` 브랜치에서 PR로 검토·병합합니다.

### 실행한 검증

- `gh repo view LeeTaeHyon/gwittim --json url,visibility,defaultBranchRef`: `PRIVATE`, `main`, 저장소 URL 확인.
- `gh api 'repos/LeeTaeHyon/gwittim/git/trees/main?recursive=1'`: 원격 파일이 지정된 7개와 일치함을 확인.
- `gh api repos/LeeTaeHyon/gwittim/branches/main`: 초기 커밋 일치 및 `protected: false` 확인.
- `gh api -X POST repos/LeeTaeHyon/gwittim/rulesets --input -`, `gh api repos/LeeTaeHyon/gwittim/rulesets`: 모두 위 HTTP 403 응답 확인.
- PowerShell로 지시서의 템플릿 블록과 생성 파일 비교: 줄바꿈 차이를 제외한 원문 일치.
- `git status`, `git diff --staged`: 초기 커밋의 7개 파일 전체 검토. 비밀정보·실제 개인정보 파일 없음.
- `git diff --check`: 통과.
- 앱·백엔드 빌드 및 테스트: 미실행. 아직 실행할 코드가 없습니다.

### 요청자가 할 일

- 이번 인수인계 기록 PR의 원문·실행 결과를 확인한 뒤 병합합니다.
- 팀원 GitHub 아이디 전달 후 협업자로 초대하고, 초대 수락을 확인합니다.
- 보호 설정 강제가 필요하면 Pro 업그레이드 또는 공개 전환 여부를 결정합니다.

## 다음 작업 (SPEC §3 개발 준비: 10/16~18, §12 착수 전 결정)

[다음 작업 명세](next-work-spec.md)에 작업별 담당 제안·산출물·선행 조건·완료 기준과 계약 결정 질문을 정리했습니다(2026-10-16). 명세 작성만 완료했으며 기술·출처·계약 합의나 구현은 아직 진행하지 않았습니다. 먼저 T1의 SPEC·역할 합의안을 검토하고, T2~T6을 작업별로 진행합니다.

**T1 진행 상태 (2026-10-17):** [결정 기록](decisions.md)의 D-001~003을 팀장이 결정했습니다. 상태는 `팀장 결정 (팀원 확인 전)`이며, 팀원 확인란은 비어 있습니다.

- D-001: SPEC v0.1을 제안대로 개발 준비 기준으로 채택. SPEC 상태 문구 변경은 별도 PR.
- D-002: 안 B. 수집 파이프라인·배포는 팀장, 팀원은 어댑터 1개·Flutter 화면. 출처 허가 대기 중 팀원은 샘플 기반 화면 선행. Firebase는 팀장 계정 소유(생성은 별도 요청 전까지 안 함). 재조정은 필요할 때. 팀원 개발 환경 준비 여부는 미확인(T3에서 확인).
- D-003: 파일 경계·공동 파일 절차를 합의안대로 채택.

다음 단계: 팀원 확인을 받아 `확정`으로 바꾸고, T2(첫 출처 확인·신청)·T3(개발환경·인증·서버)를 진행합니다.

**T3 진행 상태 (2026-10-17):** [D-004](decisions.md)에 팀장 결정을 기록했습니다(팀원 확인 전). Flutter 3.47.7/Dart 3.13.5, Python 3.12 + uv, Google 로그인, Cloud Run(API), 팀장 PC 로컬 배치 + Ollama 평가, Firebase dev/prod 분리, 에뮬레이터 개발 + 실기기 시연입니다. 클라우드 리소스는 생성하지 않았습니다. 팀장 PC의 Flutter 업그레이드(현재 3.47.2)와 Android 라이선스 수락은 아직 실행하지 않았습니다. 수집 운영값은 T2 후 10/24까지 공동으로 정합니다.

**T2 진행 상태 (2026-10-17):** [출처 검토 기록](source-review.md)을 작성했습니다. www robots.txt는 전체 허용, mpu는 `Disallow: /`, 이용약관·저작권정책 페이지는 없습니다("All Rights Reserved"). 그래서 수집·저장·재표시·LLM·첨부 이용은 **미확인**입니다. P0는 공지사항(menu_idx=66) 1개로 시작하고, 어댑터는 게시판 설정으로 확장할 수 있게 만듭니다. 귀띔은 학교 대회 선정 프로젝트(100팀)이며 학교 측 이용 허락은 팀장이 담당합니다(2026-10-18).

**T4 진행 상태 (2026-10-17):** [D-005](decisions.md)에 계약 미정 사항 10건의 팀장 결정을 기록했습니다(팀원 확인 전). 게시일·마감일 날짜 객체 통일, `explicitly_unrestricted`, 학교 접두사 코드, 고정 판정·이유 코드, 시기 점수 구간, 추천 `mode`, 오류·목록 틀입니다. SPEC 변경이 필요하며, T5 PR에서 SPEC·스키마·샘플과 함께 갱신합니다. 학과 코드값과 관심사·직무 사전은 아직 정하지 않았습니다.

**T5 진행 상태 (2026-10-17, 브랜치 `feat/contracts-v1`):** `contracts/` 스키마 10개, 사전 5개(모두 draft), `fixtures/` 합성 샘플(정상 13·오류 23), `tools/validate_contracts.py`를 작성했습니다. SPEC은 0.2로 갱신했습니다(D-005 반영). `uv run python tools/validate_contracts.py` 결과는 전체 통과입니다. 실제 수집기·추천기·앱 소비자는 아직 없어서 소비자 통합 검증은 하지 않았습니다(M1 작업표로 넘김). 다음 작업은 T6(M1 작업 분할)입니다.

**T6 진행 상태 (2026-10-17, 브랜치 `docs/m1-work-items`):** [M1 작업표](m1-work-items.md)를 작성했습니다(W1~W17, 팀장 결정·팀원 확인 전). 착수 판단: 10/24 M1은 샘플·합성 데이터 기반으로 착수할 수 있습니다. Firebase·Cloud Run 생성과 Ollama 설치는 팀장의 별도 요청이 필요합니다. 이로써 개발 준비 T1~T6 문서 작업을 마쳤습니다. 남은 것은 팀원 확인, 사전 승인, 환경 맞추기, Firebase 생성 요청입니다.

**W1 진행 상태 (2026-10-18, 브랜치 `feat/w1-collect-pipeline`):** `backend/collectors/common/`에 RawNotice 스키마 검증, `content_hash` 재계산, 중복 판정(출처 ID + 공고 ID 또는 정규화 URL), `notice_version` 증가, 실패 기록, 메모리·JSON 파일 저장소를 만들었습니다. `uv run pytest` 12건 통과. Firestore 저장소는 W4에서 같은 인터페이스로 추가합니다.

**W12 진행 상태 (2026-10-18, 브랜치 `feat/w12-recommendation`):** `backend/recommendation/`에 조건 비교(met/not_met/needs_check), 점수(평가 불가 분모 제외, 시기 구간), 목록 생성(제외 규칙, latest 모드, 동점 정렬, limit 50)을 순수 함수로 만들었습니다. 출력은 `recommendation_list_response` 스키마로 검증합니다. `uv run pytest` 34건 통과(W1 포함). D-005 보완 2건은 계약·SPEC에 함께 반영했습니다.

개발 준비 PR(#1~#4)과 W1(#5), W12(#6)는 2026-10-18 main에 병합했습니다.

| 작업 | 담당 | 목표일 |
|---|---|---|
| SPEC.md 검토·합의 | 공동 | 10/18 |
| 첫 출처 선정, 수집·재사용 조건 확인·신청, 실패 시 대체 출처 (검토 완료, 허락은 팀장 담당) | 팀장 | 10/18 |
| Flutter·Dart·Python 버전과 의존성 고정 (D-004 팀장 결정) | 공동 | 10/18 |
| 인증 방식·서버 실행 환경 결정 (D-004: Google 로그인, Cloud Run) | 팀장 | 10/18 |
| 공통 ID·태그·학과/직무 사전, `contracts/` JSON Schema 작성 (초안 완료, 사전은 draft) | 팀장, 팀원 검토 | 10/18 |
| 샘플 JSON(`fixtures/`) 작성 (합성 샘플 완료), 역할 경계 합의 (D-002) | 공동 | 10/18 |
| `docs/decisions.md`에 위 결정 기록 (D-001~006 확정, 2026-10-18) | 팀장 | 결정 시 |

10/19~23은 시험주간으로 신규 기능 필수 일정이 없습니다. 승인 답변·차단 사항만 확인합니다.

## 버전 확정 후 할 일

- 실제 실행 가능한 검사(Flutter analyze/test, Python test)가 생기면 CI 추가 검토.
- 결정된 환경변수를 `.env.example`에 이름·설명으로 추가.

## M1 경로 검증 (2026-10-18)

- 실제 학교 공지 5건으로 Firestore·Auth 에뮬레이터에서 전체 흐름을 확인했습니다: 수집 → 파이프라인 → 분석 → Firestore 게시 → API(실제 ID 토큰) 추천·상세. 테스트는 `backend/tests/test_e2e_emulator.py`(`GWITTIM_E2E_LIVE=1`)입니다.
- 삭제 감지(D-006)를 구현했습니다. 실사이트에서 있는 글은 `found`, 없는 글은 `not_found`로 판별되는 것을 확인했습니다.
- Cloud Run용 `Dockerfile`: 로컬 빌드 성공. 컨테이너가 비루트 사용자로 실행되고, 에뮬레이터 대상으로 토큰 없음 401, 토큰 있음 200을 확인했습니다. 실제 배포는 하지 않았습니다.
- 실제 Firebase 프로젝트가 생기면 남은 일: 배치 실행 시 `GWITTIM_FIREBASE_PROJECT_ID` 설정, 컨테이너 배포, 앱 `tokenProvider`를 Firebase Auth로 교체.

## 2026-10-18 승인 작업 결과

- D-001~006: 팀장 결정으로 확정 (확정 규칙 변경)
- Android SDK 라이선스 수락(팀장 허락), 에뮬레이터 `Medium_Phone`(Android 17)에서 앱 실행: 피드·상세 표시, 원문 보기 → Chrome 열림 확인 (Chrome 첫 실행 약관은 수락하지 않음)
- Ollama 0.40.5 설치, 모델 평가 → D-007 gemma4:12b
- Firebase·Cloud Run 예상 비용: [cost-estimate.md](cost-estimate.md) — 50~200명 규모 월 0원 예상. API에 공고 목록 5분 캐시 추가(Firestore 무료 읽기 초과 방지). Firebase 프로젝트 생성은 비용 확인 후 팀장 결정 대기

## Firebase dev 프로젝트 (2026-10-18 생성, 팀장 지시)

| 항목 | 값 |
|---|---|
| 프로젝트 ID | `gwittim-dev` (GCP 프로젝트에 Firebase 추가, 상태 ACTIVE) |
| 결제 | 메인 결제 계정(KRW)에 연결, Blaze |
| 예산 알림 | ₩1,000/월 (2026-10-19 팀장 요청으로 ₩7,000에서 낮춤), `gwittim-dev`만 대상, 실제 지출 ₩500·₩900·₩1,000과 예측 ₩1,000에서 알림. 알림일 뿐 청구액이나 지출 상한이 아님 |
| API | Firebase, Firestore, Identity Toolkit, Firebase Rules, Cloud Run, Artifact Registry, Cloud Build, Billing Budgets |
| Firestore | `(default)`, 네이티브 모드, `asia-northeast3`(서울) |
| 보안 규칙 | `firestore.rules`를 배포·릴리스, 배포본과 파일 내용 일치 확인 |
| Authentication | 초기화 완료(2026-10-19). 활성 로그인 제공자 없음 (Google 로그인은 아래 남은 일) |
| Android 앱 | `kr.gwittim.gwittim` 등록, 디버그 키 SHA-1 등록 (`google-services.json`은 받지 않음·커밋 금지) |
| Cloud Run | `gwittim-api` (asia-northeast3), `https://gwittim-api-630835219636.asia-northeast3.run.app`, 최소 0·최대 2 인스턴스, 1 vCPU·512 MiB, 전용 서비스 계정 `gwittim-api@`(권한 `roles/datastore.user`만), 공개 호출 허용(인증은 API가 Firebase ID 토큰으로 직접 검증) |
| Artifact Registry | `cloud-run-source-deploy` 정리 정책: 최근 2개만 보관 |

배포 검증 (2026-10-19):
- 토큰 없음·가짜 토큰 → 401, `/docs` → 404
- 실제 Firebase ID 토큰(검증용 익명 사용자, 확인 후 삭제·익명 로그인 다시 끔) → `/v1/recommendations` 200(공고가 아직 없어 latest 0건), `/v1/profile` 404, `/v1/saved` 200. 실제 Auth 토큰 검증과 서비스 계정의 Firestore 읽기가 동작함

남은 일 (팀장 직접):
- **ADC 로그인:** `gcloud auth application-default login` (본인 계정 브라우저 로그인). 이후 `GWITTIM_FIREBASE_PROJECT_ID=gwittim-dev uv run python -m backend.collectors.mjc_www`로 실제 Firestore에 게시
- **Google 로그인 제공자:** 개인(Gmail) 소유 프로젝트라 OAuth 동의 화면(앱 이름·지원 이메일)을 API로 만들 수 없어 Firebase 콘솔 → Authentication → 로그인 방법 → Google 사용 설정이 필요. 그 뒤 앱에 Firebase Auth를 붙이고 `tokenProvider`를 교체
- prod 프로젝트는 만들지 않았습니다

다시 배포: `gcloud run deploy gwittim-api --source . --project=gwittim-dev --region=asia-northeast3` (설정은 유지됨)

## 실제 연동 (2026-10-19)

- 팀장이 ADC 로그인과 Google 로그인 제공자를 설정했고, `google-services.json`을 받았습니다(`apps/mobile/android/app/`, 커밋 금지).
- 첫 실배치: 공지사항 2페이지 → **43건 수집·분석(gemma4)·게시** → `gwittim-dev` Firestore. 배포된 API가 추천 34건(마감된 공고 제외)과 상세(요약 포함)를 반환하는 것을 확인했습니다.
- 앱: Firebase Auth + Google 로그인 → Cloud Run API. 에뮬레이터에서 로그인 화면과 Google 로그인 창이 설정 오류 없이 열리는 것까지 확인했습니다. 실제 계정 로그인은 팀장이 직접 해야 합니다.
- 배치 자동 실행: 등록 완료 (아래 '수집 배치 자동 실행').
- 실기기·에뮬레이터 Google 로그인 → 피드에 실제 공지 표시: 팀장 확인 완료 (2026-10-19).

## 수집 배치 자동 실행 (2026-10-19 등록, 같은 날 하루 2회로 변경)

| 항목 | 내용 |
|---|---|
| 작업 이름 | Windows 작업 스케줄러 `Gwittim 수집 배치 (하루 2회)`: 평일 09:00·18:00, 주말 09:00만 (D-006 보완, 2026-11-21 주말 18:00 제외). 2026-11-17부터 `scripts\run_batch.ps1`(게시판 + 알림톡, `Gwittim-batch` 갱신 뒤로는 교외 공모전도) 실행 |
| 실행 조건 | 팀장 계정으로 로그인해 있을 때만 (비밀번호 저장 안 함, ADC 로그인 사용). 놓친 실행은 가능할 때 바로 실행, 겹치면 건너뜀, 1시간 제한 |
| 코드 | `Code_Project\Gwittim-batch` (main 고정 worktree). 메인 체크아웃의 브랜치 작업과 무관 |
| 데이터 | `Gwittim\data\local` (파이프라인 기록·notices.json, 커밋 안 됨) |
| 로그 | `Gwittim\data\localatch.log` (실행마다 시각 + 요약 JSON 한 줄) |
| 분석 | Ollama gemma4:12b. Ollama가 꺼져 있으면 규칙 분석으로 자동 폴백 |
| 첫 예약 실행 확인 | 2026-10-19 19:49, 결과 코드 0, 43건 수집·변경 없음(Firestore 재기록 0) |

알림·GPU (2026-10-19 추가, `scripts/run_batch.ps1`):
- 시작·끝에 Windows 알림. 끝 알림에 새·변경·그대로 건수와 gemma4 사용 여부(분석 건수)·걸린 시간 표시
- gemma4는 새 공고나 내용이 바뀐 공고를 분석할 때만 GPU에 올라가고, 배치가 끝나면 바로 내림(Ollama 기본 5분 대기 없음)
- 로그 한 줄 요약에 `started_at`·`finished_at`·`seconds`·`llm{used, analyzed, fallback_rule_only, unloaded}` 추가
- 작업 스케줄러 실행 명령: `powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File <Gwittim-batch>\scripts
un_batch.ps1 -DataDir <Gwittim>\data\local -Uv <uv.exe 경로>`

운영:
- 코드 갱신(main 병합 후): `git -C ..\Gwittim-batch fetch origin` → `git -C ..\Gwittim-batch checkout --detach origin/main` → `uv sync` (같은 폴더에서)
- 멈추기: 작업 스케줄러에서 작업 사용 안 함, 또는 `Disable-ScheduledTask -TaskName "Gwittim 수집 배치 (하루 2회)"`
- PC가 꺼져 있으면 수집이 멈춥니다. 앱은 마지막으로 게시된 공고를 계속 보여주고, 24시간이 지나면 상세에 '오래된 정보' 안내가 나옵니다(D-006).

## 앱 UI v2 (2026-10-20, D-009)

- 홈(오늘의 귀띔·다가오는 마감·나에게 맞는 공고), 공고 리포트(한 줄 요약·지원 전 체크리스트·추천 이유·일정), 하루 첫 실행 브리핑을 구현했습니다. Pretendard 글꼴(OFL) 포함.
- 실제 공지 43건(rule-0.2 재분류, 로컬 개발 서버)으로 에뮬레이터에서 화면을 확인했습니다. 추천 20건이 모두 '조건 확인 필요', 확정 마감 있는 공고가 적어 '다가오는 마감'은 3건이었습니다.
- 남은 일: 어두운 테마, 저장·프로필 탭 스타일 정리, 로그인 화면 스타일. 디자인은 D-010으로 확정했고(2026-10-20, 목업 v2·다크 줄), 코드는 아직입니다.

## 어두운 테마, 저장·프로필·로그인 화면 (2026-10-20, D-010)

- `theme.dart`: D-010 색 토큰을 라이트·다크 두 벌(`GwColors`)로 만들어 `ThemeData` 두 개에 연결했습니다. 홈·리포트·브리핑을 포함한 화면 코드는 `context.gw` 토큰만 씁니다(예외: Google 버튼의 가이드 지정 색). 다크에서 라임은 버튼·체크·오늘·저장됨 같은 면에만 씁니다.
- 프로필 '화면' 설정(시스템 설정/라이트/다크, 기본 시스템)은 기기에만 저장하고(`shared_preferences`, 키 `theme_mode`), 앱 시작 때 첫 화면 전에 읽습니다.
- 저장한 공고: 마감일 바뀐 공고 말풍선, 마감 기준 묶음(이번 주/다음 주/그 이후/마감일 없음/지난 공고, 주는 월요일 시작), 모집 끝남·학교 공지에서 삭제됨 표시와 '목록에서 지우기', 북마크 토글과 짧은 알림. 저장을 끈 줄은 다시 켤 수 있게 다음 새로고침까지 남깁니다.
- 프로필: 학적(학교·학과는 아래 창에서 선택, 학년·재학 상태는 칸 선택, 다시 누르면 비움) → 관심 분야·희망 직무 칩(고른 개수 표시) → 저장하기 → 화면 → 계정(로그인 모드에서만). 로그아웃은 앱 바에서 계정 칸으로 옮겼습니다. 탈퇴하기는 화면 버튼만 있고 "아직 준비 중" 안내만 띄웁니다. 학교·학과 선택 창(2026-10-25)은 기본 아래 창 대신 화면 가운데 팝업(둥근 모서리, 닫기 버튼, 고른 줄은 칩 색 면과 원 체크)으로 바꿨고, 항목이 8개를 넘으면(학과) 이름으로 찾는 칸이 있습니다.
- 로그인: 네이비(다크 `#0F1222`) 바탕, 말풍선 로고, 예시 말풍선 3개, Google 브랜딩 가이드의 Light 버튼(흰 바탕·`#747775` 테두리·표준 G 로고)과 "Google 계정으로 시작하기", 성적·학번 안내, 약관 동의 문구(링크 자리만). 알림 약속 문구 없음.
- 확인: `flutter analyze` 통과, `flutter test` 62건 통과(실서버 테스트 2건은 기존대로 건너뜀), 디버그 APK 빌드 성공. 임시 위젯 스크린샷으로 라이트·다크 화면을 확인했습니다. 실기기·에뮬레이터에서는 아직 보지 않았습니다.
- 남은 일:
  - 실기기에서 다크 대비, 상태 표시줄 아이콘 색, 시스템 설정 전환을 확인해야 합니다.
  - 탈퇴(2026-10-31, D-024, 브랜치 `feat/first-login-profile`): 확인 창 → Google 계정 다시 확인 → `DELETE /v1/profile` → Firebase 계정 삭제 → 로그인 화면. 기기의 학과 통계 추천 답도 지웁니다. 같은 브랜치에서 첫 로그인(서버에 프로필 없음) 때 프로필 입력 세 단계를 바로 띄웁니다. `flutter test` 131건 통과(2건 건너뜀), 실기기 확인 전입니다.
  - 이용약관·개인정보 처리방침 문서와 링크.
  - 하단 탭(2026-10-25): 바닥에 붙은 `GwTabBar`로 바꿨습니다. 고른 탭은 채운 아이콘과 진한 색·굵은 글자로만 구분하고(라이트 네이비, 다크 `#C9D2FF`), 색과 아이콘은 0.32초 동안 부드럽게 바뀝니다. 누르면 아이콘과 이름 둘레가 버튼처럼 둥근 사각형으로 칠해졌다가 손을 떼면 천천히 사라지고, 다른 탭을 고르면 짧은 진동이 있습니다. 탭 화면은 좌우로 밀리며 바뀝니다(오른쪽 탭으로 가면 오른쪽에서 들어옴). 목업 v2의 떠 있는 캡슐은 시험해 본 뒤 팀장 결정으로 쓰지 않습니다(D-010 확인 표). 실기기 확인 전입니다.

## 로고와 앱 아이콘 (2026-10-25, D-011)

- 로고 A1(라임 말풍선 안 직접 그린 "귀띔")을 확정했고, 원본 SVG를 `docs/brand/`에 두었습니다.
- Android 런처 아이콘을 Flutter 기본 아이콘에서 귀띔 아이콘으로 바꿨습니다. Android 8 이상은 적응형 아이콘(네이비 바탕 + 벡터 전경), 그 미만은 `mipmap-*` PNG입니다.
- 앱 안 '귀띔' 배지(`GwBadge`)와 로그인 화면 로고도 새 로고로 바꿨습니다. `lib/ui/logo.dart`가 `logo.svg`의 path를 그대로 `CustomPainter`로 그리고, 테스트가 두 path가 같은지 확인합니다. 로고를 고치면 SVG와 이 파일을 함께 고칩니다.
- 앱 시작 인트로를 넣었습니다. 시스템 시작 화면은 네이비 바탕만 보이고, `lib/ui/intro.dart`가 이어받아 말풍선을 꼬리 끝에서 등장시킨 뒤 '귀띔'을 한 획씩 채우고 앱으로 넘어갑니다(1.25초). 시작 화면 바탕색과 인트로 바탕색이 같아야 하고, 테스트가 이를 확인합니다.
- 남은 일: 런처 아이콘, 시작 인트로, 앱 안 로고를 실기기에서 확인하기. 아래 목록대로 봅니다.

### 실기기 확인 목록

실행 방법: 홈·브리핑·리포트·프로필은 샘플 모드(`flutter run`)로 볼 수 있습니다. 샘플 모드는 화면 왼쪽 위 '샘플 자료' 띠로 구분합니다(공고도 `[합성 샘플]`). 로그인 화면은 dev 서버 모드(`GWITTIM_API_BASE`와 `google-services.json` 필요, `apps/mobile/README.md`)에서만 나옵니다. 브리핑은 하루 첫 실행에만 뜨므로 이미 봤다면 앱 데이터를 지우고 다시 엽니다.

런처 아이콘

1. 홈 화면과 앱 서랍: 네이비 바탕에 라임 말풍선이 있고, 꼬리와 글자가 잘리지 않는지. 런처 설정에서 아이콘 모양(원, 둥근 사각형)을 바꿔 봅니다.
2. 아이콘 아래 이름이 '귀띔'인지.
3. 최근 앱 화면과 설정의 앱 정보에서도 같은 아이콘인지.
4. Android 13 테마 아이콘을 켜도 귀띔은 원래 색으로 남습니다. 단색 아이콘을 넣지 않아서 그렇고, 정상입니다.

시작 인트로

5. 앱을 켜면 네이비 바탕에 말풍선이 꼬리 끝에서 튀어나오고, '귀띔'이 한 획씩 채워진 뒤 앱 화면으로 넘어가는지.
6. 등장이 끊기지 않고 매끄러운지. 디버그 빌드는 원래 느리므로 릴리스 빌드로 봅니다.
7. 기기를 다크 모드로 두어도 시작 화면과 인트로는 네이비 바탕인지. 시작 화면에서 인트로로 넘어갈 때 바탕색이 깜빡이지 않는지.
8. 로그인 모드에서 빈 네이비 화면이 너무 오래 머물지 않는지(Firebase 준비가 끝나야 인트로가 시작됩니다).
9. 접근성에서 애니메이션 제거를 켜면 인트로 없이 바로 앱이 나오는지.
10. 홈 버튼으로 나갔다가 돌아올 때는 인트로가 다시 나오지 않는지.

앱 안 로고

11. 로그인 화면 왼쪽 위 큰 로고.
12. 홈 맨 위 배지: 옆 날짜 글자와 높이가 맞는지.
13. 하루 첫 브리핑 화면 맨 위 배지.
14. 공고 리포트 '한 줄로 말하면'의 작은 배지: 받침 ㅁ의 속이 보이고 획이 뭉개지지 않는지.
15. 프로필 맨 위 말풍선의 작은 배지.
16. 프로필 > 화면에서 라이트와 다크를 바꿔 11~15를 다시 봅니다. 다크에서도 라임 면 위 네이비 글자여야 합니다.
17. 기기 글자 크기를 크게 하면 옆 글자는 커지지만 배지는 그대로입니다(이전 알약 배지는 안의 글자가 같이 커졌음). 너무 작아 보이면 크기 조정이 필요합니다.
18. TalkBack을 켜고 배지를 누르면 '귀띔'으로 읽는지.

## 앱 화면 다듬기 (2026-10-25, D-012)

- [ui-polish-spec.md](ui-polish-spec.md) U1~U10을 `feat/ui-polish` 브랜치에 구현했습니다. 이 브랜치는 아직 열린 PR #31~#36이 합쳐진 상태(`local/device-check`)에서 시작해서, PR은 그 PR들이 병합된 뒤에 올리는 것이 깔끔합니다.
- 하단 탭 '오늘·공고·저장함'(직접 그린 아이콘과 라임 점), 내 정보는 홈 오른쪽 위 버튼. 홈은 숫자 요약·다가오는 마감·상위 3개, 공고 탭에 전체 목록.
- 로딩은 스켈레톤과 로고 점, 오류·빈 화면은 말풍선 그림과 앱 버튼, 들어가는 화면은 `gwRoute` + `GwTopBar`.
- 리포트: 오래된 정보 안내를 요약 아래 상자로, 근거는 인용 상자, 조건 줄은 이름표 + 본문. 브리핑: 좌우 여백 맞춤, 아래 버튼 위 그라데이션.
- 내 정보: 요약 카드 → 안내 → 설정(화면·계정), 고치기는 세 단계 화면.
- 검증: `flutter analyze` 이슈 0, `flutter test` 89건 통과(2건 건너뜀). 에뮬레이터(샘플 모드)에서 라이트·다크·글자 1.3배로 홈·공고·리포트·브리핑·저장함·내 정보·고치기를 봤습니다.
- 남은 일: 실기기 확인, 로그인 모드에서 로고 점 로딩 확인(에뮬레이터는 샘플 모드만 봄), TalkBack으로 탭·점·단계 표시 읽기 확인.

## 꼬리표 규칙 보강 (2026-10-20, D-008)

- 분석 `rule-0.2`, 추천 `rank-0.2`: 부서명 오탐 제거, 직무·학과 키워드, 행정 공지(`admin_notice`)는 꼬리표 없이 게시하고 추천에서 제외.
- 병합 후 `Gwittim-batch`를 새 main으로 갱신하면, 분석 버전이 바뀌었으므로 다음 배치가 기존 공지 43건을 다시 분석합니다(gemma4 몇 분 사용).

## 게시판 추가와 꼬리표 보강 (2026-10-26, D-013)

- 수집 게시판을 공지사항·장학공지·채용공지·근로게시판 4개로 늘렸습니다(P0 범위 변경, SPEC 0.3). 출처 ID는 게시판마다 따로입니다.
- 분석 `rule-0.3`: 채용공지의 외부 '직원 채용'을 채용으로, 장학·학사 공지는 제목에서만 꼬리표, 채용 제목 키워드(공단·공사, 세일즈, 생산직 등), 서류 줄은 미해석 조건에서 제외. 제목의 `[모집완료]`·`(마감)`은 `closed`.
- 추천 `rank-0.3`: 마감일 모르는 공고는 게시 60일 뒤 기본 추천에서 제외.
- 앱: 공고 리포트에 게시판 이름 표시.
- 검증: `uv run pytest` 122건 통과(3건 건너뜀), `flutter analyze` 이슈 0, `flutter test` 91건 통과(2건 건너뜀). 실사이트 시험 수집 117건(로컬 파일, 규칙 분석만)에서 추천 후보 28 → 52건.
- 병합 후 할 일:
  - API 다시 배포(추천 `rank-0.3`이 API에 들어 있음): `gcloud run deploy gwittim-api --source . --project=gwittim-dev --region=asia-northeast3`
  - `Gwittim-batch`를 새 main으로 갱신. 다음 배치가 기존 43건을 다시 분석하고 새 게시판 글 70여 건을 처음 분석합니다(gemma4로 평소보다 오래 걸림, 작업 제한 1시간).
- 남은 일: 실제 배치(gemma4 포함) 결과와 앱 화면 확인. 채용 공고는 포스터 이미지라 마감일·조건을 거의 못 읽습니다.

## 포스터 이미지 대체텍스트 (2026-10-26, D-014)

- 수집기가 본문 이미지의 대체텍스트(alt)를 `[이미지 설명]` 아래 본문으로 넣습니다. 채용·장학 포스터 상당수에 학교가 포스터 글을 옮겨 둔 alt가 있습니다.
- 분석 `rule-0.4`: 두 자리 연도(`26.12.30(수)`, 요일 일치 시), 대상과 무관한 '제한 없음' 제외, 거주·국적 조건과 복학생·입학예정자 혼합 줄은 미해석 조건.
- 이미지 OCR은 보류(D-014).
- 검증: `uv run pytest` 133건 통과(3건 건너뜀), 계약 검증 통과. 실사이트 117건에서 마감일 있는 추천 후보 9 → 13건.
- 병합 후 할 일: `Gwittim-batch` 갱신만(API·앱 변경 없음). alt가 붙는 공고는 한 번 수정본으로 다시 들어옵니다.

## 리포트 체크리스트 정리 (2026-10-27, D-015)

- 열린 PR: #42 로그인 안내, #43 근로 기간 마감 오인 수정(`rule-0.5`), #44 같은 종류 확인 항목 묶기, 그리고 이 작업(#43·#44 위에 쌓음, `rule-0.6`). #43·#44를 먼저 병합합니다.
- 분석: 미해석 조건의 번호·기호·항목 이름 떼기, 제목 줄 빼기, 같은 문구 하나로, '우대 사항' 표시.
- 앱: 지원 자격과 우대 사항을 나눠 묶기, 묶인 근거는 형광펜 없는 점 목록, 3개 넘으면 '○개 더 보기'.
- 검증: `uv run pytest` 142건 통과(3건 건너뜀), `flutter analyze` 이슈 0, `flutter test` 94건 통과(2건 건너뜀). 에뮬레이터에서 임시 로컬 API로 실제 공고 리포트 확인.
- 병합 후 할 일: `Gwittim-batch` 갱신(API는 바뀌지 않음).
- 에뮬레이터 주의: 앱을 여러 번 다시 설치하다 화면이 검게만 나온 적이 있습니다. 앱은 정상 동작 중이었고 에뮬레이터를 다시 켜니 해결됐습니다. 에뮬레이터 시간대가 GMT라 날짜가 한국보다 하루 이르게 보일 수 있습니다.

## 로그인 소개 장면과 화면 피드백 반영 (2026-10-29, D-016)

- 브랜치 `feat/home-feedback`(main 최신 위). PR #38 병합 뒤에 만든 로그인 작업 커밋 5개를 옮겨 왔습니다.
  - 로그인 소개 장면 3개(말풍선·체크리스트·추천)
  - 화면 크기 맞춤(버튼 아래 고정)
- 피드백 반영:
  - 마감 임박·다가오는 마감은 관련 공고에서만 뽑습니다.
  - 브리핑 문구 구체화, 0건 칸 숨김
  - 졸업이면 학년 숨김
  - 로그인 3번째 장면 문구 변경
- 검증: `flutter analyze` 이슈 0, `flutter test` 전체 통과. 실기기·에뮬레이터 확인은 아직 안 했습니다.
- 실기기에서 로그인 소개 장면이 첫 말풍선에서 멈추던 문제는 해결됐습니다(2026-11-04 팀장 확인).

## 달력 탭 (2026-10-29, D-017)

- 브랜치 `feat/calendar`(`feat/home-feedback` 위, PR #47 다음에 병합).
- 하단 탭 '달력': 월 달력에서 날짜를 고르면 그날 마감 공고. 맞춤 공고(D-016 기준)와 저장한 공고, 점 모양으로 구분.
- 검증: `flutter analyze` 이슈 0, `flutter test` 전체 통과, 에뮬레이터(실서버 로그인)에서 달력·날짜 선택·달 넘기기 확인.
- 한계: 추천 목록 20건 안의 공고만 보여서 먼 마감은 빠질 수 있습니다.

## 브리핑 조건 소식 (2026-10-29, D-018)

- 브랜치 `feat/calendar`에 이어서 커밋.
- 브리핑: 저장 공고 곧 마감, 마감 임박, 새 공고(최근 3일), 진로 관련 기회, 마감 변경. 조건이 맞을 때만 보입니다.
- 머리는 네이비 + 라임. 홈 귀띔 배지도 같은 소식으로 맞췄습니다.
- 검증: `flutter analyze` 이슈 0, `flutter test` 전체 통과, 에뮬레이터(실서버) 라이트·다크 확인.

## 카카오톡 알림톡 출처와 분류 모델 (2026-10-30, D-019)

- 새 출처 `mjc_kakao`를 붙였습니다. PC 카톡에서 학교 채널 대화를 내보낸 txt를 넣으면, 공통 공지만 가려서 게시합니다. 개인 알림과 참여자 전용 안내는 게시하지 않습니다.
- 카테고리와 관심사는 알림톡으로 학습한 모델(`backend/classifier/`, 표준 라이브러리 계산)이 붙입니다. 애매하면 gemma4에 다시 묻습니다(캐스케이드).
- 알림톡의 연도 없는 날짜('9월 11일(금)까지')를 발송일 기준으로 읽어 마감·행사일을 채웁니다. 행사일이 지난 안내는 끝난 공고로 보고, 이미 끝난 알림톡은 처음부터 게시하지 않습니다. 인사 줄은 제목에서 건너뜁니다.
- 계약에서 `source_url`이 null일 수 있게 바꿨습니다(SPEC 0.4). 앱은 원문 링크가 없으면 버튼 대신 안내 문구를 보여 줍니다.
- 학습 코드는 `localModel/`에 있습니다. 카톡 원본·처리 자료·Keras 모델은 git에서 제외합니다.
- 실행: `uv run python -m backend.collectors.mjc_kakao --export-dir <내보내기 폴더>`. Firestore에 올리려면 `GWITTIM_FIREBASE_PROJECT_ID`를 붙입니다. 게시판 배치와 동시에 돌리지 않습니다.
- 실행할 때 `--data-dir`는 게시판 배치와 같은 `Code_Project\Gwittim\data\local`을 줍니다(배치 폴더에는 `data/local`이 없음).
- 2026-10-30 dev Firestore에 한 번 반영했습니다(아래 '병합·배포'). 앱에서 알림톡 공고 확인은 남아 있습니다.

## 학과 통계 보조 점수와 프로필 칩 (2026-10-30, D-020)

- 학과를 입력한 모든 학생에게, 그 학과 졸업생이 많이 가는 직무·관심사와 맞는 공고를 조금 더 위로 올립니다(`rank-0.4`, 가중치 20). 직접 고른 관심사·직무(40·35)가 더 셉니다. 추천 이유는 '학과 졸업생 진로'입니다.
- 통계표는 `contracts/stats/major_prior.json`이고 커리어넷 학과정보로 계산했습니다(SPEC 0.5). 원자료는 저장소에 넣지 않습니다. 다시 만들려면 `data/careernet_majors.json`을 두고 `uv run python -m tools.build_major_prior`, 앱 사본은 `uv run python -m tools.export_mobile_sample`.
- 앱 프로필 고치기의 관심 분야 단계에 학과별 추천 칩 3개를 보입니다. 미리 고르지 않습니다.
- 2026-10-30 API에 반영했습니다(아래 '병합·배포'). 새 앱 빌드로 학과만 입력한 프로필의 추천·리포트 문구 확인은 남아 있습니다.

## 학과 통계 추천 분리 표시와 관심 있음·없음 (2026-10-30, D-021)

- 학과 통계로만 고른 공고는 브리핑 마감 임박·새 공고에 섞지 않고 '학과 통계 추천' 카드로 따로 보입니다. 홈 다가오는 마감에는 표시를 붙여 함께 보입니다.
- 브리핑 카드의 '관심 있음/없음' 답은 기기에만 남깁니다. '관심 없음'이 3번 이어지면 30일 쉬고, 학과를 바꾸면 다시 봅니다.

## 앱 문구 말투 (2026-10-30, D-022)

- 앱 문구에서 해요체를 빼고 명사형(배지·칩·한 줄·버튼)과 합쇼체(알림·안내)로 바꿨습니다. 규칙은 `ui-style.md` §2 문구에 있습니다.
- #46~#51과 함께 `feat/integrate-p0` 한 PR(#52)로 병합했습니다. 새 화면 문구도 이 규칙으로 씁니다.

## 병합·배포 (2026-10-30)

- PR #52(#46~#51 + 말투 변경)를 main에 병합했습니다(`bc57d6b`). #48은 기준 브랜치가 달라 닫았고, 커밋은 main에 들어 있습니다.
- API 다시 배포: `gwittim-api-00005-dtb`가 트래픽 100%를 받습니다(추천 `rank-0.4`). 토큰 없이 부르면 401, 새 리비전 오류 로그 없음.
- `Gwittim-batch`를 `bc57d6b`로 갱신했습니다. 분석 버전이 바뀌어 다음 정기 배치(10/31 09:00)가 게시판 공고를 다시 분석합니다(gemma4로 평소보다 오래 걸림).
- 알림톡: 6개 방 내보내기(287건)를 분석해 끝나지 않은 15건만 dev Firestore에 게시했습니다(마감 전 6, 마감 미상 9). 지난 272건은 게시하지 않았습니다. 기록은 `data/local/kakao_firestore.log`.
- 확인: dev Firestore 게시 공고 153건(게시판 138 + 알림톡 15)을 main 코드로 추천해 봤습니다. 학과만 입력한 경영학과 프로필은 상위 50건 중 10건에 '학과 통계' 이유, 상위 20건 중 알림톡 4건.
- 새 APK: `data/local/apk/gwittim-bc57d6b.apk`(main `bc57d6b`, dev API). 예전 빌드는 원문 링크가 없는 알림톡 공고를 읽지 못하므로 팀원도 이 빌드로 바꿔 설치해야 합니다.
- 남은 확인: 실기기에서 로그인 후 피드의 알림톡 공고, 학과 통계 추천 카드, 달력 탭. 배포된 API를 실제 토큰으로 부른 확인은 아직입니다.

## 병합·배포 (2026-11-01)

- 통합 PR #62(#25, #53~#61 + 통합 정리)를 main에 병합했습니다(`9b6367c`). 원래 PR 10개는 함께 병합됨으로 닫혔습니다.
  - 통합하며: #57·#58 결정 번호가 겹쳐 추천 순서를 D-027로 바꿈, 탭 간 응답 캐시에 탈퇴 연결, SPEC 버전 기록 합침
  - 팀장 피드백으로 같은 PR에 더함: 공고 탭 머리를 당기면 칩으로(카드 모양 칩), 시작 인트로를 첫 화면 뒤에 시작
- API 다시 배포: `gwittim-api-00006-msl`이 트래픽 100%(추천 `rank-0.5`, 검색 `q`·`category`, 탈퇴 경로). 토큰 없이 부르면 401, 새 리비전 오류 로그 없음.
- `Gwittim-batch`를 `9b6367c`로 갱신했습니다. 작업 스케줄러 작업은 그대로 `mjc_www`를 직접 부릅니다(#25의 `scripts/run_batch.ps1`로는 바꾸지 않음).
- 게시판 배치를 수동으로 한 번 돌렸습니다(14:53~15:02, gemma4): 목록의 112건을 `rule-0.7`로 다시 분석해 게시. 목록에서 밀려난 예전 공고 26건은 다음에 목록에 다시 나올 때까지 예전 분석 그대로입니다.
- 알림톡 배치를 Firestore로 한 번 돌렸습니다(15:03~): 게시 12건, 게시판과 같은 공고라 내린 것 1건(Learning C.R.E.W 대면특강), 지난 공고 274건. 신청 사이트가 붙은 알림톡 92건, 관련 학교 공지가 붙은 것 14건(지난 공고 포함).
- #63을 병합했습니다(`41896cc`): 공고 탭 칩 줄을 제목 아래에 늘 두고 당기면 새로 고침만, 새로 고침이 안 되던 버그 수정, 공고 카드 단순화(분류 옆 마감, 조건 상태는 오른쪽 칩), 조건 배지를 목록·리포트 모두 연한 톤(충족 네이비·확인 필요 주황·미충족 빨강). 앱만 바뀌어 API 배포는 없습니다.
- 새 APK: `data/local/apk/gwittim-41896cc.apk`(main `41896cc`, dev API, 릴리스). `gwittim-9b6367c.apk`는 공고 탭 새로 고침 버그가 있어 쓰지 않습니다.
- 남은 일: 실기기에서 로그인 후 첫 프로필 안내·탈퇴, 알림톡 신청 사이트·관련 학교 공지, 공고 탭 검색·칩. 배포된 API를 실제 토큰으로 부른 확인은 아직입니다.

## 지원 자격 거르기 강화 (2026-10-31, D-023)

- 분석 `rule-0.7`: LLM 확인 항목은 신청자 본인 조건만 받고, 이미 판정한 줄의 일부·팀 구성·혜택·안내 문장은 뺍니다. '휴학생 … 불가'를 허용으로 읽던 문제, '재·휴학생'을 휴학생만으로 읽던 문제, '고등학교 졸업자…' 줄을 졸업생만으로 읽던 문제도 고쳤습니다.
- 에뮬레이터(임시 로컬 API + 재분석 결과)에서 프레젠테이션·근로장학·S-OIL 리포트를 확인했습니다.
- 병합 후 할 일: `Gwittim-batch` 갱신. 다음 배치가 모든 공고를 LLM으로 다시 분석합니다.

## 맞춤 공고 순서: 마감일 있는 공고 먼저 (2026-11-01, D-027)

- 추천 `rank-0.5`: 마감일이 없거나 지난 공고의 시기 점수를 평가 불가 대신 0으로 매깁니다. 관심도가 같으면 마감일이 확인된 공고가 앞에 옵니다.
- 병합 후 할 일: API 다시 배포 (팀장 요청 후). 배치·앱 변경은 없습니다.

## 알림톡과 게시판 공고 짝, 신청 사이트 (2026-11-01, D-025)

- 알림톡 배치가 게시판 공고와 짝을 찾습니다. 같은 공고면 알림톡을 게시하지 않고, 묶음 안내 등은 리포트에 '관련 학교 공지'로 게시판 공고를 붙입니다. 본문에 적힌 학교 사이트는 '신청 사이트 열기' 버튼이 됩니다.
- 계약: Notice에 선택 필드 `apply_url`, `related_notices` (SPEC 0.8, `schema_version` 1.0 유지).
- 병합 후 할 일
  - API 다시 배포 (앱이 새 필드를 받도록, 팀장 요청 후)
  - 게시판 배치가 끝난 뒤 알림톡 배치를 Firestore로 한 번 실행: `GWITTIM_FIREBASE_PROJECT_ID=<id> uv run python -m backend.collectors.mjc_kakao --export-dir <폴더> --data-dir <Gwittim\data\local>`. 분석 버전이 바뀌어 알림톡 287건을 다시 분석합니다(gemma4 포함 약 20분).
  - 새 앱 빌드

## 앱 성능 점검과 탭 간 응답 재사용 (2026-11-01)

- 점검(에뮬레이터, 같은 동작 자동 반복): 디버그 빌드는 첫 화면 4.0초, 탭 전환 중 최대 147ms 멈춤. 프로파일 빌드는 1.1초, 51ms. 시연·배포는 릴리스 빌드로 합니다.
- Cloud Run은 쉬다가 첫 요청에 약 4.8초 걸렸습니다(5번 중 2번). 최소 인스턴스 설정은 비용이 들어 팀장 결정으로 남깁니다.
- 앱을 켜면 네 탭이 함께 만들어져 추천·저장·프로필을 각자 요청했습니다. `CachedNoticeRepository`(`lib/data/cached_repository.dart`)가 같은 요청은 한 번만 보내고 받은 응답을 5분 동안 탭끼리 나눠 씁니다. 저장·저장 취소, 프로필 저장, 당겨서 새로 고침 때 해당 응답을 버립니다.
- 임시 로컬 API에서 센 요청 수: 시작 7 → 3, 탭 한 바퀴 3 → 0, 리포트 열고 돌아오기 4 → 1.
- 남은 확인: 실기기 프로파일 빌드로 그리기(GPU) 시간. 에뮬레이터에서는 프레임의 약 15%가 그리기 시간을 넘겼는데, 에뮬레이터 그래픽 변환 탓일 수 있습니다.

## 공고 탭 검색·분류 칩 (2026-11-01, D-026)

- 공고 탭 제목 아래에 검색·분류 칩 줄(카드 같은 사각형)을 늘 둡니다. '검색' 칩을 누르면 그 자리에 검색 칸이 뜹니다. 공고 카드는 분류 옆에 마감을 두고, 조건 상태는 오른쪽 칩에만 둡니다(#63).
- 시작 인트로가 안 보이던 문제: 인트로 시계가 첫 화면을 그리기 전부터 흘러, 뒤의 앱이 첫 화면을 만드는 동안(디버그 빌드 몇 초) 다 끝나 버렸습니다. 첫 화면을 그린 뒤 시작하도록 고쳤습니다(`lib/ui/intro.dart`). 프로파일 빌드에서는 말풍선 등장·글자 채움이 보이고, 디버그 빌드는 첫 화면 뒤에도 프레임이 밀려 여전히 거의 안 보입니다.
- 서버 `GET /v1/recommendations`가 `q`(검색어)·`category`(분류)를 받아 추천 후보 전체에서 거릅니다. 앱은 추천 목록을 50건씩 받습니다(달력·브리핑도 50건 기준).
- #60(탭끼리 응답 나눠 쓰기) 위에 쌓은 브랜치입니다. #60을 먼저 병합합니다.
- 병합 후 할 일: API 다시 배포, 새 앱 빌드. 배포 전 앱은 서버가 `q`·`category`를 무시해 걸러지지 않은 목록을 보입니다.

## 설정 > 앱 정보 (2026-10-27)

- 내 정보 > 설정 카드 맨 아래에 '버전'(1.0.0)과 '오픈소스 라이선스' 줄을 더했습니다. 라이선스 줄은 Flutter 기본 라이선스 화면(`LicensePage`)을 `gwRoute`로 엽니다.
- Pretendard 라이선스(`assets/fonts/Pretendard-LICENSE.txt`)를 에셋에 넣고, 앱 시작 때 라이선스 목록에 등록합니다(`lib/ui/app_info.dart`). Windows 체크아웃의 CRLF는 등록할 때 LF로 바꿉니다.
- 버전은 `app_info.dart`의 `appVersion` 상수이고, 테스트가 `pubspec.yaml`의 version과 같은지 확인합니다. 새 패키지는 넣지 않았습니다. (2026-12-04부터 빌드 버전 `appBuildName`을 씀, 맨 위 절)
- 검증: `flutter analyze` 이슈 0, `flutter test` 98건 통과(2건 건너뜀). 에뮬레이터(샘플 모드)에서 설정 카드를 라이트·다크·글자 1.3배로 보고, 라이선스 목록에 패키지들과 Pretendard가 함께 나오며 Pretendard 본문이 깨지지 않는 것을 확인했습니다. 로그인 모드의 계정 칸과 함께 놓인 모습, 실기기는 아직 보지 않았습니다.
- 한계: 라이선스 화면은 Flutter 기본 모양이라 'Licenses', 'Powered by Flutter' 같은 영어 문구가 그대로 나옵니다. 앱에 한국어 Material 번역(`flutter_localizations`)이 없기 때문입니다.

## 로그인 소개 장면 1 이름표 (2026-11-04, D-029)

- 브랜치 `fix/demo-scene-title`. 장면 1 말풍선 위에 라임 배지 '오늘의 귀띔'과 설명 '앱에서 정리한 오늘 소식'을 한 줄로 넣었습니다. 장면 2 예시 공고는 '컴퓨터공학과 장학생 선발'로 바꿨습니다(발표회는 평점을 보지 않음). 높이를 맞추려고 말풍선 안쪽 위아래 여백을 13 → 10, 말풍선 간격을 10 → 6으로 줄였습니다.
- 검증: `flutter analyze` 이슈 0, `flutter test` 148건 통과(2건 건너뜀). 360×760 화면 크기 맞춤 테스트가 처음 두 시도에서 깨져(넘침 35.75 → 4.25) 여백을 줄여 맞췄습니다. 에뮬레이터(프로파일 빌드, 라이트·다크)에서 처음 넣은 남색 이름표가 남색 바탕에 묻혀 라임 배지로 바꿨고, 두 모드 모두 잘 보이는 것을 확인했습니다. 실기기(S25 Ultra, 라이트)에서도 배지와 장면 2 '컴퓨터공학과 장학생 선발'이 잘 보이는 것을 확인했습니다. 실기기 다크 모드는 보지 않았습니다.

## 체험판 APK 제출 준비 (2026-11-04, D-030)

- 병합 완료: #71(알림톡 카드) → #72(복귀·자정 새로 고침) → #73(401 토큰 재시도) → #74(로그인 장면 이름표, D-029) → #75(약관). #74 브랜치 위에서 `flutter analyze` 이슈 0, `flutter test` 153건 통과(2건 건너뜀).
- #75(`feat/trial-terms`): 이용약관·개인정보 처리방침 원문 `docs/legal/`, 로그인 화면 약관 줄과 내 정보 앱 정보에 링크, 공개 구글 문서 두 개(로그아웃 상태에서 열림 확인), 버전 0.9.0+2. 테스트 155건 통과(2건 건너뜀).
- 릴리스 APK `gwittim-0.9.0.apk`: `feat/trial-terms`에서 빌드, 병합 후 main과 파일 차이 없음 확인. 56.9MB, versionCode 2, minSdk 24, SHA-256 `54ddafdceb4f370e48b81c84e4fcd3352fcb12ef84b68da4a9a654a9c441198d`. 디버그 키 서명(SHA-1이 Firebase 등록값과 일치). APK와 설치 안내 PDF는 저장소에 넣지 않음.
- 확인 완료 (팀장, 2026-11-04)
  - OAuth 동의 화면 게시 상태: 프로덕션
  - 탈퇴 시 Firebase Authentication 사용자, Firestore `users/{uid}` 삭제
  - 다른 계정·다른 폰에서 설치·가입·홈 추천 표시
- 남은 일
  - 드라이브 폴더(APK, 설치 안내 PDF) 링크 공유, 제출 폼에 링크 입력

## 다음 빌드 작업 (2026-11-05 추가, 0.9.0 이후)

- 심사용 제출 빌드는 0.9.0 그대로 둡니다. 아래 두 건은 `main`에 넣고 다음 빌드(0.9.1 등)에 포함합니다.
- 전역 글꼴 배율 상한: 지금은 `auth_gate.dart` 한 곳만 1.2배로 막고, 앱 전체 상한은 없습니다. 기기 글꼴을 최대로 키우면 카드·버튼·탭바가 넘치거나 잘릴 수 있습니다. `MaterialApp`의 `builder`에서 전역 상한(1.3배 안)을 걸고, 큰 글꼴·360dp 폭에서 주요 화면을 확인합니다. 화면 배율(디스플레이 크기)은 막을 수 없어 좁은 폭 대응으로 처리합니다.
- 탈퇴 완료 팝업: 지금은 확인 창('탈퇴하시겠습니까?') → 계정 확인 → 삭제 → 로그인 화면으로 바로 넘어가고, 끝났다는 안내가 없습니다(`profile_screen.dart`). 탈퇴가 끝나면 완료 팝업을 하나 띄웁니다. 문구는 합쇼체(D-020)로 정합니다.
- 상태: 기록만 했고 구현은 하지 않았습니다.

## 지원 조건 판정·추천 순위 수정 (2026-11-10)

- 명세: `docs/eligibility-ranking-fix-spec.md`. 두 PR로 나눔.
- W1 조건 판정(`fix/eligibility-unrestricted`, `rule-0.8`): 제한 없음 문구가 있어도 미해석 조건·불완전 추출이면 `needs_check`. `학년 무관, 소득분위 3분위 이하` 같은 줄도 소득 조건을 남김. `uv run pytest` 214건 통과(3건 건너뜀).
- W2 추천 점수(`fix/ranking-untagged-mismatch`, `rank-0.6`, D-032): 고른 관심사·직무 꼬리표가 없는 공고는 불일치 0. SPEC 0.12, 앱 샘플 재생성. `uv run pytest` 208건, `flutter test` 157건 통과(2건 건너뜀).
- D-020 다시 잼(공고 446건, 학과 31 × 관심사 1위·꼴찌): 상위 5 안 고른 관심사 일치 101 → 102, 91 → 99.
- 남은 일
  - 저장된 공고를 `rule-0.8`로 다시 분석해 `met` → `needs_check`로 바뀌는 건수 세기(W1). '성적 무관 누구나' 같은 줄도 확인 필요로 내려감
  - 두 PR 병합 후 API 다시 배포(팀장 요청 시)
  - 앱 화면 확인은 안 함(앱 코드 변경 없음)

## 알림톡 사람 정답·교차 검증 (2026-11-14)

- 사람 정답 287건 확정(D-033). `labels_human.jsonl` SHA-256 `3473d177…`, 카테고리 κ 0.565, 전체대상 κ 0.654
- `label_agreement.py`: 한쪽 표를 일부만 채워도 겹친 공지로 일치도, 한 사람만 매긴 공지는 그 답을 정답으로
- W3 교차 검증(5겹 × 씨앗 5, 학습은 Gemma 라벨, 채점은 사람 정답, `models/cv_*.json`)

  | 방법 | 관심사 F1(코드 전체) | 관심사 정확히 일치 | 카테고리 정확도 | 교육·비교과 합친 정확도 |
  |---|---|---|---|---|
  | 규칙 | 0.625 | 0.728 | 0.467 | 0.603 |
  | Gemma | 0.647 | 0.777 | 0.498 | 0.659 |
  | 자체 모델 | 0.659 | 0.759 | 0.418 | 0.596 |
  | 캐스케이드 | 0.663 | 0.774 | 0.438 | 0.615 |

  - 관심사: 네 방법 차이가 통계적으로 없음(자체 vs Gemma McNemar p 0.551). 자체 모델은 정밀도가 높고(0.752) 재현율이 낮음. Gemma 호출 21.5%
  - 카테고리: 자체 모델이 Gemma보다 낮음(p < 0.001). 학습 라벨(Gemma)에 `other`가 없어 모델이 `other`를 못 냄. 사람 `other`를 Gemma·모델 모두 `academic`으로 냄(씨앗 0에서 32·38건)
- 남은 일
  - 카테고리 모델을 사람 정답으로 학습하는 교차 검증(학습·채점 겹 분리), 또는 Gemma 카테고리 프롬프트에 보충 규칙 반영 후 재라벨
  - 새 알림톡 수집(`localModel/kakao_collect.py`, `feat/kakao-inbox`)으로 학습 이후 시험 세트 모으기

## 기기 안 알림톡 분류 (2026-11-15, D-034)

- 설계: 팀장 폰 한 대가 학교 채널 알림톡을 자동 수집하고, 개인 알림 거르기와 분류를 그 폰에서 한 뒤 공통 공지만 서버로 보낸다. 일반 사용자에게는 알림 읽기 권한을 요구하지 않는다.
- 브랜치 `feat/ondevice-classifier`. 서버 분류 계산을 Dart로 옮김(`apps/mobile/lib/classifier/`), 모델 파일 사본 `assets/classifier/`.
- 서버 대비 알림톡 287건: 관심사·종류·애매함 판정 모두 287/287, 최대 확률 차 4.4e-16. 골든(모델당 51개) 1e-5 이하.
- S25 Ultra 프로파일 빌드에서 한 건 분류 p95 0.084ms(354자), 0.130ms(600자). 측정 뒤 폰은 0.9.0 제출본(SHA-256 `54ddafdc…`)으로 되돌림.
- 분류기는 아직 앱 화면 어디에서도 부르지 않는다.
- 남은 일
  - 폰 알림 본문 길이 확인(준비 명세 전제 A): 측정 앱 `kr.gwittim.gwittim.probe`를 폰에 설치함(`feat/notif-probe`). 알림 읽기 권한을 켜 두고 학교 알림톡이 모이면 아래로 받는다(기록·결과는 `data/local/notif_probe/`).
    - `adb pull /sdcard/Android/data/kr.gwittim.gwittim.probe/files/notif_probe data/local/`
    - 새 알림톡을 PC 카톡에서 내보내 `kakaoTalk_data/inbox/`에 넣고 `python localModel/kakao_collect.py`
    - `uv run python tools/compare_notif_probe.py`
  - 수집기: 알림 수신 서비스, 서버로 올리는 관리자 전용 통로(API 다시 배포 필요), 마지막 수신 시각 기록
- 개인 알림 거르기·가리기 Dart 이식(`feat/ondevice-kakao-filter`, `lib/classifier/kakao_filter.dart`): 카톡 내보내기 665건에서 종류·가림·제목 모두 파서와 같음. 측정 앱에는 아직 연결하지 않음.

## 카테고리 모델 사람 정답 학습 교차 검증 (2026-11-15, D-035)

- 브랜치 `feat/category-human-cv`. `train_keras.py --cv --train-labels human`, `--compare`.
- 정확도(씨앗 5개 평균): 사람 학습 0.782(보강 있음)·0.769(없음), 지금 앱 배치 방식(Gemma 학습) 0.418, Gemma 0.498. 같은 공지끼리 짝 비교 p < 0.0001.
- 사람 학습 모델이 `other` 39건 중 35건, `extracurricular` 66건 중 49건을 맞힘(Gemma 학습 모델은 둘 다 0).
- 결과 파일: `localModel/models/cv_category_char_avg{,_board}{,_human}.json`, 로그 `data/local/cv_category_*.log` (git 제외)
- 앱 배치 모델을 둘 다 사람 정답 학습으로 교체: 종류 `category_char_avg_board_human`, 관심사 `interest_char_avg_human`. 종류는 Gemma로 안 바꾸고, Gemma는 '기타'일 때 관심사만. `MODEL_VERSION` `kakao-0.2`. 서버·앱 287건 판정 287/287.
- 남은 일
  - 배치 다시 돌려 Firestore에 반영(알림톡 재분석), 앱 화면에서 종류·`other` 칩 확인
  - 폰의 측정 앱은 예전 종류 모델로 빌드돼 있음. 측정 결과 비교 전에 다시 설치할지 정하기
  - `make_check_sheet.py` 자동 채움 기준을 새 모델로 다시 재기(다음 라벨링 전)

## 수집기 폰 업로드 (2026-11-15, D-036)

- 브랜치 `feat/kakao-inbox-upload`. 폰 → `POST /v1/ingest/kakao` → Firestore `kakao_inbox` → 정기 배치(게시판 다음 알림톡 단계).
- 폰 거르기·가림이 PC 파서와 665/665 같음. 폰이 모두 온전히 받으면 공고 287건·ID 그대로.
- 반영 (2026-11-15)
  - 수집 토큰: `data/local/ingest_token.txt`에만 보관(커밋 금지). API 재배포 리비전 `gwittim-api-00007-nxm`(main `075a4ff`)에 `GWITTIM_INGEST_TOKEN` 추가, 다른 설정 유지. 토큰 없음 401·틀림 403·개인 알림 저장 안 함을 배포 서버에서 확인
  - 수집기: `--dart-define`로 주소·토큰을 넣어 빌드, S25 설치(`kr.gwittim.gwittim.probe`). 알림 읽기 권한 유지, 화면에 "서버로 올림" 표시. 귀띔 0.9.0 그대로
  - `Gwittim-batch` → `075a4ff`. 알림톡 배치 손 실행(15:11~15:32): 287건 다시 분석(모두 자체 모델), 게시 8, 지난 공고 278, 게시판과 같은 공지 1, 받은편지함 0
  - 이미 게시한 끝난 알림톡 6건은 예전 분류로 남았다 → 배치가 공개본이 있는 끝난 공고도 분석과 맞추도록 고침(`fix/kakao-past-resync`). 병합 뒤 `Gwittim-batch` 다시 갱신
- 남은 일
  - 평일 학교 알림 1건이 폰 → 받은편지함 → 정기 배치 → 앱까지 가는지, 알림 본문이 잘려 오는지 확인(폰 연결 후 `adb pull` → `tools/compare_notif_probe.py`)
  - 수집기가 안 읽은 메시지 묶음에서 가장 긴 메시지를 알림 시각으로 올리던 문제를 고침(`fix/collector-newest-message`, 2026-11-17 10:06에 예전 공지가 새 발송처럼 올라감). 메시지마다 자기 시각으로, 방별 마지막 처리 시각 이후만 올린다. 폰에 다시 설치해야 반영된다
  - 수집기 재빌드 방법: `GWITTIM_PROBE=1 flutter build apk --release -t tool/notif_probe/main.dart --dart-define=GWITTIM_INGEST_URL=<API>/v1/ingest/kakao --dart-define=GWITTIM_INGEST_TOKEN=<data/local/ingest_token.txt>` → `adb install -r --user 0`

- 실제 알림 확인 (2026-11-17)
  - 11/16 학교 알림 2건이 폰 → `kakao_inbox`까지 15초 안에 도착, 폰 분류 `kakao-0.3`
  - 본문이 200자에서 잘림. 폰 기록으로 확인: 알림의 모든 본문 칸(`text`, `messages`)이 200자, `big_text` 없음 → 카카오톡 알림 한도. 수집기 쪽 문제 아님
  - 예약 작업이 `mjc_www`만 불러 알림톡 단계가 돌지 않았음 → 실행 명령을 `scripts\run_batch.ps1`로 교체(이전 명령은 `%TEMP%\gwittim_task_action_backup.txt`)
  - 11/16 18:00 배치는 1시간 제한에 걸려 강제 종료(원인 미확인)
  - 바꾼 뒤 수동 실행(11/17 02:34, 13분, 결과 0): 받은편지함 2건 중 보건실 안내는 게시, AI 특강은 같은 게시판 공고가 있어 알림톡 게시 안 함(D-025)
- 미리보기 안내(D-040): #100 병합(`e582675`), `Gwittim-batch` 갱신. 다음 배치부터 폰으로만 받은 공고에 `body_preview`. 앱 안내 문구는 새 앱 빌드 필요

## 알림톡 종류 모델 보강 (2026-11-15, D-037)

- 브랜치 `feat/error-case-experiments`. 사람 정답 6건 정정(새 SHA `45b9e7bd…`), 종류 모델 드문 종류 가중치로 재학습, `MODEL_VERSION` `kakao-0.3`.
- 교차 검증 종류 정확도 0.782 → 0.831. 관심사 꼬리표별 문턱은 효과 없어 안 씀.
- 남은 일 (병합 뒤)
  - `Gwittim-batch` 갱신. 다음 정기 배치가 알림톡을 다시 분석한다(모두 자체 모델이라 20분 안팎)
  - 폰 수집기 다시 빌드·설치(폰 분류는 `kakao-0.2` 모델로 남아 있음. 서버 배치가 다시 분류하므로 게시에는 영향 없음)
- 반영 (2026-11-15): #99 병합(`a3e9316`), `Gwittim-batch` → `a3e9316`. 수집기 APK `data/local/apk/gwittim-probe-a3e9316.apk` 빌드(안의 종류 모델 SHA-256이 저장소 파일과 같음). S25에 덮어 설치(23:38, `adb install -r --user 0`), 알림 읽기 권한 유지 확인

## 교외 공고 출처 (2026-11-16, D-038)

- 조사: `external-source-candidates.md`(저장소 미등록). 12곳 robots·약관·API 확인
- 결정: 이용자 전체에 걸린 약관 금지가 없으면 본문까지 수집(회원 조항은 세지 않음)
  - 수집: 위비티, 콘테스트코리아, 올콘, 씽굿, 씽유, 링커리어. API로만: K-Startup. 제외: 캠퍼스픽, 요즘것들, 대티즌
  - 에이전트가 후보를 찾고 주최 측 페이지까지 따라감(robots 준수, 3초 간격, 제외 사이트 안 엶). 판단은 로컬 Gemma
- 맞춤 에이전트(D-039): 사용자가 공고에서 요청하면 공고 상세 분석·유사 공고·필요 기술·지원 가능성을 사용자 기준으로 안내. 외부 LLM 전제(D-004 일부 변경). 제공사·비용 상한·요청 한도 미정
- 상태: 결정만, 구현 없음
- 남은 일
  - K-Startup API 활용신청(팀장 계정)
  - 자동 수집·SPEC 범위 변경 PR
  - 맞춤 에이전트: 제공사·월 비용 상한 결정, 처리방침 갱신

## PC 카톡 자동 내보내기 (2026-11-18, D-041)

- 브랜치 `feat/kakao-auto-export`. `scripts/export_kakao.ps1` → `<kakaoTalk_data>\auto`, `run_batch.ps1`이 알림톡 단계 앞에서 부르고 수집기는 방마다 가장 새 파일만 읽음.
- 숨긴 PowerShell로 6개 방 17초. 기존 공고 287건 그대로, 놓친 공고 6건과 폰 공고 2건의 전문이 들어옴.
- 남은 일
  - 병합 뒤 `Gwittim-batch` 갱신. 다음 정기 배치 로그(`batch.log`)의 `kakao_export` 줄 확인
  - PC 화면 잠금 상태에서 건너뛰는지 확인(잠금이면 skipped여야 함)
  - PC 카톡이 꺼져 있으면 스크립트가 켠다(`feat/kakao-export-autostart`). 꺼진 상태에서 켜는 경로는 아직 실제로 돌려 보지 않았다
  - PC 카톡이 로그아웃·업데이트되면 건너뛴다. 완료 알림에 "카톡 내보내기 skipped"가 반복되면 PC 카톡 확인

## 미결·차단 사항

- 앱 화면 확인 (2026-10-18): 실기기·에뮬레이터 대신 임시 웹 빌드로 피드·상세·저장·프로필을 확인했습니다. 웹 빌드는 저장소에 넣지 않았습니다. 웹에서는 한글 글꼴이 늦게 로드되는 현상이 있었고, 이는 웹 전용입니다.

- Firebase dev/prod 프로젝트와 Cloud Run 생성은 팀장의 생성 요청이 필요합니다. W6(실제 로그인·Firestore 연동)과 배포가 여기에 막혀 있습니다.
- Ollama 설치와 로컬 모델 평가(W8)는 아직 하지 않았습니다. 지금 분석은 규칙 기반만 씁니다.
- 이 PC에 Android 에뮬레이터(AVD)가 없고, Android SDK 라이선스 일부가 미수락 상태입니다(`flutter doctor --android-licenses`, 팀장 직접 수락).
- 사전(학과·카테고리·관심사·직무)은 draft 상태입니다. 실공고에서 "전공심화과정 포함" 표기를 확인했으므로 grade 1~4는 유지합니다.

- 대회 마감일 공식 공지 변경 여부 팀장 확인 필요.

## 교외 공고 수집기 1차 (2026-11-21, D-038)

- 위비티(`wevity_contest`)·콘테스트코리아(`contestkorea_contest`) 어댑터와 예의 바른 요청기(`backend/collectors/common/http_polite.py`: robots·3초 간격·429/403 멈춤·실행당 상한). `uv run python -m backend.collectors.wevity`, `... contestkorea` (`--dry-run`으로 건수만 확인).
- 앱 출처 이름 표시는 #120에서 추가. 정기 배치 연결(2026-11-22, #124): `scripts/run_batch.ps1`이 게시판 다음, 알림톡 앞에 위비티 → 콘테스트코리아를 차례로 돈다. 실패해도 배치는 이어가고 완료 알림에 '교외 게시 N'을 붙인다. `-NoExternal`로 끈다. 적용하려면 `Gwittim-batch`를 갱신해야 한다
- 아직 안 한 것: 주최 측 공식 페이지 따라가기, Gemma 대상 판별, 링커리어 등 나머지 출처. 두 출처 사이 같은 공고 묶기는 2026-11-23 완료(D-048, 아래)

## 맞춤 에이전트 API: DeepSeek (2026-11-22, D-044)

- `backend/agent/llm.py`에 `deepseek` 제공자 추가(`deepseek-flash`, `reasoning_effort: none`(11-22 low에서 변경), `json_object`, 시간대별 단가로 비용 추정). `api`(Anthropic)는 남겨 둠
- 동의 화면·처리방침·명세의 받는 곳을 DeepSeek(중국), 보관을 "DeepSeek 기준, 학습에 쓰일 수 있음"으로. 동의 version `2026-11-22`(기존 동의자는 다시 동의)
- 사람이 할 일: DeepSeek Platform 충전 → 키를 환경변수 `DEEPSEEK_API_KEY`로(저장소·대화에 붙이지 않음) → 플랫폼 설정에서 학습 거부('모델 개선') 끄기 → `GWITTIM_LLM_PROVIDER=deepseek`로 로컬 서버 → 상세 분석 1건, 로그의 토큰 수·`cost_krw` 확인
- 로컬 실제 호출 확인(2026-11-22): 합성 공고 1건·명지 실제 공고 4건 성공. 생각 끔 기준 건당 약 0.6~0.9원·4~5초, 리포트에 영어 코드 0건(입력 한국어화·지시문·출력 치환 #127, 칸 이름 옮김·칩 연결 지시문 #128)
- 아직 안 한 것: Open Platform 이용약관·계약 법인명 확인(P8). Cloud Run 키 등록·배포와 외부 공고 찾기 웹 검색 연결은 2026-11-23 완료(아래)

## 학교 선택과 학교 공지 노출 (2026-11-22, D-043)

- '목록에 없는 학교'(`unlisted`) 학교 사전 항목, 학교 선택 기본값 없음(#125)
- 학교 공지는 프로필 학교가 같은 학생에게만, 학교를 고르지 않았거나 `unlisted`면 교외 공고만(#129, rank-0.8). 앱은 학교 안 고른 학생의 홈·공고 탭에 "학교를 고르면 학교 공지도 볼 수 있습니다." 한 줄
- 배포된 서버·설치된 앱에는 다음 배포·빌드 때 반영

## 두 번째 학교 숭의여대 (2026-11-22, D-045)

- 명세: `docs/school-request-spec.md`(학교 지원 요청 + 숭의 학교 팩, 로드맵은 구현 안 함)
- #130 계약 → #131 수집기·#132 앱 학교 선택 → #133 정기 배치, #134 약관 1차 읽기 도구 모두 병합
- 2026-11-23 정기 배치에서 숭의 공지 30건 첫 수집·게시(09:00), 18:00 배치 게시 4건
- 숭의 공지 게시판 실제 경로는 `/sewu/news/notice.do`(조사 문서와 다름). 본문 이미지(`/_attach/`)는 robots가 막아 받지 않음
- 아직 안 한 것: 학교 지원 요청(대학 목록·요청 화면, S1b·S7~S9 — 대학 목록 자료·문구 결정 전)

## 공통 평가셋과 분석 규칙 (2026-11-22)

- 분석기는 학교 공통 하나. 학교별로는 수집기·학과 사전·확인용 정답 약 20건만 둔다
- 공통 평가셋 `data/local/eval_common/`(git 제외): 명지 사람 정답 20 + 숭의 팀장 확인 정답 15. `build.py`로 합치고 `tools/eval_board_extraction.py`로 채점
- 채점 도구 확장(#135, 카테고리·학교별 점수·학교별 프로필), 공통 규칙 개선(#136, rule-0.9): 35건 기준 마감 정밀도 13/20→14/17, 구조 조건 정밀도 20/31→23/26, 자유 조건 32/41→36/41, 카테고리 9/15→15/15, 명지 회귀 없음
- 숭의 추가 정답 초안 20건(`data/local/sewu_score/sewu_gold_20b_초안.csv`)은 팀장 확인 전이라 평가셋에 안 넣음
- #137·#138 병합. 열린 PR: #104(공고 분석 자체 모델, 팀원 학습 대기)

## 배포와 상세 분석·외부 공고 찾기 (2026-11-23)

절차·기록: [deploy-runbook.md](deploy-runbook.md) (#150). 지금 서버 `gwittim-api-00014-shg` = main `423faf0`, 앱 APK `0.10.4+7`(`data/local/apk/gwittim-0.10.4-302d582.apk`, 팀장 폰 설치), 정기 배치 `Gwittim-batch` = `423faf0`

- 서버 배포: 00008(코드) → 00009(DeepSeek 켬, 시크릿 `deepseek-api-key`, 월 상한 3만 원) → 00010~00014. 되돌릴 곳 00013. 수집 토큰은 아직 일반 환경변수(Secret Manager 이전은 나중에, `final-prep-todo.md`)
- 상세 분석 리포트(#140~#144)
  - 짧은 줄·꼬리표(#140), 지침을 `backend/agent/harness/`로 분리하고 저장본 키·로그에 지침 버전(#141)
  - 첫 카드 '나와 이 공고'(경험·지역·시기와 공고 연결), 판정 낱말 '충족 / 미충족 / 확인 필요', 서버 판정이 미충족일 때만 '지원 자격' 칸이 맨 위(#142)
  - 서버 후처리 `prompt.ground_report`(#144): 역량은 '원문에서 확인할 조건'에 근거 있는 줄만, '(우대)'는 원문 구분으로. 마감이 지났으면 할 일은 "이번 모집은 지원 전에 할 일이 없습니다." 미충족이면 지원 준비·근거 없는 일정 줄을 뺌
  - 지침 버전 `detail-2026-11-23.5`. 지침 시험 `tools/harness_check.py`(서버 판정과 리포트 판정 일치, 품질·형식 점검 분리, `--provider opencode`로 구독 호출)
  - 폰에서 첫 카드는 아직 확인 안 함
- 졸업 예정자 조건(#143, D-046, rule-0.10): '졸업 예정'이 있는 줄은 졸업생 조건이 아니라 직접 확인. 저장 원문 19건 중 7건이 '확인 필요'로 바뀜. 2026-11-23 배치에서 전체 재분석
- 외부 공고 찾기(#145~#148, D-047)
  - `POST /v1/external-search`, 계약 `external_search_request`·`external_search_response`, 크레딧 2개(결과 없으면 환불), 학생이 적은 한 줄(50자)·결과는 저장·로그 안 함
  - 1단계 DeepSeek 웹 검색(`deepseek_web_search`, 생각 끔) → 검색 출처에 있는 주소만 확인(없으면 '출처 확인 안 됨' 표시), 마감은 출처 문장에 있을 때만
  - 2단계 원문 읽기(`deepseek_read_url`) → 응모 대상·마감·주최를 문장 그대로 뽑아 `evaluate`로 충족·확인 필요, 미충족은 빼고 개수만. 못 연 페이지는 '원문 미확인'
  - 앱: 홈 맨 아래 '학교 밖 기회 찾기', 고르는 칩 글자 폭(상세 분석 질문 화면도 같이 고쳐짐), 분류 9개
  - 지침 `harness/external_search.md`·`external_read.md`, 버전 `external-2026-11-23.5`. 1건 약 4~7원, 10~18초
  - 폰 확인(0.10.4): 판정 꼬리표·응모 대상·주최·출처 표시, 원문 열기 동작. 결과 수가 적은 문제(지난 마감 후보) → #148로 지금 접수 중 위주·후보 8개
  - 크레딧 2개는 원가 비율(약 5배)과 안 맞지만 유지, BM 정할 때 다시 봄(D-047)
  - 한계: DeepSeek가 페이지 본문을 돌려주지 않아 인용문 대조 불가, 일부 사이트는 못 엶, 사이트 제한 불가
- 교외 출처 중복 묶기(#149, D-048): 마감이 같고 제목이 거의 같으면(2-gram 0.85 이상 또는 포함) 위비티 쪽만 게시. 18:00 배치에서 콘테스트코리아 쪽 2건(보령머드축제 포스터, 광석이 다시 만나기) 내려감 확인
- 2026-11-23 정기 배치: 교외(위비티 29·콘테스트코리아 21)·숭의(30) 첫 수집

## 1주차 UI (2026-11-23, `feat/ui-week1`)

- 전역 글꼴 배율 상한: 앱 전체 1.3배(`maxTextScale`, `GwMaterialApp`의 `builder`, 팝업·스낵바 포함)
  - 360 폭·글자 2배 점검 테스트 `test/text_scale_test.dart`(브리핑, 네 탭, 내 정보·크레딧·프로필 고치기, 학교 밖 기회 찾기, 리포트)
  - 이 테스트로 찾아 고친 것: 홈 오늘의 귀띔 카드 머리 줄 넘침, 학교 밖 기회 찾기 묶음 제목 넘침, 크레딧 화면에서 돌아올 때 디버그 단언 오류(`setState`가 Future 반환)
  - 에뮬레이터 글자 2배로 확인: 다가오는 마감 메타 줄 '조건 확인 필/요' 끊김 → 짧은 라벨은 통째로 줄바꿈(`keepTogether`)
- 탈퇴 완료 팝업: 탈퇴가 끝나면 로그인 화면에 '탈퇴 완료' 한 번(`AuthGate`가 기억). 위젯 테스트만, 폰 확인 전
- 숭의 학생 화면 점검: 11/23 배치 실제 공고(`data/local/notices.json`)를 올린 로컬 서버 + 에뮬레이터
  - 정상: 학교·학과 선택(숭의 학과 20개), 프로필 요약, 공고 목록, 리포트(출처 '숭의여대 공지사항', 학교 조건 충족, 일정, 첨부 안내, 원문 열기)
  - 추천 순서: 관심 분야를 고른 숭의 학생은 숭의 공지가 50건 중 33번째부터(홈 상위 3·브리핑은 교외 공모전만). 관심 분야 없으면 1~22번째. 숭의 공지 36건 중 관심 분야 태그 7건(명지 공지 60건 중 35건)
  - 졸업생 진로 통계(`assets/stats/major_prior.json`)에 숭의 학과 0개 → '졸업생이 많이 가는 분야'·졸업생 진로 추천이 숭의 학생에게 안 나옴
  - 분석 오류 예: 시스템 일시 중단 안내(12/1 18:20~50)가 '12월 1일 18:50 마감', 인권센터 프로그램이 '장학', '신청방법: 붙임파일 매뉴얼 참조'가 직접 확인 조건
- 그 밖: 내 정보 '버전' 줄은 `app_info.dart` 상수 '0.9.0'이라 0.10.4 APK에서도 0.9.0으로 보임

### 남은 것

- 상세 분석 첫 카드 폰 확인, '출처 확인 안 됨' 표시 폰 확인
- 외부 공고 찾기: 자동 수집 교외 공고를 먼저 보이고 웹 결과를 더하기(결과 수 보강)
- 1주차 UI(`feat/ui-week1`): 폰에서 탈퇴 완료 팝업·큰 글자 확인. 숭의 공지 추천 순서·관심 분야 태그, 숭의 학과 졸업생 진로 통계는 따로 정함
- 숭의 정답 초안 20건 팀장 확인 → 공통 평가셋 55건
- 커밋 안 된 문서: `docs/final-prep-todo.md`(3주 계획, UI 다듬기·작은 기능 시기, 앱 밖 할 일 결정 대기, 크레딧 값 다시 보기), `docs/stage2-results.md`(한 줄)

## 홈 한 목록 (2026-11-24, D-050, `feat/home-single-list`)

- 홈은 마감순 한 목록: 귀띔 말풍선(달라진 것의 건수) → 이번 주 마감 → 새 공고 → 마감이 먼 맞춤 공고. 같은 공고는 한 번만. 명세 [home-single-list-spec.md](home-single-list-spec.md), 검토 뒤 수정 [home-single-list-fix-spec.md](home-single-list-fix-spec.md)
- 제목 줄바꿈: 공고 제목은 `keepTitle`(끝 어절 묶음이 12자를 넘으면 묶지 않음), 안내 문장은 `keepAll` 그대로
- 남은 것: 브리핑 범위(달라진 것만) 구현 전이라 말풍선 건수와 브리핑 머리 숫자가 다를 수 있음, 명세 [briefing-changes-only-spec.md](briefing-changes-only-spec.md). 같은 공모전이 출처 두 곳에서 따로 게시되면 같은 제목이 두 줄 나옴(데이터 쪽, 로컬 자료의 보령머드축제 두 건이 실서버에서도 그런지 확인). 실기기 라이트·다크와 저장한 공고가 있는 홈은 확인 전(에뮬레이터 다크·글자 1.3배는 봄)
- 숭의 추천 순서·태그: 관심 분야를 고른 숭의 학생은 숭의 공지가 추천 33번째부터 나옴(관심 분야 태그 36건 중 7건). 홈 화면이 아니라 추천·태그 쪽 별도 작업(위 '숭의 학생 화면 점검')

## 신청 완료까지 챙기기 (2026-11-23, D-052)

- 조사·진단·설계·검증 기준: [care-loop-spec.md](care-loop-spec.md). 구현 명세 [care-loop-impl-spec.md](care-loop-impl-spec.md), 구현은 아래 절
- SPEC 0.20: P0 제외 '푸시 알림'에 기기 예약 알림을 명시. 신청 챙기기는 앱 안 표시만
- 순서: 마감 시각·마감 설명 수정 → 상세 분석 todo 후처리 → 홈 한 목록 명세 병합 → 지원 건 상태 저장·문구 함수 → 리포트 → 저장함 → 달력 → 홈. 2주차 '앱 안 할 일' 슬롯을 대체하고 넘치면 교외 수집 2단계를 미룸
- 8(b) 효과 시험(11/24): 원문 일부를 넣으면 근거율 98%·경로 25/29로 좋아지나 형식 위반(90자 넘는 줄)이 13 → 27로 늘어 진행 기준 미달. 규칙대로 8a만(care-loop-spec §7)
- 2차 사용자 테스트 12/8~12/9(1차와 같은 사람)

### 구현 (2026-11-24, `feat/care-loop`, 푸시·PR 전)

- 기준 `feat/home-single-list` b80b0b2. 구현 명세 1~7단계 모두 구현, 자른 것 없음
  - 지원 건 상태(저장·준비 중·신청함·이번엔 안 함 + 계산: 마감 지남·모집 끝남·학교 공지에서 삭제됨)를 기기에만 저장(`application_case.dart`), 문구는 함수 하나(`case_view.dart`)
  - 리포트 '내 지원' 카드(상태별 버튼, 되돌리기), 저장함(상태 칩·다음 할 일·남은 날, 끝난 지원 묶음), 달력(상태 칩, 신청함 흐리게·점 없음, 신청 시작 줄), 홈·브리핑(끝난 건 빼기, 말풍선 '신청 시작', 브리핑 지원 건 카드 하루 3개, 강조 하루 1번)
  - 기기 기록 읽기가 늦게 끝날 때 합치는 규칙 4가지와 쓰기 순서(`application_case_test` '기기 기록 읽기가 늦게 끝날 때 합치기')
- 팀장 승인으로 명세와 다르게 한 곳: 기록 없는 저장 공고는 '저장' 상태로 기록, 저장함 줄에서 마감 설명 원문 뺌, 저장함은 북마크 버튼을 두고 상태 칩을 더함(달력만 북마크 대신 칩), 리포트 카드 버튼·되돌리기
- 에뮬레이터 확인 중 고친 것: 되돌리기 알림이 닫히지 않던 문제(Flutter 3.47 기본값), 큰 글자에서 저장함·달력 메타 줄 분류 이름이 단어 중간에서 끊기던 문제
- 확인 뒤 더한 것(팀장 결정): 달력 신청 시작일 마름모 표시·범례, 날짜 머리('신청 시작'·날짜만), 브리핑에서 오늘 시작하며 곧 마감인 건은 '저장한 공고' 카드 하나에 신청 시작 줄
- 검증: `flutter analyze` 이슈 0, `flutter test` 441 통과·2 건너뜀(한국 시간대 기기에서만 도는 시험). 실제 공고 로컬 서버 + 에뮬레이터로 상태 4개 × 홈·브리핑·달력·저장함·리포트를 1.0·1.3배로 확인(넘침 없음, 같은 공고 문구 같음). 신청 시작·마감 변경은 공고 파일 사본(원본은 그대로)으로 확인. 캡처는 그 worktree의 `data/local/care_loop_captures/`(git 제외)

### 남은 것

- 실제 폰 확인 전
- 원문 추출(신청 방법·서류를 원문에서 뽑아 할 일에 쓰기)은 12/8 이후 계약 변경과 함께
- 문구 정리 보류: 달력 일반 공고 줄의 '조건 확인 필요'와 지원 건의 '지원 조건 직접 확인'이 다름(이번에는 그대로 둠)

## 필수 자격·우대 사항 구분 (2026-11-25~26, D-056, `feat/eligibility-preferred`)

- 구현 완료(로컬): 문구 역할을 원문 위치로 구분(`rules.py` `read_lines`), 우대·항목 제한 없음 판정 제외, LLM 경로 같은 기준, 앱 체크리스트·일반 안내 문장. `rule-0.12`
- 로컬 660건 비교(규칙만, LLM 보강 미포함): 우대 71→81, 직접 확인 358→539, 항목 제한 없음 0→6. 판정 변화 2건(예외 붙은 '전공 무관', 자격 구역 안 응모 분야). 역할이 바뀐 문구 전부 원문 대조: 실제 필수가 우대로 간 사례 0건
- 반영(2026-11-26): PR #169 병합(5650146), 서버 `gwittim-api-00018-wnc`, 시연용 APK `0.10.9+13`(`data/local/apk/gwittim-0.10.9-demo-5650146.apk`), 배치 폴더 5650146, 09:00 정기 배치 + 범위 밖 명지 게시분 97건 일회성 재분석으로 게시분 전부 `rule-0.12`. 기록은 deploy-runbook §9
- 남은 것: 실기기 확인

## 지원 대상 문구 추출 보강 (2026-11-26, D-057, #171, `feat/student-target-extraction`)

- 구현(로컬): 대상 문맥의 대학생·재학 중·일반인 읽기(`backend/analysis/target.py`), `unconfirmed_values`·`value_unconfirmed`, 판정기·LLM·외부 공고·앱 안내. `rule-0.14`
- 반영(2026-11-26): PR #174 병합(9d123c8), 서버 `gwittim-api-00020-9z5`(main 전체라 #172 공유 API·#173·#170 포함). 되돌릴 곳 `gwittim-api-00019-c5d`. 기록은 deploy-runbook §9
- 남은 것(팀장 지시 후): 앱 APK(휴학·졸업 안내 문구), 배치 폴더 `Gwittim-batch` 6930dde → 그때 main(#174 포함. 11/27 #177 병합으로 main 분석은 `rule-0.15`), 정기 배치 + 범위 밖 게시분 일회성 재분석. 서버가 먼저 나갔으므로 순서 조건(옛 판정기가 `unconfirmed_values`를 모름)은 충족
- 서버 `gwittim-api-00019-c5d`(11/26 20:14)는 main 6930dde(#172·#173) 배포로 확인(11/27, 빌드 소스 대조). deploy-runbook §9
