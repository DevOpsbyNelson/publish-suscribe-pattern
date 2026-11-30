"""POST /payments (API Gateway HTTP API, payload 2.0): publishes a PaymentReceived event to EventBridge."""

import json
import logging
import os

import boto3

logger = logging.getLogger()
logger.setLevel(os.environ.get("LOG_LEVEL", "INFO"))

EVENT_BUS_NAME = os.environ.get("EVENT_BUS_NAME", "default")
EVENT_SOURCE = "payments.api"
DETAIL_TYPE = "PaymentReceived"

# Empty in AWS. For local runs, point at an emulator (see env.local.json).
events = boto3.client("events", endpoint_url=os.environ.get("EVENTS_ENDPOINT_URL") or None)


def _response(status_code, body):
    return {
        "statusCode": status_code,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps(body),
    }


def publish_payment(payment):
    """Put one PaymentReceived event on the bus; returns its event id or raises RuntimeError."""
    result = events.put_events(
        Entries=[
            {
                "EventBusName": EVENT_BUS_NAME,
                "Source": EVENT_SOURCE,
                "DetailType": DETAIL_TYPE,
                "Detail": json.dumps(payment),
            }
        ]
    )
    entry = result["Entries"][0]
    if result.get("FailedEntryCount") or "EventId" not in entry:
        raise RuntimeError(f"{entry.get('ErrorCode')}: {entry.get('ErrorMessage')}")
    return entry["EventId"]


def lambda_handler(event, context):
    http = event.get("requestContext", {}).get("http", {})
    method = http.get("method", "")
    logger.info("Request %s %s", method, event.get("rawPath"))

    if method != "POST":
        return _response(405, {"error": f"Method {method} not allowed"})

    try:
        payment = json.loads(event.get("body") or "{}")
    except json.JSONDecodeError:
        return _response(400, {"error": "Body must be valid JSON"})
    if not isinstance(payment, dict):
        return _response(400, {"error": "Body must be a JSON object"})

    try:
        event_id = publish_payment(payment)
    except Exception:
        logger.exception("Failed to publish %s to %s", DETAIL_TYPE, EVENT_BUS_NAME)
        return _response(502, {"error": "Could not publish payment event"})

    logger.info("Published %s %s to %s", DETAIL_TYPE, event_id, EVENT_BUS_NAME)
    return _response(201, {"message": "success", "eventId": event_id})
