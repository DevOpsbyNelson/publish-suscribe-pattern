import json
import unittest
from unittest import mock

from helpers import load_handler

payments = load_handler("payments", "payments_app")


def event(method, body=None):
    return {
        "rawPath": "/payments",
        "body": body,
        "requestContext": {"http": {"method": method}},
    }


def ok_result(event_id="evt-123"):
    return {"FailedEntryCount": 0, "Entries": [{"EventId": event_id}]}


class PaymentsHandlerTest(unittest.TestCase):
    def setUp(self):
        patcher = mock.patch.object(payments, "events")
        self.events = patcher.start()
        self.addCleanup(patcher.stop)
        self.events.put_events.return_value = ok_result()

    def test_post_publishes_payment_received(self):
        res = lambda_handler_post('{"amount": 100, "currency": "USD"}')
        self.assertEqual(res["statusCode"], 201)
        self.assertEqual(json.loads(res["body"]), {"message": "success", "eventId": "evt-123"})

        entry = self.events.put_events.call_args.kwargs["Entries"][0]
        self.assertEqual(entry["EventBusName"], payments.EVENT_BUS_NAME)
        self.assertEqual(entry["Source"], "payments.api")
        self.assertEqual(entry["DetailType"], "PaymentReceived")
        self.assertEqual(json.loads(entry["Detail"]), {"amount": 100, "currency": "USD"})

    def test_post_empty_body_publishes_empty_object(self):
        res = payments.lambda_handler(event("POST"), None)
        self.assertEqual(res["statusCode"], 201)
        entry = self.events.put_events.call_args.kwargs["Entries"][0]
        self.assertEqual(json.loads(entry["Detail"]), {})

    def test_post_invalid_json(self):
        res = lambda_handler_post("not json")
        self.assertEqual(res["statusCode"], 400)
        self.assertEqual(json.loads(res["body"]), {"error": "Body must be valid JSON"})
        self.events.put_events.assert_not_called()

    def test_post_non_object(self):
        res = lambda_handler_post("[1, 2]")
        self.assertEqual(res["statusCode"], 400)
        self.events.put_events.assert_not_called()

    def test_failed_entry_returns_502(self):
        self.events.put_events.return_value = {
            "FailedEntryCount": 1,
            "Entries": [{"ErrorCode": "InternalFailure", "ErrorMessage": "boom"}],
        }
        with self.assertLogs(payments.logger, "ERROR"):
            res = lambda_handler_post("{}")
        self.assertEqual(res["statusCode"], 502)
        self.assertEqual(json.loads(res["body"]), {"error": "Could not publish payment event"})

    def test_client_error_returns_502(self):
        self.events.put_events.side_effect = Exception("AccessDenied")
        with self.assertLogs(payments.logger, "ERROR"):
            res = lambda_handler_post("{}")
        self.assertEqual(res["statusCode"], 502)

    def test_other_method(self):
        res = payments.lambda_handler(event("GET"), None)
        self.assertEqual(res["statusCode"], 405)
        self.assertEqual(json.loads(res["body"]), {"error": "Method GET not allowed"})
        self.events.put_events.assert_not_called()


def lambda_handler_post(body):
    return payments.lambda_handler(event("POST", body=body), None)


if __name__ == "__main__":
    unittest.main()
