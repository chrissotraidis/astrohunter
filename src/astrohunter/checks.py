"""What is published: searching the literature, and reading a paper or page the search found, safely."""

from __future__ import annotations

import hashlib
import tempfile
import threading
from pathlib import Path

import html
import io
import ipaddress
import logging
import re
import socket
import time

import httpx

from . import system

_overpass_back = 0.0  # when to try the Overpass servers again after both failed
OPENALEX = "https://api.openalex.org/works"
CROSSREF = "https://api.crossref.org/works"
logging.getLogger("httpx").setLevel(logging.WARNING)
_client = httpx.Client(timeout=40, follow_redirects=True,
                       headers={"User-Agent": "astrohunter/0.1 (https://github.com/chrissotraidis/astrohunter)"})
_READER = {"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
           "Accept": "text/html,application/pdf;q=0.9,*/*;q=0.8"}
# The largest source the agent downloads. Scanned site reports run to tens of megabytes; nothing a person reads is larger.
MAX_SOURCE_BYTES = 150_000_000


def _public_only(request: httpx.Request) -> None:
    """Sources come from pages anyone can write, so a link, or a redirect, may point at this Mac or the local network.
    Those are refused before anything is sent."""
    url = request.url
    if url.scheme not in ("http", "https"):
        raise RuntimeError("Only web addresses (http or https) are opened. Log it as could_not_open.")
    try:
        infos = socket.getaddrinfo(url.host, url.port or (443 if url.scheme == "https" else 80), proto=socket.IPPROTO_TCP)
    except socket.gaierror as e:
        raise RuntimeError(f"The address {url.host} could not be found. Log it as could_not_open.") from e
    for info in infos:
        if not ipaddress.ip_address(info[4][0].split("%")[0]).is_global:
            raise RuntimeError(f"{url.host} is on this {system.COMPUTER} or a private network, so it is not opened. Log it as could_not_open.")


_sources_client = httpx.Client(timeout=60, follow_redirects=True, headers=dict(_client.headers),
                               event_hooks={"request": [_public_only]})


_boxes: dict[tuple, list[dict] | None] = {}


def _abstract(index: dict | None) -> str:
    """OpenAlex stores an abstract as each word with its positions. Put the words back in order."""
    if not index:
        return ""
    words = sorted((place, word) for word, places in index.items() for place in places)
    return " ".join(word for _, word in words)[:1500]


def _source_response(url: str) -> httpx.Response:
    r = _fetch_source(url)
    if r.status_code in (401, 402, 403, 406, 429):
        r = _fetch_source(url, _READER)  # some publishers only answer a browser
    if r.status_code in (401, 402, 403):
        raise RuntimeError(f"The publisher refused to show this page (status {r.status_code}). Log it as could_not_open.")
    r.raise_for_status()
    return r


def _fetch_source(url: str, headers: dict | None = None) -> httpx.Response:
    """Download a source, public addresses only, and stop at MAX_SOURCE_BYTES."""
    with _sources_client.stream("GET", url, headers=headers or {}) as r:
        if int(r.headers.get("content-length") or 0) > MAX_SOURCE_BYTES:
            raise RuntimeError("The file is too large to read here. Log it as could_not_open.")
        data = bytearray()
        for chunk in r.iter_bytes():
            data += chunk
            if len(data) > MAX_SOURCE_BYTES:
                raise RuntimeError("The file is too large to read here. Log it as could_not_open.")
        # The bytes are already decoded, so the copy carries no content encoding.
        headers = [(k, v) for k, v in r.headers.items() if k.lower() not in ("content-encoding", "content-length", "transfer-encoding")]
        return httpx.Response(r.status_code, headers=headers, content=bytes(data), request=r.request)


def _pdf_path(folder: Path, url: str) -> Path:
    return folder / (hashlib.sha256(url.encode()).hexdigest() + ".pdf")


def _keep_pdf(path: Path, data: bytes):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(data)
    Path(tmp.name).replace(path)


