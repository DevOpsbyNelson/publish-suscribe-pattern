# Lambdas (AWS SAM)

Python 3.12 payments Lambda triggered by an Amazon API Gateway **HTTP API** on `POST /payments`,
deployed with [AWS SAM](https://docs.aws.amazon.com/serverless-application-model/)
(CloudFormation under the hood).

```
template.yaml            HTTP API + Lambda (PaymentsFunction, named payments-<stage>) + log group
samconfig.toml           deploy settings (default = development, --config-env production)
src/payments/app.py      handler for POST /payments
events/post_payment.json sample API Gateway event for local invokes
tests/test_app.py        unit tests (no AWS needed)
```

## API

`POST /payments` with a JSON body:

| Request                  | Response                                    |
|--------------------------|---------------------------------------------|
| Valid JSON body          | `201` `{"message": "success"}`              |
| Invalid JSON body        | `400` `{"error": "Body must be valid JSON"}` |
| Any other HTTP method    | `405` `{"error": "Method <METHOD> not allowed"}` |

Only `POST /payments` is routed by API Gateway; other paths and methods are rejected there with
`404` before reaching the function.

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
sam local invoke PaymentsFunction -e events/post_payment.json   # needs Docker
sam local start-api                 # needs Docker; serves http://127.0.0.1:3000
curl -X POST -H 'Content-Type: application/json' -d '{"amount": 100, "currency": "USD"}' \
  http://127.0.0.1:3000/payments
```

The function is built for `x86_64` so `sam local` runs on an x86_64 machine without QEMU. Re-run
`sam build` after changing code, and restart `sam local start-api` after changing the template.

## Deploy

```bash
sam build
sam deploy                              # development
sam deploy --config-env production      # production
```

The `PaymentsEndpoint` output is the URL:

```bash
curl -X POST -H 'Content-Type: application/json' -d '{"amount": 100, "currency": "USD"}' \
  "https://<api-id>.execute-api.us-east-1.amazonaws.com/development/payments"
```

## Remove

```bash
sam delete --stack-name payments-lambda-development
```
