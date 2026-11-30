# 교외 공고 포스터 주소 수집 명세 (D-069)

- 작성: 2026-11-30. 팀장 결정: 시연을 위해 교외 5곳(위비티·콘테스트코리아·링커리어·씽굿·올콘) 모두 포스터 주소를 모은다. 이미지는 복사하지 않고 원래 주소를 앱이 불러온다(핫링크). 출처 사이트 이름은 앱 카드에 함께 보인다.
- 약관 조사 결과(11/30): 씽굿 가능(출처 표기), 위비티·콘테스트코리아 조건부(비영리·출처·내림 요청 대응), 올콘 사전 승낙 필요, 링커리어 이미지 CDN robots 전체 차단·약관 자동 접근 금지. 그래서 **출처마다 포스터를 바로 끌 수 있는 스위치**를 둔다(§2).
- 앱 쪽(홈 커버에 포스터 표시)은 `feat/home-v2`에서 이미 구현됨. 앱은 공고 상세의 `poster_url`을 쓴다. 이 작업은 서버·수집기·계약만.
- 작업 폴더: `.claude/worktrees/external-posters`(브랜치 `feat/external-posters`, origin/main c0aec78 기준). 커밋·푸시·PR은 팀장 지시 때만. Firestore·배치 폴더·서버 배포는 하지 않는다(채우기 스크립트는 만들고 로컬 사본 모드로만 시험).

## 1. 지금 구조 (참고)

- 명지 게시판은 이미 `source_fields.poster_url`을 넣는다(`backend/collectors/mjc_www/parser.py`·`adapter.py`). 분석(`backend/analysis/notice.py` 135~161줄)이 이 값을 `Notice.poster_url`로 옮기고, 원문 해시에서는 빠진다(`backend/collectors/common/identity.py`). 바뀌면 분석을 다시 하지 않고 포스터만 갈아 끼운다.
- 기존 공고 채우기 예: `backend/collectors/mjc_www/backfill_posters.py`(상세를 다시 읽어 poster_url만 갱신, Firestore 또는 로컬 사본).
- 계약 `contracts/notice.schema.json`의 `poster_url`은 지금 명지 편집기 이미지 주소만 허용하는 패턴이다.

## 2. 출처별 스위치

- `backend/sources.py`의 `SourceConfig`에 `poster: bool = False`를 더한다. 명지 게시판 4개는 `True`(지금 동작 유지), 교외 7개 출처(`wevity_contest`, `wevity_activity`, `contestkorea_contest`, `allcon_contest`, `thinkgood_contest`, `linkareer_contest`, `linkareer_activity`)는 `True`, 나머지는 `False`.
- 수집기는 이 값이 `False`면 `poster_url`을 넣지 않는다. 한 출처를 끄려면 이 값만 `False`로 바꾸고 배치를 돌리면 된다(다음 수집에서 그 출처 공고의 `poster_url`이 빠지도록, 분석의 "포스터 없어짐" 경로를 그대로 탄다). 채우기 스크립트(§4)도 같은 스위치를 따른다.
- 스위치를 끄는 방법을 `docs/deploy-runbook.md`에 세 줄로 적는다.

## 3. 수집기

출처마다 상세 페이지(이미 받고 있음)에서 대표 포스터 주소를 꺼내 `source_fields.poster_url`에 넣는다.

| 출처 | 꺼내는 곳 | 주소 예(11/30 확인) |
|---|---|---|
| 위비티(공모전·대외활동) | 상세 `og:image` | `https://www.wevity.com/upload/contest/20260909171703_f936432b.jpg` |
| 콘테스트코리아 | 상세 `og:image`(http면 https로) | `https://www.contestkorea.com/admincenter/files/meet/202611291241467510361.jpg` |
| 링커리어(공모전·대외활동) | 상세 `og:image` | `https://api.linkareer.com/attachments/980618`(302로 media-cdn 포스터) |
| 씽굿 | 목록 JSON의 `poster_path`·`poster_name`, 없으면 상세 `og:image`(`:443` 빼고 `&amp;` 풀기) | `https://www.thinkcontest.com/thinkgood/common/display.do?filepath=contest_poster/image/&filename=….png&filegubun=poster` |
| 올콘 | 상세 `og:image` | `https://www.all-con.co.kr/data/poster/2611/545358.png` |

- 규칙: `https://`로 시작하는 절대 주소만, 공백·따옴표 없이, 2,048자 이하. 사이트 공통 로고·기본 이미지(공고마다 같은 주소)는 넣지 않는다(출처마다 기본 이미지 주소를 상수로 두고 걸러 냄, 상세 3건 이상 보고 정함).
- 주소를 못 찾으면 넣지 않는다(오류 아님).
- 이미지 파일 자체는 받지 않는다(크기·형식 확인용 요청도 하지 않음). 수집 요청 수가 늘면 안 된다.
- 출처마다 저장된 상세 HTML(또는 JSON) 표본으로 파서 테스트를 더한다. 표본이 없으면 출처당 상세 1~2건만 받아 `tests/fixtures`에 둔다(지금 수집기의 예의 규칙: 3초 간격, robots 준수).