def read_source(url: str, start: int = 0, max_chars: int = 12000, folder: Path | None = None) -> dict:
    """Read text and retain original PDF pages privately for figure inspection."""
    from pypdf import PdfReader

    path = _pdf_path(folder, url) if folder else None
    cached = path is not None and path.exists()
    r = None if cached else _source_response(url)
    fields = {}
    if cached or r.content.startswith(b"%PDF-") or "pdf" in r.headers.get("content-type", ""):
        reader = PdfReader(path if cached else io.BytesIO(r.content))
        if path and not cached:
            _keep_pdf(path, r.content)
        fields = {"pages": len(reader.pages), "figure_tool": "view_source_page"}
        text = "\n".join(page.extract_text() or "" for page in reader.pages)
    else:
        body = re.sub(r"(?is)<(script|style|nav|header|footer)\b.*?</\1>", " ", r.text)
        text = html.unescape(re.sub(r"(?s)<[^>]+>", " ", body))
    text = re.sub(r"[^\S\n]+", " ", text)
    text = re.sub(r"\s*\n\s*", "\n", text).strip()
    if len(text) < 200 and not fields:
        raise RuntimeError("The page opened but held no readable text. It may need a sign-in or be a scanned image. "
                           "Log it as could_not_open.")
    return {**fields, "url": url if cached or fields else str(r.url), "characters": len(text), "start": start, "text": text[start:start + max_chars],
            "more_from": start + max_chars if len(text) > start + max_chars else None}


_pdf_render_lock = threading.Lock()  # PDFium is not thread-safe.


def source_page(folder: Path, url: str, page: int) -> tuple[dict, bytes]:
    """Render from the same private original used for reading text, including image-only PDFs."""
    import pypdfium2 as pdfium

    path = _pdf_path(folder, url)
    if not path.exists():
        response = _source_response(url)
        if not response.content.startswith(b"%PDF-"):
            raise ValueError("Use the link to the original PDF.")
        with _pdf_render_lock, pdfium.PdfDocument(response.content):
            _keep_pdf(path, response.content)
    with _pdf_render_lock, pdfium.PdfDocument(path) as document:
        if not 1 <= page <= len(document):
            raise ValueError(f"Choose a PDF page from 1 to {len(document)}.")
        leaf = document[page - 1]
        scale = min(2.5, 2200 / max(leaf.get_size()))
        bitmap = leaf.render(scale=scale)
        buffer = io.BytesIO()
        bitmap.to_pil().save(buffer, format="PNG")
        return {"url": url, "page": page, "pages": len(document)}, buffer.getvalue()


def _openalex(query: str, limit: int) -> list[dict] | None:
    """Search OpenAlex. None when it refuses: without a key, a network address shares a small daily budget, and it is
    turned away for a few seconds when the service is busy."""
    params = {"search": query, "per-page": limit}
    # A free key has its own daily budget; sent as a header, so it is never part of an address.
    headers = {"Authorization": f"Bearer {key}"} if (key := system.access_key("openalex")) else {}
    r = None
    for attempt in (0, 1):
        try:
            r = _client.get(OPENALEX, params=params, headers=headers)
        except httpx.HTTPError:
            return None
        if r.status_code != 429 or attempt:
            break
        try:
            wait = float(r.json().get("retryAfter") or 10)
        except ValueError:
            wait = 10
        if wait > 12:  # the day's budget is spent, not a busy moment
            break
        time.sleep(wait)
    if r.status_code != 200:
        return None
    return [{
        "title": w.get("title"),
        "year": w.get("publication_year"),
        "authors": [a["author"]["display_name"] for a in w.get("authorships", [])[:4]],
        "doi": w.get("doi"),
        "open_copy": (w.get("open_access") or {}).get("oa_url"),
        "cited_by": w.get("cited_by_count"),
        "abstract": _abstract(w.get("abstract_inverted_index")),
        "index": "OpenAlex",
    } for w in r.json().get("results", [])]


def _crossref(query: str, limit: int) -> list[dict]:
    """Search Crossref, the publishers' own register of works. It needs no key and has no daily budget."""
    r = _client.get(CROSSREF, params={"query": query, "rows": limit,
                                      "select": "title,DOI,issued,author,abstract,is-referenced-by-count"})
    r.raise_for_status()
    out = []
    for w in r.json().get("message", {}).get("items", []):
        year = ((w.get("issued") or {}).get("date-parts") or [[None]])[0][0]
        names = [" ".join(x for x in (a.get("given"), a.get("family")) if x) or a.get("name", "") for a in w.get("author", [])[:4]]
        text = html.unescape(re.sub(r"(?s)<[^>]+>", " ", w.get("abstract") or ""))
        out.append({
            "title": " ".join(w.get("title") or []) or None,
            "year": year,
            "authors": names,
            "doi": f"https://doi.org/{w['DOI']}" if w.get("DOI") else None,
            "open_copy": None,
            "cited_by": w.get("is-referenced-by-count"),
            "abstract": " ".join(text.split())[:1500],
            "index": "Crossref",
        })
    return out


def search_literature(query: str, limit: int = 15) -> list[dict]:
    """Search the scholarly literature: OpenAlex first, and Crossref when OpenAlex turns the request away."""
    found = _openalex(query, limit)
    return found if found is not None else _crossref(query, limit)
