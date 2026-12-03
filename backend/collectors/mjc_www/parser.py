"""명지전문대 www 게시판(list.do / view.do) HTML 파서. 표준 라이브러리 html.parser만 쓴다."""
from __future__ import annotations

import re
from dataclasses import dataclass, field
from html.parser import HTMLParser
from urllib.parse import quote, urljoin, urlsplit

_VIEW = re.compile(r"fn_view\('(?P<mst>BM\d+)'\s*,\s*'(?P<data>BD\d+)'")
_DOWN = re.compile(r"fn_egov_downFile\('BM\d+'\s*,\s*'BD\d+'\s*,\s*'(?P<file>BF\d+)'\)")
_DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
_BLOCK = {"p", "div", "br", "tr", "li", "h1", "h2", "h3", "h4", "table", "ul", "ol"}
_EMAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")

# 본문 이미지의 대체텍스트(alt). 학교 편집기가 포스터 글을 ' / '로 이어 적어 둔 경우가 많다 (D-014).
ALT_MIN_CHARS = 20  # 이보다 짧은 alt는 제목 정도라 본문에 넣지 않는다
ALT_READ_CHARS = 100  # 이 길이 이상이면 포스터 내용을 글로 옮긴 것으로 보고 '읽은 이미지'로 센다
ALT_HEADER = "[이미지 설명]"
_ALT_LABEL = re.compile(r"^[^\d]{1,12}$")  # '접수마감일', '지원자격' 같은 짧은 항목 이름
_SENTENCE_END = re.compile(r"(?<=[가-힣])\.\s+")  # 문장으로 쓴 alt ('신청대상은 ... 학생입니다. 선발요건은 ...')


@dataclass
class ListRow:
    bbs_mst_idx: str
    data_idx: str
    title: str
    author: str
    posted_date: str | None
    pinned: bool


@dataclass
class Detail:
    title: str
    author: str | None
    posted_date: str | None
    attachments: list[str] = field(default_factory=list)
    body_text: str = ""
    poster_url: str | None = None  # 허용된 편집기 그림 첫 장. 공통 그림 거르기는 adapter가 한다 (common_images)
    poster_candidates: list[str] = field(default_factory=list)  # 허용된 편집기 그림 전부, 본문 순서
    body_image_count: int = 0
    body_image_text_count: int = 0  # alt가 ALT_READ_CHARS 이상인 이미지 수


def _clean(text: str) -> str:
    return re.sub(r"[ \t ]+", " ", text).strip()


