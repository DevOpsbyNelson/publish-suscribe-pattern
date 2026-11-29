# Lambdas (AWS SAM)

Python 3.12 Lambda (`hello`) triggered by an Amazon API Gateway **HTTP API**, deployed with
[AWS SAM](https://docs.aws.amazon.com/serverless-application-model/) (CloudFormation under the hood).

```
template.yaml          HTTP API + Lambda + log group
samconfig.toml         deploy settings (default = development, --config-env production)
src/hello/app.py       handler: GET /hello?name=..., POST /hello (JSON body)
events/get_hello.json  sample API Gateway event for local invokes
tests/test_app.py      unit tests (no AWS needed)
```

## Install SAM CLI

```bash
uv tool install aws-sam-cli    # or: pipx install aws-sam-cli
# Plain `pip install` fails on Ubuntu/Debian (PEP 668 "externally-managed-environment").
```

## Test

```bash
python3 -m unittest discover -s tests -v
sam validate --lint
sam local invoke HelloFunction -e events/get_hello.json   # needs Docker
sam local start-api                                        # http://127.0.0.1:3000/hello
```

## Deploy

```bash
sam build
sam deploy                              # development
sam deploy --config-env production      # production
```

The `HelloEndpoint` output is the URL:

```bash
curl "https://<api-id>.execute-api.us-east-1.amazonaws.com/development/hello?name=Nelson"
curl -X POST -H 'Content-Type: application/json' -d '{"a":1}' \
  "https://<api-id>.execute-api.us-east-1.amazonaws.com/development/hello"
```

## Remove

```bash
sam delete --stack-name hello-lambda-development
```
