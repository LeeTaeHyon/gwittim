# 배포·APK 빌드 절차 (반복용)

- 작성: 2026-11-23
- 목적: 남은 3주 동안 기능을 더하면서 **매주 같은 절차로** 서버와 앱을 올린다. 한 번에 몰아서 마무리하지 않는다
- 배포·리소스 생성은 팀장이 요청할 때만(AGENTS.md §2). 이 문서는 명령과 확인 순서를 정리한 것

## 0. 지금 상태 (2026-11-23 확인)

| 항목 | 값 |
|---|---|
| Cloud Run | `gwittim-api` (gwittim-dev, asia-northeast3), 리비전 `gwittim-api-00007-nxm` = main `075a4ff`(11/15) |
| 그 뒤 서버 변경 | 커밋 33개: 맞춤 에이전트(상세 분석·크레딧·리포트 저장·월 비용 상한), DeepSeek 제공자, 학교 선택(`unlisted`)·학교 공지 노출 규칙(rank-0.8), 숭의 사전, 분석 rule-0.9 |
| 환경변수 | `GWITTIM_FIREBASE_PROJECT_ID`, `GWITTIM_INGEST_TOKEN`(일반 환경변수로 들어 있음 → §2에서 Secret Manager로 옮기기 권장) |
| 보안 규칙 | `firestore.rules`는 11/15 이후 바뀐 것 없음 |
| 앱 | 버전 `0.9.0+2`(11/04 체험판), 디버그 키 서명(SHA-1이 Firebase에 등록됨) |
| 정기 배치 | `Gwittim-batch` = main `423faf0`(11/23 갱신, rule-0.10 졸업 예정자 직접 확인, 교외 출처 중복 묶기 D-048 포함) |

## 1. 배포 전 점검 (Claude가 함)

1. main 최신, `git status` 깨끗
2. `uv run pytest -q`, `PYTHONIOENCODING=utf-8 uv run python tools/validate_contracts.py`
3. `apps/mobile`에서 `flutter analyze`, `flutter test`
4. 이번 배포에 들어가는 변경 목록(지난 리비전 커밋 → main)을 한 줄씩 정리해 팀장에게 보임
5. 서버 시작 확인: `backend/api/server.py`는 시작 때 `check_startup()`으로 LLM 제공자를 검사한다. Cloud Run에서 `cli`면 시작을 막고, 제공자를 안 정하면 `fake` → 상세 분석은 "준비 중"으로 답함(합성 리포트를 주지 않음)

## 2. 시크릿 (팀장, 처음 한 번)

- DeepSeek 키를 Secret Manager에 넣는다. **키를 명령줄·대화·저장소에 붙이지 않는다** → 콘솔에서 만드는 것을 권장
  - 콘솔: Secret Manager → 시크릿 만들기 → 이름 `deepseek-api-key` → 값 붙여넣기
  - 서비스 계정 권한: `gwittim-api@gwittim-dev.iam.gserviceaccount.com`에 이 시크릿의 `Secret Manager 보안 비밀 접근자` 역할
- 권장: 수집 토큰도 같은 방식으로 `ingest-token` 시크릿으로 옮기고 일반 환경변수에서 뺀다(지금은 서비스 설정을 볼 수 있는 사람에게 값이 보임)

## 3. 서버 배포 (팀장 요청 시)

두 단계로 나눠 올리는 것을 권장한다. 문제가 생기면 어느 쪽인지 바로 안다.

```
# 3-1. 코드만 (상세 분석은 '준비 중'으로 답함)
gcloud run deploy gwittim-api --source . --project=gwittim-dev --region=asia-northeast3

# 3-2. DeepSeek 켜기 (코드 다시 빌드 없이 설정만 바꿔 새 리비전)
gcloud run services update gwittim-api --project=gwittim-dev --region=asia-northeast3 \
  --update-env-vars=GWITTIM_LLM_PROVIDER=deepseek,GWITTIM_LLM_MONTHLY_CAP_KRW=30000 \
  --update-secrets=DEEPSEEK_API_KEY=deepseek-api-key:latest
```

- 수집 토큰을 시크릿으로 옮겼다면 3-2에 `--update-secrets=GWITTIM_INGEST_TOKEN=ingest-token:latest`를 더하고, 일반 환경변수는 `--remove-env-vars=GWITTIM_INGEST_TOKEN`으로 뺀다(같은 이름을 둘 다 둘 수 없음)
- 기존 설정(최소 0·최대 2 인스턴스, 1 vCPU·512 MiB, 서비스 계정, 공개 호출)은 유지된다

## 4. 배포 후 확인

| 순서 | 확인 | 기대 |
|---|---|---|
| 1 | 토큰 없이 `/v1/recommendations` | 401 |
| 2 | 앱(dev API 빌드)으로 로그인 → 홈 | 추천 표시, 학교 안 고르면 "학교를 고르면 학교 공지도 볼 수 있습니다." |
| 3 | 프로필 학교 선택 | 선택 안 함 / 명지 / 숭의 / 목록에 없는 학교 |
| 4 | 크레딧 페이지 | 잔액 5(첫 가입) |
| 5 | 3-1 직후 상세 분석 | "분석 실패, 크레딧 차감 안 됨"(준비 중) |
| 6 | 3-2 뒤 상세 분석 1건 | 리포트 4칸, 동의 화면(받는 곳 DeepSeek) 먼저, 크레딧 5→4 |
| 7 | 로그 `gcloud run services logs read gwittim-api --project=gwittim-dev --region=asia-northeast3 --limit=50` | `llm requested_at=… provider=deepseek … cost_krw=…`, 오류 없음, 프롬프트 원문 없음 |
| 8 | Firestore `ops/llm_spend_2026-11` | 비용이 쌓임 |

## 5. 되돌리기

```
gcloud run services update-traffic gwittim-api --project=gwittim-dev --region=asia-northeast3 --to-revisions=<이전 리비전>=100
```