class ListParser(HTMLParser):
    """게시판 표(tbody)의 행에서 fn_view 링크가 있는 행만 읽는다."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.rows: list[ListRow] = []
        self._row: dict | None = None
        self._cell: list[str] | None = None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "tr":
            self._row = {"cells": [], "pinned": "cell_notice" in (a.get("class") or ""), "view": None}
        elif tag == "td" and self._row is not None:
            self._cell = []
        elif tag == "a" and self._row is not None and (m := _VIEW.search(a.get("href") or "")):
            self._row["view"] = m

    def handle_endtag(self, tag):
        if tag == "td" and self._row is not None and self._cell is not None:
            self._row["cells"].append(_clean("".join(self._cell)))
            self._cell = None
        elif tag == "tr" and self._row is not None:
            row, self._row = self._row, None
            if row["view"] and len(row["cells"]) >= 5:
                cells = row["cells"]
                date = next((c for c in cells if _DATE.match(c)), None)
                self.rows.append(
                    ListRow(row["view"]["mst"], row["view"]["data"], cells[1], cells[3], date, row["pinned"])
                )

    def handle_data(self, data):
        if self._cell is not None:
            self._cell.append(data)


def poster_url(src: str, page_url: str) -> str | None:
    try:
        url = urljoin(page_url, src.strip())
        parsed = urlsplit(url)
    except ValueError:
        return None
    if (parsed.scheme == "https" and parsed.netloc.lower() in {"mjcms.mjc.ac.kr", "www.mjc.ac.kr"}
            and "/crosseditor/binary/images/" in parsed.path
            and parsed.path.lower().endswith((".jpg", ".jpeg", ".png", ".gif", ".webp"))):
        normalized = parsed._replace(netloc=parsed.netloc.lower()).geturl()
        if re.search(r"%(?![0-9A-Fa-f]{2})", normalized):
            return None
        return quote(normalized, safe=":/?#[]@!$&'()*+,;=%")
    return None


class DetailParser(HTMLParser):
    """view.do: div.board_view의 제목·작성자·날짜·첨부와 div#divMemo 본문."""

    def __init__(self, page_url: str) -> None:
        super().__init__(convert_charrefs=True)
        self.page_url = page_url
        self.posters: list[str] = []
        self.has_body = False
        self.title_parts: list[str] = []
        self.fields: dict[str, str] = {}
        self.attachments: list[str] = []
        self.body_parts: list[str] = []
        self.images = 0
        self.alts: list[str] = []
        self._in_title = False
        self._th: list[str] | None = None
        self._last_th: str | None = None
        self._td: list[str] | None = None
        self._attach: list[str] | None = None
        self._memo_depth = 0
        self._skip = 0  # script/style

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag in ("script", "style"):
            self._skip += 1
            return
        if self._memo_depth:
            if tag == "div":
                self._memo_depth += 1
            if tag in _BLOCK:
                self.body_parts.append("\n")
            elif tag == "td":
                self.body_parts.append("\t")
            elif tag == "img":
                self.images += 1
                url = poster_url(a.get("src") or "", self.page_url)
                if url and url not in self.posters:
                    self.posters.append(url)
                alt = _clean(a.get("alt") or "")
                if len(alt) >= ALT_MIN_CHARS:
                    self.alts.append(alt)
            return
        if tag == "div" and a.get("id") == "divMemo":
            self.has_body = True
            self._memo_depth = 1
        elif tag == "h2" and "tit" in (a.get("class") or "").split():
            self._in_title = True
        elif tag == "th":
            self._th = []
        elif tag == "td" and self._last_th:
            self._td = []
        elif tag == "a" and _DOWN.search(a.get("href") or ""):
            self._attach = []

    def handle_endtag(self, tag):
        if tag in ("script", "style"):
            self._skip = max(0, self._skip - 1)
            return
        if self._memo_depth:
            if tag == "div":
                self._memo_depth -= 1
            elif tag in _BLOCK:
                self.body_parts.append("\n")
            return
        if tag == "h2" and self._in_title:
            self._in_title = False
        elif tag == "th" and self._th is not None:
            self._last_th, self._th = _clean("".join(self._th)), None
        elif tag == "td" and self._td is not None:
            self.fields.setdefault(self._last_th, _clean("".join(self._td)))
            self._td, self._last_th = None, None
        elif tag == "a" and self._attach is not None:
            name = _clean("".join(self._attach))
            if name:
                self.attachments.append(name)
            self._attach = None

    def handle_data(self, data):
        if self._skip:
            return
        if self._memo_depth:
            self.body_parts.append(data)
        elif self._in_title:
            self.title_parts.append(data)
        elif self._attach is not None:
            self._attach.append(data)
        elif self._th is not None:
            self._th.append(data)
        elif self._td is not None:
            self._td.append(data)

    def handle_comment(self, data):
        pass  # 주석 안의 예전 마크업은 무시


def parse_list(html: str) -> list[ListRow]:
    p = ListParser()
    p.feed(html)
    return p.rows


def alt_lines(alt: str) -> list[str]:
    """alt를 ' / '와 문장 단위 줄로 나누되, 짧은 항목 이름은 다음 값과 한 줄로 둔다 ('접수마감일 / 26.12.30(수)')."""
    lines: list[str] = []
    label = None
    for chunk in alt.split(" / "):
        sentences = [s.strip() for s in _SENTENCE_END.split(chunk) if s.strip()]
        if not sentences:
            continue
        if label is not None:
            sentences[0] = f"{label} / {sentences[0]}"
            label = None
        elif len(sentences) == 1 and _ALT_LABEL.match(sentences[0]):
            label = sentences[0]
            continue
        lines += sentences
    if label is not None:
        lines.append(label)
    return lines


def parse_detail(html: str, page_url: str = "") -> Detail:
    p = DetailParser(page_url)
    p.feed(html)
    if page_url and not p.has_body:
        raise ValueError("공고 본문을 찾을 수 없음")
    lines = [_clean(line) for line in "".join(p.body_parts).splitlines()]
    for alt in p.alts:
        lines += [ALT_HEADER, *alt_lines(alt)]
    body = "\n".join(line for line in lines if line)
    body = _EMAIL.sub("[이메일 생략]", body)  # 이메일 무단수집 거부 고지 (source-review §2)
    date = p.fields.get("날짜")
    return Detail(
        title=_clean("".join(p.title_parts)),
        author=p.fields.get("작성자") or None,
        posted_date=date if date and _DATE.match(date) else None,
        attachments=p.attachments,
        body_text=body,
        poster_url=p.posters[0] if p.posters else None,
        poster_candidates=p.posters,
        body_image_count=p.images,
        body_image_text_count=sum(len(alt) >= ALT_READ_CHARS for alt in p.alts),
    )
