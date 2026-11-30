"""Subscriber: receives PaymentReceived events from the payments EventBridge bus."""

import logging
import os

logger = logging.getLogger()
logger.setLevel(os.environ.get("LOG_LEVEL", "INFO"))


def lambda_handler(event, context):
    payment = event.get("detail", {})
    # Log only metadata, not the payment body, to keep payment data out of CloudWatch.
    logger.info(
        "Received %s %s from %s (fields: %s)",
        event.get("detail-type"),
        event.get("id"),
        event.get("source"),
        sorted(payment),
    )
    # TODO: process the payment (store it, call a provider, publish follow-up events...).
    # Raising an exception makes EventBridge retry the delivery.
    return {"processed": event.get("id")}
