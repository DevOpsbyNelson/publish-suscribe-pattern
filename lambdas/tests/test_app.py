import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src" / "payments"))

from app import lambda_handler  # noqa: E402


def event(method, body=None):
    return {
        "rawPath": "/payments",
        "body": body,
        "requestContext": {"http": {"method": method}},
    }


class PaymentsHandlerTest(unittest.TestCase):
    def test_post_valid_json(self):
        res = lambda_handler(event("POST", body='{"amount": 100, "currency": "USD"}'), None)
        self.assertEqual(res["statusCode"], 201)
        self.assertEqual(json.loads(res["body"]), {"message": "success"})

    def test_post_empty_body(self):
        res = lambda_handler(event("POST"), None)
        self.assertEqual(res["statusCode"], 201)

    def test_post_invalid_json(self):
        res = lambda_handler(event("POST", body="not json"), None)
        self.assertEqual(res["statusCode"], 400)
        self.assertEqual(json.loads(res["body"]), {"error": "Body must be valid JSON"})

    def test_other_method(self):
        res = lambda_handler(event("GET"), None)
        self.assertEqual(res["statusCode"], 405)
        self.assertEqual(json.loads(res["body"]), {"error": "Method GET not allowed"})

    def test_response_is_json(self):
        res = lambda_handler(event("POST", body="{}"), None)
        self.assertEqual(res["headers"]["Content-Type"], "application/json")


if __name__ == "__main__":
    unittest.main()
