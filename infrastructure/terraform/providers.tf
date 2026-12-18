provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]
  # Credentials come from an approved external AWS credential chain, never HCL.
  # No default_tags: importing must not silently retag existing resources.
}
