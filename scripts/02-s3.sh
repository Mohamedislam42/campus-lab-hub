#!/usr/bin/env bash
# 02-s3.sh - private, versioned, encrypted S3 bucket for calibration certificates (R5).
#
# Inputs:   BUCKET (optional) - defaults to campus-lab-hub-certs-<account>-<random>
# Expected: bucket exists with Block Public Access (all four settings on), versioning
#           Enabled and SSE-S3 default encryption; name saved to state.env as S3_BUCKET.

source "$(dirname "$0")/lib.sh"
check_aws

if [ -z "${S3_BUCKET:-}" ]; then
  ACCOUNT=$("$AWS" sts get-caller-identity --query Account --output text)
  S3_BUCKET="${BUCKET:-${PROJECT}-certs-${ACCOUNT}-$(date +%s | tail -c 6)}"
  log "Creating bucket $S3_BUCKET"
  # us-east-1 must NOT pass a LocationConstraint
  if [ "$AWS_DEFAULT_REGION" = "us-east-1" ]; then
    "$AWS" s3api create-bucket --bucket "$S3_BUCKET" >/dev/null
  else
    "$AWS" s3api create-bucket --bucket "$S3_BUCKET" \
      --create-bucket-configuration "LocationConstraint=$AWS_DEFAULT_REGION" >/dev/null
  fi
  save S3_BUCKET "$S3_BUCKET"
fi

log "Block Public Access: all four settings on"
"$AWS" s3api put-public-access-block --bucket "$S3_BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

log "Versioning: Enabled"
"$AWS" s3api put-bucket-versioning --bucket "$S3_BUCKET" --versioning-configuration Status=Enabled

log "Default encryption: SSE-S3 (AES256)"
"$AWS" s3api put-bucket-encryption --bucket "$S3_BUCKET" --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

"$AWS" s3api get-bucket-versioning --bucket "$S3_BUCKET"
"$AWS" s3api get-public-access-block --bucket "$S3_BUCKET"
