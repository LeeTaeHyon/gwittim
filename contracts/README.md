# contracts — 공통 계약

SPEC §5·§7의 필드 의미를 JSON Schema(Draft 2020-12)로 고정합니다. 결정 근거는 [D-005](../docs/decisions.md)입니다. 변경은 AGENTS.md §3 절차를 따르며 SPEC·스키마·`fixtures/`·소비 코드를 같은 PR에서 갱신합니다.

| 파일 | 대상 |
|---|---|
| `common.schema.json` | 날짜 객체, 조건, eligibility, 첨부, 공고 요약 등 공통 정의 |
| `raw_notice.schema.json` | 수집기 출력 |
| `notice.schema.json` | 앱이 사용하는 공고 |
| `user_profile.schema.json` | 사용자 프로필 (선택 필드 `agent_consent`: AI 전송 동의 기록) |
| `recommendation_item.schema.json` | 추천 항목 |
| `notice_eligibility_response.schema.json` | `get_notice_eligibility` 응답: 공고 1건의 지원 조건 판정(점수 없음, D-073). 추천 이유 `reason_codes`는 선택 필드로 추천 목록과 같은 계산 |
| `recommendation_list_response.schema.json` | `list_recommendations` 응답 (`mode`) |
| `saved_notice.schema.json`, `saved_notice_list_response.schema.json` | 저장, 저장 목록 응답 |
| `analysis_request.schema.json` | 상세 분석 요청 (칩) |
| `analysis_response.schema.json` | 상세 분석 응답 (리포트 4칸) |
| `external_search_request.schema.json` | 외부 공고 찾기 요청 (버튼 값 + 선택 한 줄 50자, D-047) |
| `external_search_response.schema.json` | 외부 공고 찾기 응답 (검색 출처로 확인된 결과 최대 5개) |
| `shared_notice_request.schema.json`, `shared_notice_response.schema.json`, `shared_notice_list_response.schema.json` | 카카오톡에서 넘긴 공고: 요청(가린 글·입력 방법·OCR 수정 여부·동의 버전. 입력 방법 `web_search`는 학교 밖 찾기 저장 결과이며 동의 버전 없음, D-095), 항목 또는 저장하지 않음 응답, 목록 응답 (D-058) |
| `credits.schema.json` | 크레딧 잔액·사용 내역 |
| `api_error.schema.json` | API 오류 응답 (`rate_limited` 추가, D-058) |
| `dictionary.schema.json`, `dictionaries/*.json` | 공통 사전 (모두 `draft`). 칩 사전 `experience_chips`·`period_chips`·`region_chips` 포함 |

## 검증

```bash
uv sync
uv run python tools/validate_contracts.py
```

- 스키마 검증 외에 의미 검증 두 가지를 함께 실행합니다: 사전 코드 존재 여부, `eligibility_status`와 조건 판정의 일치(SPEC §6).
- 스키마 통과는 날짜 해석·원문 근거·지원 조건 해석이 맞다는 뜻이 아닙니다.
- `format: uri`는 jsonschema 기본 설치에서 검사되지 않습니다(추가 패키지 필요). 현재 URI 형식은 검증하지 않습니다.
- `content_hash`는 형식만 검사합니다. 실제 계산 규칙의 일치는 수집기 구현에서 검증합니다.
