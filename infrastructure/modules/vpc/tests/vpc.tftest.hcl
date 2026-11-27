# Unit tests for the vpc module. The AWS provider is mocked: no credentials needed, nothing is
# created. Run from modules/vpc: terraform init && terraform test

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c", "us-east-1d"]
    }
  }
}

variables {
  name     = "test"
  vpc_cidr = "10.0.0.0/16"
}

run "database_subnets_are_planned_from_the_start_of_the_range" {
  command = plan

  variables {
    az_count = 3
  }

  assert {
    condition     = local.database_subnet_cidrs == ["10.0.0.0/20", "10.0.16.0/20", "10.0.32.0/20"]
    error_message = "Database subnets must be /20s from the start of the range."
  }
}

run "subnets_span_distinct_zones" {
  command = plan

  variables {
    az_count = 3
  }

  assert {
    condition     = length(toset([for s in aws_subnet.database : s.availability_zone])) == 3
    error_message = "Each database subnet must be in its own availability zone."
  }

  assert {
    condition     = join(",", local.azs) == "us-east-1a,us-east-1b,us-east-1c"
    error_message = "Zones must be picked in a stable (sorted) order."
  }
}

run "database_subnets_are_private" {
  # Applied against the mock: the route table's routes are only known after apply.

  assert {
    condition     = alltrue([for s in aws_subnet.database : !s.map_public_ip_on_launch])
    error_message = "Database subnets must not assign public IPs."
  }

  assert {
    condition     = length(aws_route_table.database.route) == 0
    error_message = "Database subnets must have no route out of the VPC."
  }
}

run "dns_is_enabled" {
  command = plan

  assert {
    condition     = aws_vpc.this.enable_dns_hostnames && aws_vpc.this.enable_dns_support
    error_message = "The cluster endpoints need DNS inside the VPC."
  }
}

run "rejects_one_zone" {
  command = plan

  variables {
    az_count = 1
  }

  expect_failures = [var.az_count]
}

run "rejects_small_vpc" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/24"
  }

  expect_failures = [var.vpc_cidr]
}

run "rejects_more_zones_than_the_region_has" {
  command = plan

  variables {
    az_count = 3
  }

  override_data {
    target = data.aws_availability_zones.available
    values = {
      names = ["us-east-1a", "us-east-1b"]
    }
  }

  expect_failures = [aws_vpc.this]
}
