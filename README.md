# Publish/Subscribe Pattern on AWS

A payments service built on the **publish/subscribe** pattern with Amazon EventBridge, plus the
Aurora PostgreSQL infrastructure it is meant to grow into, and the CI/CD that deploys it.

- **`lambdas/`** — the pub/sub application: an HTTP API publishes payment events to EventBridge,
  and a subscriber Lambda consumes them. Built and deployed with **AWS SAM**.
- **`infrastructure/`** — one Aurora PostgreSQL Serverless v2 cluster per environment in a
  private VPC. Built with **Terraform**.
- **`aws_role/`** — the GitHub OIDC provider and IAM role that GitHub Actions uses to run the
  Terraform in `infrastructure/`. Built with **Terraform**.
- **`.github/workflows/`** — tests on every push, and manual Terraform plan/apply/destroy.

## Architecture

```
                        ┌──────────────────────────── lambdas/ (AWS SAM) ─────────────────────────────┐
                        │                                                                              │
  client ── POST /payments ──▶ API Gateway ──▶ payments-<stage>    ──PutEvents──▶ EventBridge bus       │
                        │      (HTTP API)      Lambda (publisher)                 payments-<stage>      │
                        │                                                              │               │
                        │                                     rule: source = payments.api,             │
                        │                                           detail-type = PaymentReceived      │
                        │                                                              ▼               │
                        │                                          payments-processor-<stage>          │
                        │                                          Lambda (subscriber)                 │
                        │                                                              │ fails after   │
                        │                                                              ▼ 5 retries/1 h │
                        │                                          SQS dead-letter queue               │
                        └──────────────────────────────────────────────────────────────────────────────┘

                        ┌─────────────────────────── infrastructure/ (Terraform) ─────────────────────┐
                        │  VPC (private subnets only, no internet route)                               │
                        │    └─ Aurora PostgreSQL Serverless v2  aurora-pg-<stage>                     │
                        │         KMS encryption · password in Secrets Manager · TLS · IAM auth        │
                        └──────────────────────────────────────────────────────────────────────────────┘
```

The two parts are **independent today**: the Lambdas do not run in the database VPC and do not
connect to Aurora. A natural next step is for a subscriber to persist payments in Aurora, which
requires running it inside the VPC and allowing its security group through
`allowed_security_group_ids`.

### Why publish/subscribe

The payments API only validates the request and publishes a `PaymentReceived` event; it does not
know who consumes it. Any number of subscribers can be added (each EventBridge rule gets its own
copy of every matching event) without touching the publisher, and a slow or failing subscriber
never slows down or breaks the API: EventBridge retries delivery and moves events that keep
failing to a dead-letter queue.

### Event contract

```json
{
  "source": "payments.api",
  "detail-type": "PaymentReceived",
  "detail": { "amount": 100, "currency": "USD" }
}
```

`detail` is the JSON object posted to `/payments`.

## Environments

Every component is deployed once per stage: `development`, `staging`, `production`.

| Component              | How the stage is chosen                         | Names                              |
|------------------------|-------------------------------------------------|------------------------------------|
| Lambdas (SAM)          | `Stage` parameter (`samconfig.toml` per stage)  | `payments-<stage>`, `payments-processor-<stage>`, bus `payments-<stage>` |
| Aurora (Terraform)     | Terraform workspace                             | `aurora-pg-<stage>`                |

Default region is `us-east-1`.

## Repository layout

