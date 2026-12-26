"""Private HTTP interface between Rails and the MapScript workers."""

import json

from render import render


def application(environ, start_response):
    path = environ["PATH_INFO"]
    method = environ["REQUEST_METHOD"]

    if path == "/health" and method == "GET":
        start_response("200 OK", [("Content-Type", "text/plain"), ("Content-Length", "2")])
        return [b"ok"]

    if path != "/render" or method != "POST":
        start_response("404 Not Found", [("Content-Length", "0")])
        return []

    try:
        length = int(environ.get("CONTENT_LENGTH") or "0")
        if length <= 0:
            raise ValueError("Expected a JSON request body")
        payload = json.loads(environ["wsgi.input"].read(length))
    except ValueError:
        start_response("400 Bad Request", [("Content-Length", "0")])
        return []

    content_type, body = render(payload)
    start_response("200 OK", [("Content-Type", content_type), ("Content-Length", str(len(body)))])
    return [body]
