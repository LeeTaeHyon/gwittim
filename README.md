<p align="center"><img src="docs/brand/logo.svg" alt="귀띔 로고" width="160"></p>

# 귀띔 (Gwittim)

귀띔은 대학생이 교내 공지와 교외 공모전·대외활동을 찾고, 지원 조건과 마감 일정을 확인하는 Android 앱입니다. 학생이 입력한 학적과 관심 분야를 바탕으로 공고를 추천합니다. 각 공고에서 추천 이유와 원문을 확인하고, 지원할 공고를 저장해 준비 과정을 관리할 수 있습니다.

## <img src="docs/brand/section-bar.svg" alt=""> 공고 출처

| 구분 | 수집 범위 |
| --- | --- |
| 명지전문대학 | 공지사항, 장학공지, 채용공지, 근로게시판, 학교 카카오톡 채널의 공통 공지 |
| 숭의여자대학교 | 학교 공지사항 게시판 |
| 교외 공모전·대외활동 | 위비티·링커리어의 공모전과 대외활동, 콘테스트코리아·씽굿·올콘의 공모전 |

학교 공지는 프로필에서 해당 학교를 선택한 학생에게 표시합니다. 학교를 선택하지 않아도 교외 공고를 볼 수 있습니다.

## <img src="docs/brand/section-bar.svg" alt=""> 주요 기능

- **공고 탐색과 추천** — 홈에서 지금 할 일과 추천 공고를 확인하고, 공고 탭에서 검색어나 분류로 목록을 좁힐 수 있습니다. 학과 졸업생의 진로 통계를 바탕으로 추천한 공고에는 ‘졸업생 진로 추천’을 표시합니다.
- **지원 조건 확인** — 공고 리포트에서 필수 조건을 프로필과 비교한 결과를 ‘충족’, ‘미충족’, ‘확인 필요’로 표시합니다. 우대 사항은 별도로 안내합니다. 조건의 근거가 부족하면 ‘확인 필요’로 남기고, 날짜만 확인된 마감은 시각 없이 표시합니다.
- **지원 준비와 일정 관리** — 공고를 저장하고 상세 분석의 ‘지원 전 할 일’을 하나씩 체크할 수 있습니다. 신청을 마치면 완료로 표시합니다. 달력에서는 저장한 공고의 일정을 확인할 수 있으며, 기기 알림을 켜면 신청 시작과 마감 안내를 받습니다.
- **카카오톡 공고 전달** — 메시지를 공유하거나 붙여넣을 수 있습니다. 캡처를 공유하면 기기에서 읽은 본문을 확인하고 수정할 수 있습니다. 원본 이미지는 전송하지 않으며, 개인정보를 가린 글과 분석 결과는 본인 계정에서만 볼 수 있습니다.

앱은 Google 로그인과 게스트 이용을 지원합니다. 화면은 라이트·다크 테마를 제공합니다.

## <img src="docs/brand/section-bar.svg" alt=""> 시스템 구성

Python 배치가 출처별 공고를 수집하고 날짜와 지원 조건을 추출합니다. 분석에는 규칙, 분류 모델과 로컬 언어 모델을 사용합니다. 게시 기준을 통과한 공고는 Firestore에 저장합니다. Cloud Run에서 실행하는 FastAPI 서버는 Firebase Authentication으로 사용자를 확인하고, 조건 비교 결과와 추천 이유를 Flutter 앱에 전달합니다.

| 경로 | 역할 |
| --- | --- |
| `apps/mobile/` | Flutter·Dart 기반 Android 앱 |
| `backend/collectors/`, `backend/analysis/`, `backend/classifier/` | 출처별 수집, 본문 분석, 공고 분류 |
| `backend/publish/`, `backend/recommendation/`, `backend/api/` | 공고 게시, 조건 비교·추천, 서버 API |
| `contracts/`, `fixtures/` | 공통 데이터 스키마·사전과 검증용 합성 자료 |
| `localModel/`, `tools/` | 분류 모델 학습과 데이터 검증 도구 |
| `tests/firestore-rules/` | Firestore 접근 규칙 테스트 |

## <img src="docs/brand/section-bar.svg" alt=""> 로컬 실행

### Android 앱

Android 에뮬레이터 또는 실기기를 연결한 뒤 저장소 루트에서 다음 명령을 실행합니다. 기본 모드에서는 서버 연결이나 로그인 없이 합성 공고로 앱을 사용할 수 있습니다.

```bash
cd apps/mobile
flutter pub get
flutter run
```

### 백엔드

저장소 루트에서 다음 명령으로 의존성을 설치하고 데이터 계약과 백엔드 테스트를 검증합니다.

```bash
uv sync
uv run python tools/validate_contracts.py
uv run pytest
```

합성 공고를 제공하는 로컬 API는 다음 명령으로 시작합니다.

```bash
uv run uvicorn backend.api.local:app --port 8765
```

로컬 API 연결과 Google 로그인 설정은 [Android 앱 실행 안내](apps/mobile/README.md)에 정리되어 있습니다.

## <img src="docs/brand/section-bar.svg" alt=""> 개발 기록과 협업

기능 범위와 데이터의 의미는 [공통 개발 명세](SPEC.md), 주요 변경의 배경은 [결정 기록](docs/decisions.md), 배포·검증 현황과 남은 작업은 [인수인계 문서](docs/handoff.md)에서 확인할 수 있습니다.

변경 사항은 기능 브랜치에서 작업하고 PR로 검토합니다. 실제 사용자 정보, 카카오톡 원본, 인증 정보와 서명 키는 커밋하지 않습니다. 환경변수와 작업 절차는 [환경변수 예시](.env.example)와 [저장소 작업 규칙](AGENTS.md)을 따릅니다.
