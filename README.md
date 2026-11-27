# Aurora PostgreSQL on AWS with Terraform

One Aurora PostgreSQL (Serverless v2) cluster per environment — `development`, `staging`,
`production` — each in its own VPC, with Terraform state in S3 and tests that run without AWS.

```
aws_role/                      GitHub OIDC provider + IAM role that runs Terraform (apply once, locally)
infrastructure/
  versions.tf                  provider + S3 backend (S3-native locking, no DynamoDB)
  stage.tf                     workspace → stage; stage_guard rejects unknown workspaces
  variables.tf                 `stages` map: per-environment sizing, backups, protection
  main.tf / outputs.tf         wires modules/vpc + modules/aurora
  modules/vpc/                 VPC with private database subnets only (no internet route)
  modules/aurora/              cluster, instances, KMS, SG, parameter group, logs, monitoring
  scripts/                     bootstrap-state-bucket.sh, terraform-init.sh, terraform-run.sh
  tests/                       stages.tftest.hcl (mocked AWS), scripts.test.sh (fake CLIs)
.github/workflows/
  tests.yml                    fmt, validate, terraform test, script tests on every push/PR
  infrastructure.yml           manual plan/apply/destroy per environment (OIDC, main only)
```

## What each environment gets

|                        | development        | staging            | production                   |
|------------------------|--------------------|--------------------|------------------------------|
| Instances              | 1 (writer)         | 1 (writer)         | 2 (writer + reader, 2 AZs)   |
| Serverless v2 ACU      | 0 – 2 (auto-pause) | 0.5 – 4            | 0.5 – 8                      |
| VPC / zones            | 10.10.0.0/16, 2    | 10.20.0.0/16, 2    | 10.30.0.0/16, 3              |
| Backups                | 1 day              | 7 days             | 14 days + final snapshot     |
| Deletion protection    | off                | off                | **on**                       |
| Perf. Insights / EM    | off                | on / 60s           | on / 60s                     |
| Changes applied        | immediately        | immediately        | maintenance window           |

Edit the `stages` map in [infrastructure/variables.tf](infrastructure/variables.tf) to change these.

Every cluster has: storage + secret encryption with its own KMS key, a master password generated
and rotated by RDS in Secrets Manager (never in Terraform state), IAM database auth, TLS required
(`rds.force_ssl = 1`), no public access, ingress only on 5432 from its VPC plus whatever you add,
and PostgreSQL logs in CloudWatch with a set retention.

## Tests (no AWS needed)

```bash
cd infrastructure && terraform init -backend=false && terraform test     # stage wiring
cd infrastructure/modules/aurora && terraform init && terraform test     # cluster rules
cd infrastructure/modules/vpc && terraform init && terraform test        # network rules
cd aws_role && terraform init -backend=false && terraform test           # IAM role
bash infrastructure/tests/scripts.test.sh                                # state scripts
```

## First-time setup

1. **State bucket** — copy `infrastructure/.env.example` to `infrastructure/.env`, set a globally
   unique bucket name per environment (or the same bucket for all; each workspace has its own key),
   then once per bucket:

   ```bash
   cd infrastructure
   ENVIRONMENT=development ./scripts/bootstrap-state-bucket.sh
   ```

2. **Deploy from your machine**

   ```bash
   ENVIRONMENT=development ./scripts/terraform-run.sh plan
   ENVIRONMENT=development ./scripts/terraform-run.sh apply
   ENVIRONMENT=development ./scripts/terraform-run.sh output
   ```

   The script initialises the S3 backend for that environment, selects the matching workspace and
   refuses to run if they disagree. State lands at `env:/<environment>/<key>` in the bucket.

3. **Deploy from GitHub Actions** (optional)

   ```bash
   cd aws_role
   terraform init
   terraform apply -var github_repository=<owner>/<repo> -var state_bucket_name=<bucket>
   #   add -var create_oidc_provider=false if the account already has the GitHub OIDC provider
   ```

   Then in GitHub:
   - Repository secret `AWS_INFRA_ROLE_ARN` = the `infrastructure_role_arn` output.
   - Environments `development`, `staging`, `production`, each with secrets
     `REMOTE_STORAGE_AWS_S3_BUCKET`, `REMOTE_STORAGE_AWS_REGION`, `REMOTE_STORAGE_AWS_S3_KEY`.
     Add required reviewers on `production`.
   - Run **Infrastructure** from the Actions tab (plan → apply).

## Connecting

The cluster has no public endpoint. Connect from inside its VPC (Lambda, ECS, a bastion via SSM),
allowing that client's security group through `allowed_security_group_ids`, or from a peered
network through `allowed_cidr_blocks`.

```bash
PGPASSWORD="$(aws secretsmanager get-secret-value --secret-id "$(terraform output -raw master_user_secret_arn)" \
  --query SecretString --output text | jq -r .password)" \
  psql "host=$(terraform output -raw writer_endpoint) dbname=app user=dbadmin sslmode=require"
```

Use the master user only for administration; create per-application roles (ideally with IAM auth).

## Upgrading PostgreSQL

Versions are pinned (`engine_version`, auto minor upgrades off) so a plan never fights an upgrade
AWS made on its own. Check what's available, then bump development → staging → production:

```bash
aws rds describe-db-engine-versions --engine aurora-postgresql \
  --query 'DBEngineVersions[].EngineVersion' --output text
```

A major upgrade (e.g. 17 → 18) also changes the parameter group family; the module creates the new
group before deleting the old one. `allow_major_version_upgrade` is off, so turn it on in
[modules/aurora/main.tf](infrastructure/modules/aurora/main.tf) for that apply.

## Tearing down

Development and staging delete directly. Production first needs deletion protection off:

```bash
TF_VAR_disable_deletion_protection=true ENVIRONMENT=production ./scripts/terraform-run.sh apply
ENVIRONMENT=production ./scripts/terraform-run.sh destroy
```

(In GitHub: run **Infrastructure** with `apply` + *disable deletion protection*, then `destroy`.)
Production leaves a final snapshot named `aurora-pg-production-final`; delete it from the console
when no longer needed, otherwise a second destroy fails on the duplicate snapshot name.
