"""Lambda handler behind an API Gateway HTTP API (payload format 2.0)."""

import json
import logging
import os

logger = logging.getLogger()
logger.setLevel(os.environ.get("LOG_LEVEL", "INFO"))


def _response(status_code, body):
    return {
        "statusCode": status_code,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body),
    }


def lambda_handler(event, context):
    http = event.get("requestContext", {}).get("http", {})
    method = http.get("method", "")
    logger.info("Request %s %s", method, event.get("rawPath"))

    if method == "POST":
        try:
            payload = json.loads(event.get("body") or "{}")
            print(payload)
            return _response(201, {"message": "success"})
        except json.JSONDecodeError:
            return _response(400, {"error": "Body must be valid JSON"})

    return _response(405, {"error": f"Method {method} not allowed"})