## 4. 기존 공고 채우기

- `backend/collectors/common/backfill_posters.py`(또는 mjc 것을 일반화)로, 게시된 교외 공고의 상세를 다시 읽어 `poster_url`만 채운다. 명지 스크립트와 같은 두 모드: Firestore 갱신(`--firestore-project`), 로컬 사본(`--in data/local/notices.json --out …`).
- 출처 스위치가 `False`인 출처는 건너뛴다. 요청 간격 3초, 실행 로그에 확인·갱신·실패 수.
- 이번 작업에서는 **로컬 사본 모드로만** 시험한다(출처마다 몇 건, `--limit` 옵션). Firestore 실행은 팀장 지시 뒤 Claude가 한다.

## 5. 계약·문서

- `contracts/notice.schema.json` `poster_url`: 패턴을 "허용 호스트 목록의 https 주소"로 바꾼다. 허용 호스트: `mjcms.mjc.ac.kr`, `www.mjc.ac.kr`(지금 패턴 그대로 유지), `www.wevity.com`, `www.contestkorea.com`, `api.linkareer.com`, `media-cdn.linkareer.com`, `www.thinkcontest.com`, `www.all-con.co.kr`. 패턴을 쓰기 어렵게 길어지면 `format: uri` + `^https://` + 호스트 목록 정규식.
- `fixtures/`에 교외 공고 표본 하나에 `poster_url` 추가, `uv run python tools/validate_contracts.py` 통과.
- `SPEC.md` §5: Notice 표 `poster_url` 설명을 "원문 포스터(명지 게시판·교외 출처). 상세에서만 제공하며 없으면 생략. 이미지는 원래 주소를 앱이 불러옴(복사하지 않음)"으로, 108줄 문단에 교외 출처 규칙과 출처별 스위치 한 줄. 버전 줄 0.27 → 0.28(다른 PR이 0.27을 쓰면 다음 번호).
- `docs/decisions.md`에 D-069(이 명세 첫 줄의 결정·약관 조사 요약·스위치·위험) 추가. 다른 브랜치가 D-069를 쓰면 다음 번호.
- AGENTS.md §3(공통 계약 변경) 기록용으로 이 명세 맨 아래 '영향' 절에 생산자(수집기)·소비자(앱 리포트·홈 커버)·호환성(새 필드 아님, 패턴만 넓힘. 옛 앱은 리포트에 포스터가 더 나올 뿐)을 적는다.

## 6. 검증

- `uv run pytest` 전체 통과, `uv run python tools/validate_contracts.py` 통과.
- 로컬 사본 채우기를 출처마다 2건씩 돌려 결과(찾음/못 찾음, 주소 예)를 보고.
- 앱 코드(`apps/mobile`)는 건드리지 않는다. 앱 쪽 `poster_url` 형식 검사가 있으면 보고만.

## 7. 보고

- 바꾼 파일과 요약, 실행한 검증(명령·결과), 출처별 포스터 추출 결과, 남은 문제. 커밋하지 않았음.

## 영향 (구현 뒤 채움)

- 생산자(수집기): 교외 7개 출처가 `source_fields.poster_url`을 추가로 만든다. 명지 게시판 수집기는 출처 스위치를 따른다. 원문 해시에서는 빠지므로(`identity.py`) 포스터가 바뀌어도 재분석은 없다.
- 소비자: 분석(`analysis/notice.py`, 변경 없음)이 `Notice.poster_url`로 옮기고, 앱 리포트·홈 커버가 불러온다. 앱 코드는 이 작업에서 바꾸지 않았다.
- 호환성: 새 필드가 아니라 `poster_url` 패턴만 넓혔다(허용 호스트 추가, 최대 2,048자). 옛 앱은 리포트에 포스터가 더 나올 뿐이다. 옛 서버·검사는 교외 포스터 주소를 패턴 오류로 볼 수 있어 서버 배포 → 배치 순서로 반영한다.
- 구현 메모: 호스트만이 아니라 출처별 포스터 경로 모양(위비티 `/upload/`, 콘테스트코리아 `/admincenter/files/`, 올콘 `/data/poster/`, 링커리어 `/attachments/숫자`, 씽굿 `display.do?filepath=contest_poster/`)만 받아 사이트 공통 이미지를 걸러낸다. 채우기는 `backend/collectors/common/backfill_posters.py`(씽굿도 상세 `og:image` 사용), 꺼진 출처의 기존 값은 `--clear-disabled`로 지운다.
