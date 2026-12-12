"""Validate TAP result tables before treating an empty response as a search result."""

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
            records = table["DATA"]["TABLEDATA"]
        else:
            columns = [field["name"] for field in data["metadata"]]
            records = data["data"]
        if required not in columns or not isinstance(records, list) or not all(isinstance(r, list) for r in records):
            raise ValueError("Unexpected TAP columns or rows")
        return [dict(zip(columns, row, strict=True)) for row in records]
    except (KeyError, TypeError, IndexError, AttributeError, ValueError) as exc:
        raise ValueError(f"Invalid or incomplete TAP table (expected {required})") from exc