- 지금 되돌릴 곳(2026-12-11 00037 배포 기준): `gwittim-api-00036-l2c`(설정 같음). Artifact Registry는 최근 이미지 2개만 남기므로 그보다 오래된 리비전은 되돌릴 수 없다

## 6. APK 빌드 (Claude가 함, 배포는 팀장이 공유)

1. 버전: `apps/mobile/pubspec.yaml`의 `version`
   - 개발 빌드: `0.10.x+N`(주마다 x 올림, N은 항상 올림)
   - 2차 제출 빌드: `1.0.0+N`
2. 빌드(dev API)
   ```
   cd apps/mobile
   flutter build apk --release --dart-define=GWITTIM_API_BASE=https://gwittim-api-630835219636.asia-northeast3.run.app
   ```
   - `android/app/google-services.json`이 있어야 함(git 제외, 작업 폴더에는 메인 폴더에서 복사)
   - 서명은 이 PC의 디버그 키(Firebase에 SHA-1 등록됨). 다른 PC에서 빌드하면 Google 로그인이 안 됨
   - 시연용 빌드: `--dart-define=GWITTIM_DEMO=true`를 더하면 크레딧 페이지에 '시연용 크레딧 채우기'가 생긴다. 서버도 `GWITTIM_DEMO_CREDITS=1`이어야 동작(아니면 '이 서버는 시연용 채우기를 켜지 않았습니다.'). 서버 설정은 시연 기간에만 켜고 끝나면 끈다. 켜 두어도 월 비용 상한은 그대로
3. 결과 `build/app/outputs/flutter-apk/app-release.apk` → `data/local/apk/gwittim-<main 커밋 7자리>.apk`로 복사, SHA-256 기록
4. 설치 확인: `adb install -r --user 0 <apk>` → §4의 2~6번을 실기기에서
5. 서버보다 앱이 먼저 나가면 새 화면이 옛 서버와 안 맞는다. **서버 배포 → APK 빌드** 순서

## 7. 정기 배치

- 수집기·분석 코드가 바뀐 PR을 병합하면 `Gwittim-batch`를 main으로 맞춘다(`git fetch` → `git checkout --detach origin/main` → `uv sync --frozen`)
- 다음 배치의 완료 알림과 `data/local/batch.log`로 확인
- 게스트 30일 정리(D-054, 예약 없음): 팀장 PC에서 `gcloud auth application-default login` 뒤 `uv run python -m tools.cleanup_guests`(건조 실행, 대상 수만) → 확인 후 `--apply`. 출력은 건수·실패 수만

### 교외 포스터 끄기 (D-069)

- `backend/sources.py`에서 그 출처의 `poster=True`를 `False`로 바꾸고 배포·배치 반영(새로 수집되는 공고부터 포스터 주소를 넣지 않음)
- 이미 게시된 공고의 포스터는 `uv run python -m backend.collectors.common.backfill_posters --in data/local/notices.json --clear-disabled --firestore-project <프로젝트>`(요청 없이 꺼진 출처의 `poster_url`만 지움, 팀장 지시 뒤). 로컬 사본만 고치려면 `--out <새 파일>`
- 기존 공고에 포스터를 채울 때도 같은 명령(`--clear-disabled` 없이, 시험은 `--out <새 파일> --limit 2`). 꺼진 출처는 건너뜀
- **정기 배치 자료와 함께 맞춰야 한다**(11/30: Firestore만 고쳤더니 18시 배치가 다시 게시하면서 포스터를 지움). 배치가 돌지 않는 시간에 배치 폴더에서 `uv run python -m backend.collectors.common.backfill_posters --in <data/local>/notices.json --in-place --store-dir <data/local>/pipeline --state-path <data/local>/external_site_stops.json --firestore-project gwittim-dev`(원문 기록 `source_fields.poster_url`·notices.json·게시본을 같이 고침, notices.json은 `.bak`으로 먼저 복사)

## 8. 비용 확인

- DeepSeek: 선불 잔액(플랫폼 화면), 서버 월 상한 1,400원(약 1달러, `GWITTIM_LLM_MONTHLY_CAP_KRW`, 2026-11-24 잔액 2달러라 3만 원에서 낮춤)
- GCP: 예산 알림 월 1,000원(알림일 뿐 상한 아님). Cloud Build·Artifact Registry 사용량은 배포 횟수만큼 늘어남

## 9. 배포 기록

