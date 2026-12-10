terraform {
  backend "s3" {
    bucket       = "devops-assessment-432992901837-ap-southeast-2-tfstate"
    key          = "staging/terraform.tfstate"
    region       = "ap-southeast-2"
    encrypt      = true
    use_lockfile = true
  }
}