```
.
├── README.md                        this file
├── lambdas/                         pub/sub application (AWS SAM)        → lambdas/README.md
│   ├── template.yaml                API, Lambdas, event bus, rule, DLQ, log groups
│   ├── samconfig.toml               deploy settings per stage
│   ├── env.local.json               settings for `sam local` against a local AWS emulator
│   ├── src/payments/                publisher: POST /payments → PaymentReceived
│   ├── src/payments_processor/      subscriber: handles PaymentReceived
│   ├── events/                      sample API Gateway and EventBridge events
│   └── tests/                       unit tests (EventBridge mocked)
├── infrastructure/                  Aurora PostgreSQL (Terraform)         → infrastructure/README.md
│   ├── main.tf, stage.tf, ...       root module: workspace → stage, per-stage settings
│   ├── modules/vpc/                 private VPC for the database
│   ├── modules/aurora/              cluster, instances, KMS, security group, logs
│   ├── scripts/                     state bucket bootstrap, init, run
│   └── tests/                       terraform test (mocked AWS), script tests
├── aws_role/                        GitHub OIDC provider + Terraform IAM role
└── .github/workflows/
    ├── tests.yml                    fmt, validate, terraform test, ShellCheck, script tests
    └── infrastructure.yml           manual plan/apply/destroy of infrastructure/ per environment
```

## Prerequisites

- AWS CLI v2 and an AWS account
- [AWS SAM CLI](https://docs.aws.amazon.com/serverless-application-model/) for `lambdas/`
  (`uv tool install aws-sam-cli` or `pipx install aws-sam-cli`)
- Terraform >= 1.10 for `infrastructure/` and `aws_role/`
- Python 3.12 and Docker for local Lambda runs
- Optional: a local AWS emulator on port 4566 (floci or LocalStack) for testing without AWS

## Quick start

### Payments pub/sub (`lambdas/`)

```bash
cd lambdas
python3 -m unittest discover -s tests -v      # unit tests, no AWS
sam build
sam deploy                                    # development; --config-env production for production
curl -X POST -H 'Content-Type: application/json' -d '{"amount": 100, "currency": "USD"}' \
  "<PaymentsEndpoint output>"
aws logs tail /aws/lambda/payments-processor-development --follow   # see the subscriber receive it
```

See [lambdas/README.md](lambdas/README.md) for the API responses and for running the whole flow
locally against an AWS emulator.

### Aurora PostgreSQL (`infrastructure/`)

```bash
cd infrastructure
cp .env.example .env                                  # set the Terraform state bucket(s)
ENVIRONMENT=development ./scripts/bootstrap-state-bucket.sh
ENVIRONMENT=development ./scripts/terraform-run.sh plan
ENVIRONMENT=development ./scripts/terraform-run.sh apply
```

See [infrastructure/README.md](infrastructure/README.md) for per-environment sizing, connecting
to the cluster, upgrades and teardown.

## Testing

| What                          | Command (from the repository root)                                  | Needs AWS |
|-------------------------------|---------------------------------------------------------------------|-----------|
| Lambda handlers               | `python3 -m unittest discover -s lambdas/tests -v`                  | no        |
| SAM template                  | `cd lambdas && sam validate --lint`                                 | no        |
| Terraform stage wiring        | `cd infrastructure && terraform init -backend=false && terraform test` | no     |
| Aurora / VPC modules          | `cd infrastructure/modules/<aurora\|vpc> && terraform init && terraform test` | no |
| IAM role                      | `cd aws_role && terraform init -backend=false && terraform test`    | no        |
| State scripts                 | `bash infrastructure/tests/scripts.test.sh`                         | no        |

## CI/CD

| Workflow                 | Trigger                    | What it does                                                        |
|--------------------------|----------------------------|---------------------------------------------------------------------|
| **Tests**                | every push and pull request | `terraform fmt`/`validate`/`test` for `aws_role/` and `infrastructure/`, ShellCheck and script tests |
| **Infrastructure**       | manual, `main` only        | Terraform `plan`, `apply` or `destroy` of `infrastructure/` for one environment, assuming the `aws_role/` IAM role through GitHub OIDC (no stored AWS keys) |

The `lambdas/` tests and deployments are not part of CI yet; they run from a workstation with
`sam`.

## Security notes

- No long-lived AWS keys in CI: GitHub Actions assumes an IAM role through OIDC.
- The database has no public endpoint; its master password is generated and rotated by RDS in
  Secrets Manager and never stored in Terraform state.
- The payments Lambda may only `PutEvents` to its own bus, and the subscriber logs event metadata
  only, never payment values.
- `.env`, `*.tfvars` and Terraform state are git-ignored.
