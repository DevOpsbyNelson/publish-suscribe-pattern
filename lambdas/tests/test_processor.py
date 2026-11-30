import json
import unittest
from pathlib import Path

from helpers import load_handler

processor = load_handler("payments_processor", "payments_processor_app")

SAMPLE = Path(__file__).resolve().parents[1] / "events" / "payment_received.json"


class PaymentsProcessorTest(unittest.TestCase):
    def test_processes_eventbridge_event(self):
        event = json.loads(SAMPLE.read_text())
        with self.assertLogs(processor.logger, "INFO") as logs:
            result = processor.lambda_handler(event, None)
        self.assertEqual(result, {"processed": event["id"]})
        self.assertIn("PaymentReceived", logs.output[0])

    def test_does_not_log_payment_values(self):
        event = {"id": "1", "detail-type": "PaymentReceived", "source": "payments.api",
                 "detail": {"card": "4111111111111111"}}
        with self.assertLogs(processor.logger, "INFO") as logs:
            processor.lambda_handler(event, None)
        self.assertNotIn("4111111111111111", "".join(logs.output))


if __name__ == "__main__":
    unittest.main()