| 날짜 | 리비전 | main | 바뀐 것 | 확인 |
|---|---|---|---|---|
| 2026-11-15 | gwittim-api-00007-nxm | 075a4ff | 수집 토큰 경로 | 401·토큰 확인 |
| 2026-11-23 | gwittim-api-00008-gcr | 4e906ce | §3-1 코드만(에이전트·크레딧·학교 규칙 rank-0.8·숭의 사전·rule-0.9). LLM 제공자 미설정 → 상세 분석 '준비 중'. 수집 토큰은 일반 환경변수 그대로 | 토큰 없이 recommendations·credits·profile·analysis·ingest 401, /docs 404, 시작 로그 정상, ERROR 0 |
| 2026-11-23 | gwittim-api-00009-fls | 4e906ce | §3-2 DeepSeek 켬: `GWITTIM_LLM_PROVIDER=deepseek`, 월 상한 30000, `DEEPSEEK_API_KEY`=시크릿 `deepseek-api-key:latest` | 새 리비전 정상 시작(시크릿 읽기 포함), 토큰 없이 401. 상세 분석 실호출은 APK 0.10.0으로 확인 예정 |
| 2026-11-23 | gwittim-api-00010-gw4 | f41eaf3 | 리포트 짧은 줄·꼬리표 지시문과 긴 문단 나누기(#140), 지침 harness 파일·저장본 키/로그에 지침 버전(#141), 서버 INFO 로그 설정 | 토큰 없이 401, 시작 로그 정상, ERROR 0. 환경변수·시크릿 유지 |
| 2026-11-23 | gwittim-api-00011-jbk | a5a5380 | 첫 카드 '나와 이 공고' 지침·판정 낱말 미충족(#142), 졸업 예정자 직접 확인 rule-0.10(#143, 서버 동작 영향 없음·배치에서 반영), 역량 원문 근거·마감 지남 할 일 후처리(#144), 지침 `detail-2026-11-23.5`. 배포 전 pytest 592·계약 검사·flutter analyze/test 276 통과. APK `0.10.2+5`(`data/local/apk/gwittim-0.10.2-a5a5380.apk`, SHA-256 `332cc309…99b0`, 서명 0.10.1과 같음) | 토큰 없이 recommendations·credits·profile·analysis 401, 시작 로그 정상, 새 리비전 ERROR 0. 환경변수·시크릿 유지. 실기기 설치·상세 분석은 미확인(폰 미연결) |
| 2026-11-23 | gwittim-api-00012-kls | d02e544 | 외부 공고 찾기 서버 `POST /v1/external-search`(DeepSeek 웹 검색·출처 검증, '출처 확인 안 됨' 표시, 크레딧 2개, #145, D-047)와 앱 화면(#146). 배포 전 pytest 611·계약 검사·flutter analyze/test 295 통과. APK `0.10.3+6`(`data/local/apk/gwittim-0.10.3-d02e544.apk`, SHA-256 `b35f9dca…14f7`, 서명 같음) | 토큰 없이 recommendations·credits·profile·analysis·external-search 401, 새 리비전 ERROR 0, 환경변수·시크릿 유지. 실기기 설치·외부 공고 찾기 실사용 미확인(폰 미연결) |
| 2026-11-23 | gwittim-api-00013-fft | 302d582 | 외부 공고 찾기 원문 읽고 자격 판정(2단계 호출 deepseek_read_url → evaluate, 미충족 제외), 고르는 칩 글자 폭, 외부 찾기 분류 9개(#147). 배포 전 pytest 620·계약 검사·flutter analyze/test 296 통과. APK `0.10.4+7`(`data/local/apk/gwittim-0.10.4-302d582.apk`, SHA-256 `51bee833…9c6f`, 서명 같음) | 토큰 없이 recommendations·credits·analysis·external-search 401, 새 리비전 ERROR 0, 환경변수·시크릿 유지 |
| 2026-11-23 | gwittim-api-00014-shg | 423faf0 | 외부 공고 찾기 지침 `external-2026-11-23.5`: 지금 접수 중인 공고 위주, 후보 8개까지(#148). #149(교외 중복 묶기)는 배치 코드라 서버 동작 변화 없음. 앱 변경 없음(APK 0.10.4 그대로). 배포 전 pytest 623·계약 검사 통과 | 토큰 없이 recommendations·credits·analysis·external-search 401, 새 리비전 ERROR 0, 환경변수·시크릿 유지 |
| 2026-11-24 | gwittim-api-00015-9zv | 290d3a1 | 신청 완료까지 챙기기(#157, 앱만), 리포트 내 지원 카드 진행 단계·교외 공고 '원문' 문구·시연용 크레딧 채우기 `POST /v1/credits/demo-refill`(#159, 계약 credits 내역 `demo` 추가). 배포 전 pytest 626·계약 검사·flutter analyze/test 446 통과. `gcloud run deploy --source`는 빌드 성공 뒤 `NOT_FOUND`로 끊겨 빌드 이미지(digest `1e2b6495…7f1`)를 `--image`로 배포. 앱 `0.10.5+8`(`data/local/apk/gwittim-0.10.5-3310e44.apk`, SHA-256 `5773bd47…189f`, 서명 같음, 폰 설치·실행 확인) | 토큰 없이 recommendations·credits·demo-refill·analysis·external-search 401, 시작 로그 정상, ERROR 0. 환경변수·시크릿 유지 |
| 2026-11-24 | gwittim-api-00016-5sp | 290d3a1 | 설정만: `GWITTIM_DEMO_CREDITS=1`(시연용 채우기 켬), `GWITTIM_LLM_MONTHLY_CAP_KRW=1400`(3만 원에서 낮춤, 배포 전 11월 누적 9.06원 확인). 시연용 APK `0.10.6+9`(`--dart-define=GWITTIM_DEMO=true`, `data/local/apk/gwittim-0.10.6-demo-290d3a1.apk`, SHA-256 `5df13ab6…39ef`, 서명 같음) | 설정 값 확인. 폰(0.10.6)에서 채우기 0→5, 상세 분석 1건 성공(5→4, DeepSeek 2.48초·0.77원, 11월 누적 9.83원). 시연이 끝나면 `GWITTIM_DEMO_CREDITS=0` |
| 2026-11-25 | gwittim-api-00017-p8j | 175019e | 게스트 로그인(#163, D-054): 익명 토큰을 게스트로 판별, 게스트 크레딧 3개·매일 충전 없음, 계약 credits `signup` 금액 5 또는 3. 같이 들어간 것: 명지 상세 포스터 `poster_url`(#161), 자체 모델 코드(#104, 서버 이미지엔 `extract` 묶음 미설치·배치 반영은 되돌린 상태). 배포 전 pytest 675·계약 검사 통과, 앱 analyze 0·test 459(같은 트리인 PR 브랜치에서). Firebase 익명 로그인은 팀장이 콘솔에서 켬. 시연용 APK `0.10.8+12`(`--dart-define=GWITTIM_DEMO=true`, `data/local/apk/gwittim-0.10.8-demo-guest-dad0e36.apk`, SHA-256 `f5972157…d723`) | 토큰 없이 recommendations·credits·profile·analysis·external-search·demo-refill 401, 로그 ERROR 0, 환경변수·시크릿 유지(상한 1,400원, 시연 채우기 켬). 에뮬레이터(0.10.8+12)에서 실서버 게스트 로그인 → 크레딧 3/5·게스트 문구·규칙 '처음 3개' → 게스트 끝내기(시험 계정 삭제). 상세 분석은 비용 때문에 안 함, 폰 미연결 |
| 2026-11-26 | gwittim-api-00018-wnc | 5650146 | 필수 자격·우대 사항 구분(#169, D-056): 우대·항목 제한 없음은 판정·완전성에서 제외, 앱 체크리스트·일반 안내 문장. 분석 `rule-0.12`(배치 쪽). 배포 전 pytest 715·계약 검사·flutter analyze/test 536 통과. 시연용 APK `0.10.9+13`(`--dart-define=GWITTIM_DEMO=true`, `data/local/apk/gwittim-0.10.9-demo-5650146.apk`, SHA-256 `a9d116fd…70a7`, 서명 0.10.8과 같음). 배치 폴더 `Gwittim-batch` → 5650146, 09:00 정기 배치(명지 게시판 114·숭의 37·위비티 55·콘테스트코리아 50건 재분석, 알림톡 308건 처리) 뒤 범위 밖 명지 게시분 97건 일회성 재분석·게시(10:38, 실패 0). 생성 07:40 | 토큰 없이 recommendations·credits·profile·analysis·external-search·demo-refill 401, 환경변수·시크릿 유지(상한 1,400원, 시연 채우기 켬), ERROR 0. 에뮬레이터(0.10.9+13)에서 게스트로 홈·리포트·새 일반 안내 문장 확인. 실기기 미확인 |
| 2026-11-26 | gwittim-api-00019-c5d | 6930dde | 카카오톡 공고 수동 전달 API `POST/GET /v1/shared-notices`·`DELETE /v1/shared-notices/{id}`(#172, D-058). 함께 들어간 것: 교외 출처 확대(#173, D-059, 배치 쪽). 설정 변경 없음. 생성 20:14, 이미지 digest `87b8161e…d7ae3`. 배포 당시 기록이 없어 11/27에 확인: Cloud Build `cc8de122`의 업로드 소스 590개 파일이 main 6930dde와 모두 같음(줄바꿈만 다름). 배포 전 점검 결과는 남아 있지 않음 | 11/27 확인: 환경변수·시크릿·자원(1 vCPU·512 MiB, 최대 2)·서비스 계정이 00018과 같음, 이 리비전 동안 ERROR 0. 배포 직후 확인 기록은 없음 |
| 2026-11-26 | gwittim-api-00020-9z5 | 9d123c8 | 지원 대상 문구 추출 보강(#174, D-057): `unconfirmed_values`·`value_unconfirmed` 판정기, SPEC 0.25. 함께 들어간 것: 카카오 공유 API `POST/GET /v1/shared-notices`·`DELETE /v1/shared-notices/{id}`(#172, D-058), 교외 출처 확대(#173, D-059, 배치 쪽), 항목 제한 없음 보정(#170, 배치 쪽). 분석 `rule-0.14`는 배치 폴더 갱신 전이라 아직 운영 미반영. 배포 전 점검은 병합 직전 브랜치(08d6203, 9d123c8과 트리 같음)에서 pytest 825·계약 검사·flutter analyze 0·test 566 통과. 앱 빌드 없음. 생성 23:08, 이미지 digest `44a9da1e…b85c2` | 토큰 없이 recommendations·credits·profile·shared-notices(GET·POST)·analysis·external-search·demo-refill 401, 환경변수·시크릿 유지(DeepSeek, 상한 1,400원, 시연 채우기 켬), 새 리비전 ERROR 0. 배치 폴더는 6930dde(rule-0.12) 그대로 |
| 2026-11-27 | gwittim-api-00021-4mb | 715aad1 | 넘긴 공고 후속(#177, D-060): 계좌번호·예금주 가리기, 같은 글 다시 넘기면 기존 항목 반환, 학생회·학회 소개 줄을 학과 조건에서 제외(분석 `rule-0.15`), 앱 일정 행사일 표시, `shared_preferences_android` 2.5.5. 그 사이 병합된 #170·#174(rule-0.13·0.14, 서버 00020으로 먼저 반영)도 포함. 배포 전 pytest 832·계약 검사 통과. APK `0.10.11+15`(`--dart-define=GWITTIM_DEMO=true`, `data/local/apk/gwittim-0.10.11-demo-04dda3d.apk`, SHA-256 `c530cfb3…a2c1`, `flutter clean` 뒤 빌드) | 토큰 없이 recommendations·credits·profile·shared-notices(GET·POST) 401, 새 리비전 ERROR 0, 환경변수 6개 유지. 에뮬레이터에서 0.10.11 기기 저장값 읽기(동의 화면)·저장 후 재시작 유지(하루 첫 브리핑) 확인. 폰은 설치만(잠김), 넘기기 재확인 전. `Gwittim-batch` 6930dde → 715aad1(pytest 832 통과), 첫 실행 11/27 09:00 확인 필요 |
| 2026-11-28 | gwittim-api-00022-xvd | 1563010 | 리포트 문장 다듬기(#178): 상세 분석 지침 `detail-2026-11-27.2`(합쇼체 유지, 경험·우대 조건 잇기 줄, 서버 근거 대조 `ground_fit_links`). 지침 버전이 바뀌어 저장된 리포트는 다음 요청 때 새로 만듦. 카톡 캡처 고르기(#180, D-062)는 앱 쪽. 배포 전 pytest 836 통과 | 토큰 없이 401, 환경변수·시크릿 유지, ERROR 0 |
| 2026-11-28 | gwittim-api-00023-ngj | 434425a | 상세 분석 지침 `detail-2026-11-28.2`(#181): 권유 문장은 할 일 칸에서만 한 번, '맞음'은 공고의 구체적 과업·조건과 학생 경험이 직접 이어질 때만. 배포 뒤 DeepSeek 확인 3건(`data/local/harness_check/20261128_070632.md`): 품질 오류 0, 형식 지적 5(전부 이전부터 있던 종류) | 토큰 없이 401, 환경변수·시크릿 유지, 시작 로그 정상 |
| 2026-11-29 | gwittim-api-00024-bvx | 91f1fd0 | 교외 '응모대상 제한 없음' 공고는 읽지 못한 포스터 이미지가 있어도 충족(#189, D-065): 분석 `rule-0.16`, 계약 `eligibility.image_unread`(선택), 앱 '이미지 미확인' 안내 줄. 그 사이 병합된 #182(교외 수집·분석 대기열 분리, D-063, 배치 쪽)·#185(태블릿 최대 너비, 앱)·#186(공유 진입 정리, 앱)·#187(문서) 포함. 배포 전 pytest 868·계약 검사·flutter analyze/test 622 통과. 배치 폴더 `Gwittim-batch` → 91f1fd0. 정기 배치는 분석 버전이 바뀌어도 기존 교외 공고를 다시 분석하지 않으므로, 대상 40건(제한 없음인데 완전하지 않은 게시 공고 44건 중 마감 4건 제외)을 분석 대기열에 넣고 `analyze_queue` 1회(Gemma, 260초, 실패 0): 39건 충족, 1건(단종문화제 슬로건)은 Gemma가 대상 나열 줄을 미해석 조건으로 더해 확인 필요 유지, 대상 밖 판정 변화 0. 작업 전 백업 `data/local/backup_image_unread_1129`. 시연용 APK `0.10.24+28`(`--dart-define=GWITTIM_DEMO=true`, `data/local/apk/gwittim-0.10.24-demo-91f1fd0.apk`, SHA-256 `3c26400f…6d2b`) 폰(S25 Ultra)·태블릿 설치 | 토큰 없이 recommendations·credits·profile 401, 환경변수·시크릿 유지, 시작 로그 정상. 폰에서 AutoRAG 해커톤(위비티) '조건 충족'·'누구나 지원 가능'·'이미지 미확인' 안내 확인(사진 `data/local/image_unread_check/`) |
| 2026-11-30 | gwittim-api-00025-4rn | ea88c27 | 14:24 생성. 교외 공고 포스터 주소 수집(#196, D-069): 계약 `notice.poster_url` 허용 호스트 확대, 출처별 스위치 `SourceConfig.poster`. 그 사이 병합된 상세 분석 지침 `.28.3`(#184, 서버 쪽)·교외 중복 묶기 보강(#193)·움직임 다듬기(#194, 앱)·앱 버전 표시(#188, 앱)·문서(#190·#191·#192) 포함. 배포 전 pytest 900·계약 검사 통과(병합 직전 #196 브랜치에서 실행, 배포한 main과 서버 코드 같음). 배치 폴더 `Gwittim-batch` → ea88c27. 배포 뒤 포스터 채우기: notices.json의 교외 공고 487건 확인, 468건에서 포스터 찾음, Firestore 게시본 301건 갱신(실패 0, 게시본이 없는 167건은 건너뜀, 그중 166건은 중복으로 내려간 공고). 그날 18:00 배치가 일부 포스터를 지워 #199로 고치고 다시 채움(00026 줄). 되돌릴 곳 `gwittim-api-00024-bvx` | 토큰 없이 401, 환경변수·시크릿 유지, ERROR 0 |
| 2026-11-30 | gwittim-api-00026-twn | a100088 | 20:52 생성. 카톡 캡처 인식 정리·넘긴 공고의 안내 글 구분·혜택 표시(#198, D-068): 응답 `notice_kind`·`benefits`(선택), 캡처 입력의 주소는 링크로 쓰지 않음. 그 사이 병합된 홈 개편(#195 문서·#197 앱, D-067), 포스터 다시 채우기 보강(#199, 배치 쪽: 원문 기록·notices.json·게시본을 함께 고침), iOS 시연 빌드 명세(#200, 문서) 포함. #199 병합 뒤 배포 전에 포스터 다시 채우기(19:43, 교외 공고 548건 확인·528건에서 포스터 찾음, 게시본 303건·원문 기록 478건 갱신, 실패 0). 배포 전 pytest 946·계약 검사 통과(#198 브랜치에 main을 합친 상태에서 실행, 이후 병합된 #200은 문서만이라 서버 코드 같음). 배치 폴더 `Gwittim-batch` → a100088. 최종 APK `0.10.34`(`data/local/apk/gwittim-0.10.34-a100088.apk`, SHA-256 `e3568284…80b3`, flutter analyze 0·test 738) 폰 설치. 되돌릴 곳 `gwittim-api-00025-4rn` | 토큰 없이 shared-notices·recommendations·credits 401, 환경변수·시크릿 유지, ERROR 0. 폰(0.10.34)에서 공고 탭 포스터 썸네일 복구, 저장함 넘긴 공고의 '안내 글' 표시 확인 |
| 2026-11-30 | gwittim-api-00027-6bt | 3965cc6 | 23:31 생성. 상세 분석 '나와 이 공고'에서 지원 자격 조건 줄 빼기(#204, 지침 `detail-2026-11-30.1`, 저장된 리포트는 다음 요청 때 새로 만듦). 외부 공고 찾기 다듬기(#205, D-070): 머리 문구 통일, 응모 대상 글머리 기호 떼기, 본문의 다른 마감 날짜 문장 빼기, 졸업 예정자 대상 확인 필요는 뒤로 정렬, 넘긴 글에 적힌 웹 주소를 원문 링크(`apply_url`)로(캡처 입력 제외). 그 사이 병합된 #201(표지 저장 버튼, 앱)·#202(교외 중복 '[마감임박]' 머리말 무시, 배치 쪽) 포함. 배포 전 pytest 956·계약 검사·flutter analyze/test 747 통과. 되돌릴 곳 `gwittim-api-00026-twn` | 토큰 없이 recommendations·credits·shared-notices(GET·POST)·external-search 401, 환경변수·시크릿 유지, 시작 로그 정상, ERROR 0 |
| 2026-12-01 | gwittim-api-00028-vc7 | ece43f0 | 08:49 생성. 범위가 정해지지 않은 학과 제한('관련 학과'·'IT 계열 전공')은 직접 확인(#207, D-071): 분석 `rule-0.17`, 넘긴 공고와 배치 모두. 그 사이 병합된 앱 변경 #203(달력·저장함·상세 분석 여백·원문 버튼)·#179(할 일 체크·기기 마감 알림, D-061)·#206(외부 찾기 저장 글에서 AI 이유 문장 빼기) 포함. 배포 전 pytest 967·계약 검사·flutter analyze/test 782 통과. 배치 폴더 `Gwittim-batch` → ece43f0(08:50, 배치 폴더 pytest 967 통과). 12/1 09:00 배치: 학교 게시판 180건 `rule-0.17`로 다시 분석(명지 115·숭의 65, 숭의 1건은 규칙 분석만)·167건 게시(명지 115·숭의 52), 교외 분석 대기열 48건 분석, 링커리어 '[마감임박]' 재게시 1건 내려감. 09:34 PC 재부팅으로 알림톡 단계가 중단돼 알림톡 게시본은 `rule-0.16` 그대로(데이터 파일 정상, 다음 배치에서 재분석). 시연용 APK `0.10.42+47`(`data/local/apk/gwittim-0.10.42-demo-e23c581.apk`, SHA-256 `4107bffa…c2eb`)·`0.10.43+48`(`data/local/apk/gwittim-0.10.43-demo-f293919.apk`, SHA-256 `bbbef87f…344c`) 폰 설치. 되돌릴 곳 `gwittim-api-00027-6bt` | 토큰 없이 5곳 401, 환경변수 6개·시크릿 유지, 시작 로그 정상, ERROR 0. 폰(0.10.43)에서 외부 찾기 결과 2건 저장: K-water는 찾기·저장함 모두 확인 필요로 같음, '비 마이 에이전트'는 찾기 충족·저장함 확인 필요로 어긋남(나이 제한 '만 19세 이상', #208로 고침) |
| 2026-12-01 | gwittim-api-00029-mwm | c5fd78b | 11:56 생성. 외부 공고 찾기 판정에서 나이 제한('만 29세 이하')과 한정어가 붙은 '누구나'('만 19세 이상이면 … 누구나')는 확인 필요(#208, 분석 규칙 D-057과 같은 기준). 원문 읽기가 '누구나'로 답해도 같음. 서버 전용 변경이라 배치 폴더·APK는 그대로. 배포 전 pytest 973·계약 검사 통과, flutter는 앱 변경이 없어 미실행. 되돌릴 곳 `gwittim-api-00028-vc7` | 토큰 없이 5곳 401, 환경변수 6개·시크릿 유지, 시작 로그 정상, ERROR 0. 폰에서 외부 찾기 1회(시연용 크레딧 채우기 뒤 2개 사용): '비 마이 에이전트' 공모전 충족 → 확인 필요, 충족 공고 뒤로 정렬 |
| 2026-12-01 | gwittim-api-00030-pxs | 38fd173 | 20:24 생성. 공고 1건 지원 조건 판정 `GET /v1/notices/{id}/eligibility`(#215, D-073), 계약 `notice_eligibility_response`. 그 사이 병합된 #209(문서)·#210·#211(iOS 앱)·#212(앱 준비 알림)도 들어갔지만 서버 코드 변경은 #215뿐. 배포 전 38fd173 깨끗한 작업 트리에서 pytest 979·계약 검사 통과, flutter analyze 0·test 823(같은 트리인 PR 브랜치 cdecdec). 이미지 digest `8fc9ddf4…4205d`. 앱 빌드 없음(새 판정을 쓰는 APK는 다음 빌드부터). 같은 날 밤 A–D 통합 APK `0.10.45+50`(`data/local/apk/gwittim-0.10.45-ff612b6.apk`, SHA-256 `0eb92e1a…02cf`, `feat/saved-order` ff612b6) 빌드, 전용 에뮬레이터에서 확인(폰 미설치). 되돌릴 곳 `gwittim-api-00029-mwm` | 토큰 없이 recommendations·credits·profile·shared-notices·external-search·공고 상세·판정 경로 401, 환경변수 6개(값·시크릿 연결 이전과 같음)·자원·서비스 계정 유지, 시작 로그 정상, ERROR 0. 개발용 익명 게스트(프로필 없음)로 위비티 'HJC 헬멧 그래픽 디자인 공모전 2026'(`n_020106404761a7f5d29b`) 확인: 상세·판정 모두 200, `notice_version` 1 = 1, 새 스키마 통과, `needs_check` + `enrollment_status` unknown·`profile_missing`, 추천 목록의 같은 공고 판정과 같음. 확인 뒤 게스트 서버 정보·익명 계정 삭제 |
| 2026-12-02 | gwittim-api-00031-6tm | 63c9227 | 03:04 생성. 마감이 지난 공고를 서버가 읽을 때 닫음(#218, D-074): 저장 상태 `open`·`unknown`이고 KST 오늘 기준으로 끝났으면 돌려주는 사본만 `closed`, 캐시 바깥이라 자정이 지나면 바로 바뀜. 배치도 이번에 다시 만들지 않은 공고(목록에서 밀려난 학교 공고, 분석 버전이 다른 교외 공고, 다시 안 나온 알림톡)를 분석·원문 요청 없이 날짜만 따져 닫음. 그 사이 병합된 #214·#216·#217은 앱 변경이라 서버 코드 변경은 #218뿐. 배포 전 63c9227 깨끗한 작업 트리에서 pytest 1016(에뮬레이터 필요 3건 건너뜀)·계약 검사 통과, flutter는 앱 변경이 없어 미실행. 이미지 digest `9abf861b…ca67`. 배치 폴더 `Gwittim-batch` ece43f0 → 63c9227(03:1x, `uv sync --frozen`, 배치 폴더 pytest는 첫 실행에서 테스트 임시 폴더 `%TEMP%\pytest-of-dlxog` 접근 거부(PermissionError)로 44개 오류가 나 `--basetemp`로 임시 폴더를 바꿔 다시 실행해 1016 통과(3건 건너뜀)·계약 검사 통과, 첫 적용 12/2 09:00 배치). 앱 빌드 없음. 되돌릴 곳 `gwittim-api-00030-pxs` | 토큰 없이 recommendations·credits·profile·shared-notices·공고 상세·판정·external-search 401, `/docs` 404, 환경변수 6개(값·시크릿 연결까지 00030과 같음)·자원·서비스 계정 유지, 시작 로그 정상, ERROR 0. 실서버 읽기(쓰기 없음, 12/2 KST): 게시 756건 중 마감이 지난 `open`·`unknown` 저장값 49건(10개 출처), 서버 읽기 보정을 거치면 0건. 저장값이 출처별 0건인지는 09:00 배치 뒤 확인 |
| 2026-12-03 | gwittim-api-00032-9wl | 2541512 | 09:41 생성. 1건 판정 응답에 추천 이유 코드 `reason_codes` 선택 필드(#228, D-080, 계약 `notice_eligibility_response`), 이유 코드 계산 `reason_codes_for`로 분리(추천 목록 응답은 그대로). 분석 rule-0.18(#220, D-075, 선별 재처리 도구 `reprocess_keys` 포함)·rule-0.19(#223, D-078)·rule-0.20(#225, D-079)이 서버 쪽 분석(넘긴 글·외부 찾기)에도 들어감. 그 사이 병합된 #219·#222·#226·#227은 앱 변경. 배포 전 2541512 깨끗한 작업 트리에서 pytest 1159(에뮬레이터 필요 4건 건너뜀)·계약 검사 통과, flutter analyze 0·test 1013(실서버 2건 건너뜀). 이미지 digest `9c7b6132…7c10`. 배치 폴더 `Gwittim-batch`는 0afd24a 그대로(rule-0.20 반영 전). 앱 빌드 없음(추천 이유를 쓰는 APK는 다음 빌드부터). 되돌릴 곳 `gwittim-api-00031-6tm` | 토큰 없이 recommendations·공고 상세·판정·saved·profile·credits 401, 환경변수 6개(값·시크릿 연결까지 00031과 같음, 해시 비교)·자원·서비스 계정·공개 호출 유지, 시작 로그 정상, ERROR 0. 개발용 익명 게스트로 확인(10/10): 프로필 없음 → 판정 `reason_codes`가 `eligibility_*`만이고 목록과 같음, 전자공학과 프로필 저장 뒤 개인 이유가 있는 공고 3건에서 판정 `reason_codes`·`notice_version`·`eligibility_status`가 목록과 같고 스키마 통과. 확인 뒤 게스트 서버 정보·익명 계정 삭제 |
| 2026-12-03 | 서버 배포 없음 | 3303e21 | 10:2x. 명지 채용공지 공통 안내 그림('[필독 공지사항] 접수 전 유의사항')을 포스터로 쓰지 않음(#231, D-081, SPEC 0.31): 수집기가 확인된 공통 그림(크기·SHA-256 목록 `backend/collectors/mjc_www/common_images.py`)을 건너뛰고 다음 편집기 그림을 포스터로 씀, 판별 실패면 숨기지 않음. 배치 폴더 `Gwittim-batch` f92115d → 3303e21(예약 작업 대기 상태 확인 뒤, `uv sync --frozen`, 배치 폴더 pytest collectors·tests·analysis 724 통과·4 건너뜀). 이어서 기존 게시 공고 10건(채용공지 [추천채용], 11/16~12/2 게시)의 포스터를 둘째 그림(공고별 'JOB-Cafe 추천채용' 표)으로 바꿈: `python -m backend.collectors.mjc_www.common_images_preview data/local/notices.json`(검사 42·공통 그림 10·실패 0) 결과 10건만, 배치 폴더 코드로 원문 기록 `source_fields.poster_url`·notices.json·Firestore `gwittim-dev` 게시본을 함께 고침(쓰기 직전 미리보기를 다시 돌려 같을 때만, 게시본은 상태·원문 주소·갱신 시각이 같을 때만). 작업 전 백업 `data/local/common_guide_image_1203/backup_1203/`(notices.json·records.json). 앱 빌드 없음. 되돌리기: 배치 폴더 `git checkout --detach f92115d`, 로컬 두 파일은 백업 복사 | notices.json·records.json에서 바뀐 곳은 10건의 `poster_url`뿐, Firestore 10/10 새 주소 일치, `notice_version` 그대로. 18시 배치(rule-0.20 재분석) 뒤 유지 확인 전 |
| 2026-12-05 | gwittim-api-00033-kn2 | 4a94f86 | 12:17 생성(12/6 기록 보충). 미성년 전용 공고 제외·나이 안내(#243). 기준 커밋: 12/11에 Cloud Build 업로드 소스를 내려받아 backend·contracts가 main 4a94f86(#243 병합, 12/5 02:42)과 같음을 확인 | 배포 당시 확인 기록 없음. 12/11 확인: 환경변수 6개(값·시크릿 연결까지 해시 비교)가 00032·00034와 같음, 이 리비전 동안 ERROR 0 |
| 2026-12-06 | gwittim-api-00034-vnb | c8a0a1b | 18:50 생성. 넘긴 공고 응답에 가린 본문 `text` 선택 필드(#249, D-091, 계약 `shared_notice_response`, SPEC 0.34), 앱 결과 화면 '넘긴 글' 칸·본문 고치기. 00033 뒤 서버 쪽 변경은 #249뿐. 배포 전 pytest 1230·계약 검사·flutter analyze 0·test 1148 통과(배포용 worktree, git status 깨끗). §3-1 코드만, 환경변수 6개 유지 | 토큰 없이 recommendations·shared-notices(GET·POST)·credits·profile 401, 최근 로그 ERROR 0. 폰(0.10.56+61, `data/local/apk/gwittim-0.10.56-demo-shared-body-edit-wip.apk`, #249 병합 전 같은 트리)에서 저장함 넘긴 공고(캡처 글) 결과 화면 첫 화면에 '넘긴 글' 칸·'본문 고치기'·'전체 보기'·오탈자 안내 확인, 고치기 모드('넘긴 글 고치기'·'고쳐서 다시 분석') 열고 보내지 않고 닫음. 사진 `data/local/shared_body_1206/`. 12/11 확인: 업로드 소스의 backend·contracts가 c8a0a1b와 같음 |
| 2026-12-11 | gwittim-api-00035-4db | c6f101d | 11:30 생성. 교외 출처끼리 같은 공고 판정 보강·추천 목록에 하나만(#254, D-096, rank-0.9): 마감이 같으면 괄호 안 글자를 살린 제목·연도/'제N차'를 뺀 제목으로도 비교, `recommend`가 같은 교외 공고는 정렬 순서로 앞선 하나만 남김(공고 탭 검색 포함). 지난 배포(00034, c8a0a1b) 뒤 서버 코드 변경은 #254뿐. 배포 전 c6f101d 깨끗한 작업 트리에서 pytest 1233(4 건너뜀)·계약 검사 통과, 앱 변경 없음. 배치 폴더 `Gwittim-batch`는 그대로(갱신하면 다음 배치부터 공개본의 뒤쪽 출처 공고를 내림, 팀장 결정 대기). 되돌릴 곳 `gwittim-api-00034-vnb` | 토큰 없이 recommendations·profile·saved·공고 상세 401, 환경변수 6개 00034와 같음(12/11 값·시크릿 연결까지 해시 비교, 업로드 소스 backend·contracts = c6f101d 확인), 새 리비전 ERROR 0. 로그인 상태 추천 목록은 미확인(배포 전 12/11 Firestore 공개본 사본으로 세 프로필 상위 10·50 중복 0 확인) |
| 2026-12-11 | gwittim-api-00036-l2c | 37fec8c | 14:35 생성. 학교 밖 찾기 저장을 넘긴 공고와 구분(#256, D-095, SPEC 0.36): 넘긴 공고 입력 방법 `web_search`(카톡 넘기기 동의 받지 않음, 웹 주소 필수, 개인 알림 거르기 건너뜀, 원문 주소는 가리지 않음, 학습 미사용), 계약 `shared_notice_request`·`shared_notice_response`. 바로 앞 00035(12/11 11:3x, #254 D-096)의 업로드 소스는 backend·contracts가 main c6f101d와 같음을 확인했고, 그 뒤 병합된 #255(부스 시연 프로필)는 앱만이라 서버 코드 변경은 #256뿐. 배포 전 37fec8c와 트리가 같은 PR 브랜치(9a2b9e4)에서 pytest 1244(4 건너뜀)·계약 검사 통과, flutter analyze 0·test 1238(2 건너뜀, text_scale 포스터 확대·복귀 기존 실패 2). `git archive`로 꺼낸 깨끗한 폴더에서 `--source` 배포, 이미지 digest `3aef53b3…ba20`. 배치 폴더는 그대로. 예전 APK는 `paste`+동의 버전으로 그대로 동작. 시연용 APK `0.10.72+78`(main ee97694, #256~#258 포함, `--dart-define=GWITTIM_DEMO=true`, `data/local/apk/gwittim-0.10.72+78-demo-ee97694.apk`, SHA-256 `b0100881…63db`) 16:5x 폰 설치. 되돌릴 곳 `gwittim-api-00035-4db` | 토큰 없이 recommendations·credits·profile·shared-notices(GET·POST)·external-search·공고 상세·판정 401, `/docs` 404, 환경변수 6개(값·시크릿 연결까지 00035와 같음, 해시 비교)·자원(1 vCPU·512 MiB, 최대 2)·서비스 계정 유지, 시작 로그 정상, ERROR 0. 폰(0.10.72, 서버는 그사이 00037)에서 학교 밖 찾기 1회(크레딧 2개, 결과 2건) → 첫 건 '저장': 카톡 동의 화면 없이 저장, 알림 '저장함의 '웹에서 찾은 공고'에 담겼습니다.', 저장함 머리줄 '저장 1 · 웹 1'·'웹에서 찾은 공고' 묶음, 결과 화면 출처 '웹에서 찾은 공고'·'12월 11일(금) 저장'·넘긴 글 칸과 본문 고치기 없음·'원문에서 확인하기'가 원문(EEAS 공모 글)을 엶. 시험 저장 글은 삭제 |
| 2026-12-11 | gwittim-api-00037-tm6 | 197bce3 | 15:34 생성. 외부 공고 찾기에서 지어낸 결과 막기(#258, D-047 덧붙임, 지침 `external-2026-12-11.1`): 검색 출처가 0건이면 결과 없음·환불, 출처 확인 안 된 결과는 원문을 실제로 열었고 공고 이름이 같은 회차의 같은 공고이며 응모 대상이나 마감을 읽었을 때만 남김, 원문 읽기가 실패하면 출처로 확인된 결과만. 그 사이 병합된 #257은 앱 변경이라 서버 코드 변경은 #258뿐(00036 = 37fec8c 이후). 배포 전 197bce3 깨끗한 작업 트리에서 pytest 1262(4건 건너뜀)·계약 검사 통과, flutter는 앱 변경이 없어 미실행. 이미지 digest `9a79f78c…7d2b9`. 앱 빌드 없음. 되돌릴 곳 `gwittim-api-00036-l2c` | 토큰 없이 recommendations·credits·profile·shared-notices·analysis·external-search·demo-refill 401, 환경변수 6개(DeepSeek, 상한 1,400원, 시연 채우기 켬)·시크릿·자원(1 vCPU·512 MiB, 최대 2)·서비스 계정 유지, 시작 로그 정상, ERROR 0. 16:13 폰(APK 0.10.71+77, 명지 일본어 1 프로필, 관심 분야 3개)에서 외부 찾기 1회: 결과 3건 모두 출처 확인(원문 읽음 1건 '확인 필요'·마감 12-28, 원문 미확인 2건), 로그 `harness=external-2026-12-11.1 sources=15 answered=4 kept=3 unverified=0 dropped_past=1 no_sources=0 j_read=1 j_dropped_unconfirmed=0 charged=True`, 비용 6.89+1.84원. 이번 검색엔 출처 확인 안 된 후보가 없어 B+ 거르기는 실서버에서 아직 안 탐 |
