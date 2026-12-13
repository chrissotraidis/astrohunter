"""Validate TAP result tables before treating an empty response as a search result."""

import math

import httpx


def rows(response: httpx.Response, required: str) -> list[dict]:
    try:
        data = response.json()
        if "VOTABLE" in data:  # IRSA encodes the VOTable tree as JSON.
            resource = data["VOTABLE"]["RESOURCE_ARRAY"][0]
            for info in resource.get("INFO_ARRAY", []):
                attr = info["<xmlattr>"]
                if attr["name"] == "QUERY_STATUS" and attr["value"] != "OK":
                    raise ValueError("Incomplete TAP query")
            table = resource["TABLE"]
            columns = [field["<xmlattr>"]["name"] for field in table["FIELD_ARRAY"]]
            data_node = table.get("DATA")
            records = (data_node.get("TABLEDATA") if isinstance(data_node, dict) else None) or []
        else:
            columns = [field["name"] for field in data["metadata"]]
            records = data["data"]
        if required not in columns or not isinstance(records, list) or not all(isinstance(r, list) for r in records):
            raise ValueError("Unexpected TAP columns or rows")
        return [dict(zip(columns, row, strict=True)) for row in records]
    except (KeyError, TypeError, IndexError, AttributeError, ValueError) as exc:
        raise ValueError(f"Invalid or incomplete TAP table (expected {required})") from exc


def datalab(client, query: str, columns: str, limit: int) -> tuple[bytes, list[dict]]:
    """Use NOIRLab's public SQL service. Older Python installations retain the TAP path."""
    import csv
    import io

    fields = [c.strip() for c in columns.split(",") if c.strip()]
    try:
        from dl.Util import ANON_TOKEN
    except ImportError:
        response = client.get("https://datalab.noirlab.edu/tap/sync", params={
            "REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "json", "QUERY": f"SELECT TOP {limit} {columns} {query}"})
        if response.status_code != 200:
            raise ValueError(f"NOIRLab TAP answered HTTP {response.status_code}")
        return response.content, rows(response, fields[0])

    response = client.get("https://datalab.noirlab.edu/query/query", headers={"X-DL-AuthToken": ANON_TOKEN},
                          params={"sql": f"SELECT {columns} {query} LIMIT {limit}", "ofmt": "csv",
                                  "out": "", "async": "False", "drop": "False"}, follow_redirects=False)
    if response.status_code != 200:
        raise ValueError(f"NOIRLab query answered HTTP {response.status_code}")
    reader = csv.reader(io.StringIO(response.text), strict=True)
    try:
        if next(reader, None) != fields:
            raise ValueError("Missing or incomplete NOIRLab column headers")
        result = []
        for row in reader:
            record = dict(zip(fields, row, strict=True))
            if not record[fields[0]]:
                raise ValueError("Missing NOIRLab identifier")
            for key in fields:
                if key not in {"objectid", "targetid", "filter", "exposure", "spectype"}:
                    raw_val = record[key]
                    if not raw_val:
                        record[key] = None
                    else:
                        try:
                            num = float(raw_val)
                            record[key] = num if math.isfinite(num) else None
                        except ValueError:
                            record[key] = raw_val
            result.append(record)
    except csv.Error as exc:
        raise ValueError("Malformed NOIRLab table") from exc
    return response.content, result
