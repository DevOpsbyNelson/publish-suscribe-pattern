import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src" / "hello"))

from app import lambda_handler  # noqa: E402


def event(method, query=None, body=None):
    return {
        "rawPath": "/hello",
        "queryStringParameters": query,
        "body": body,
        "requestContext": {"http": {"method": method}},
    }


class HandlerTest(unittest.TestCase):
    def test_get_default_name(self):
        res = lambda_handler(event("GET"), None)
        self.assertEqual(res["statusCode"], 200)
        self.assertEqual(json.loads(res["body"]), {"message": "Hello, world!"})

    def test_get_with_name(self):
        res = lambda_handler(event("GET", query={"name": "Ana"}), None)
        self.assertEqual(json.loads(res["body"])["message"], "Hello, Ana!")

    def test_post_echoes_json(self):
        res = lambda_handler(event("POST", body='{"a": 1}'), None)
        self.assertEqual(res["statusCode"], 201)
        self.assertEqual(json.loads(res["body"]), {"received": {"a": 1}})

    def test_post_invalid_json(self):
        res = lambda_handler(event("POST", body="not json"), None)
        self.assertEqual(res["statusCode"], 400)

    def test_post_non_object(self):
        res = lambda_handler(event("POST", body="[1, 2]"), None)
        self.assertEqual(res["statusCode"], 400)

    def test_other_method(self):
        res = lambda_handler(event("DELETE"), None)
        self.assertEqual(res["statusCode"], 405)


if __name__ == "__main__":
    unittest.main()
