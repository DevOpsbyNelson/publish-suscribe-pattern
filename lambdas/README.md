# Lambdas (AWS SAM)

Payments publish/subscribe on AWS, deployed with
[AWS SAM](https://docs.aws.amazon.com/serverless-application-model/) (CloudFormation under the hood).

```
client ── POST /payments ──▶ API Gateway (HTTP API) ──▶ payments-<stage> Lambda   (publisher)
                                                             │ PutEvents
                                                             ▼
                                         EventBridge bus payments-<stage>
                                                             │ rule: source=payments.api,
                                                             │       detail-type=PaymentReceived
                                                             ▼
                                         payments-processor-<stage> Lambda           (subscriber)
                                                             │ after 5 retries / 1 h
                                                             ▼
                                         SQS dead-letter queue
```

```
template.yaml                    API, both Lambdas, event bus, rule, DLQ, log groups
samconfig.toml                   deploy settings (default = development, --config-env production)
src/payments/app.py              publisher: POST /payments → PaymentReceived event
src/payments_processor/app.py    subscriber: handles PaymentReceived (add your processing here)
events/post_payment.json         sample API Gateway event
events/payment_received.json     sample EventBridge event
tests/                           unit tests (no AWS needed; EventBridge is mocked)
```

## API

`POST /payments` with a JSON object body:

| Request                       | Response                                                   |
|-------------------------------|------------------------------------------------------------|
| JSON object (published)       | `201` `{"message": "success", "eventId": "<EventBridge id>"}` |
| Invalid JSON                  | `400` `{"error": "Body must be valid JSON"}`               |
| JSON that isn't an object     | `400` `{"error": "Body must be a JSON object"}`            |
| EventBridge rejects the event | `502` `{"error": "Could not publish payment event"}`       |
| Any other HTTP method         | `405` `{"error": "Method <METHOD> not allowed"}`           |

Only `POST /payments` is routed by API Gateway; other paths and methods are rejected there with
`404` before reaching the function.

## Event

The body becomes the event's `detail`:

```json
{
  "source": "payments.api",
  "detail-type": "PaymentReceived",
  "detail": { "amount": 100, "currency": "USD" }
}
```

To add another subscriber, add a function with an `EventBridgeRule` event on `PaymentsEventBus`
(same pattern as `PaymentsProcessorFunction`), or any other EventBridge target (SQS, SNS, Step
Functions...). Each rule gets its own copy of every matching event.

## Install SAM CLI

```bash
uv tool install aws-sam-cli    # or: pipx install aws-sam-cli
# Plain `pip install` fails on Ubuntu/Debian (PEP 668 "externally-managed-environment").
```

## Test

```bash
python3 -m unittest discover -s tests -v
sam validate --lint
sam build
sam local invoke PaymentsProcessorFunction -e events/payment_received.json   # needs Docker
```

### Locally against an AWS emulator (floci / LocalStack on port 4566)

`sam local` does not emulate EventBridge, and the Lambda container does not read
`~/.aws/config`, so without help `PaymentsFunction` calls real AWS. `env.local.json` points it at
the emulator (`172.17.0.1` is the Docker host as seen from the container) and sets the bus name
that `sam local` cannot resolve from `!Ref`.

One-time setup in the emulator: the bus, plus a queue subscribed to it so you can see events:

```bash
aws events create-event-bus --name payments-development
Q=$(aws sqs create-queue --queue-name payments-local-inspect --query QueueUrl --output text)
QARN=$(aws sqs get-queue-attributes --queue-url "$Q" --attribute-names QueueArn --query Attributes.QueueArn --output text)
aws events put-rule --event-bus-name payments-development --name payments-local-inspect \
  --event-pattern '{"source":["payments.api"],"detail-type":["PaymentReceived"]}'
aws events put-targets --event-bus-name payments-development --rule payments-local-inspect --targets "Id=queue,Arn=$QARN"
```

Then post a payment and read the event EventBridge delivered:

```bash
sam build
sam local start-api --env-vars env.local.json
curl -X POST -H 'Content-Type: application/json' -d '{"amount": 100, "currency": "USD"}' \
  http://127.0.0.1:3000/payments
aws sqs receive-message --queue-url "$Q" --query 'Messages[].Body' --output text
```

(These `aws` commands hit the emulator because the `default` profile sets
`endpoint_url = http://localhost:4566`.) The processor Lambda is not triggered locally; test it
with `sam local invoke PaymentsProcessorFunction -e events/payment_received.json`.

The function is built for `x86_64` so `sam local` runs on an x86_64 machine without QEMU. Re-run
`sam build` after changing code, and restart `sam local start-api` after changing the template.

## Deploy

```bash
sam build
sam deploy                              # development
sam deploy --config-env production      # production
```

The `PaymentsEndpoint` output is the URL. Post a payment, then watch the subscriber receive it:

```bash
curl -X POST -H 'Content-Type: application/json' -d '{"amount": 100, "currency": "USD"}' \
  "https://<api-id>.execute-api.us-east-1.amazonaws.com/development/payments"
aws logs tail /aws/lambda/payments-processor-development --follow
```

## Remove

```bash
sam delete --stack-name payments-lambda-development
```
