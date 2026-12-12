"""Common byte-range checks for the Roman and SPHEREx archives."""

import re


def requested_range(start, end):
    if start == end == -1:
        return None
    if not 0 <= start <= end:
        raise ValueError("Provide both byte offsets in increasing order.")
    return start, end


def read(client, url, byte_range):
    headers = {}
    if byte_range is not None:
        start, end = byte_range
        if not 0 <= start <= end:
            raise ValueError("Invalid byte range.")
        headers["Range"] = f"bytes={start}-{end}"
    with client.stream("GET", url, headers=headers) as response:
        if byte_range is None:
            if response.status_code != 200:
                raise ValueError(f"Expected a complete file, got HTTP {response.status_code}.")
        else:
            match = re.fullmatch(r"bytes (\d+)-(\d+)/(\d+)", response.headers.get("Content-Range", ""))
            if response.status_code != 206 or not match or tuple(map(int, match.groups()[:2])) != byte_range or int(match[3]) <= end:
                raise ValueError("Archive did not return the requested range.")
        raw = response.read()
        if not raw or (byte_range is not None and len(raw) != end - start + 1):
            raise ValueError("Incomplete archive download.")
        return raw
