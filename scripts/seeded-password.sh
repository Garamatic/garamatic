#!/usr/bin/env bash
# Generate a password that satisfies the application's own Identity policy.
#
# Why this exists: `openssl rand -hex 16` produces 32 characters of [0-9a-f],
# which has no uppercase letter and no symbol. ASP.NET Identity rejects it, the
# seeder logs the failure per user and the demo ends up with *no accounts* while
# the seeder still reports success. Credentials must be generated against the
# policy the app enforces, not against a generic strength rule.
#
# Policy enforced in WebApplicationBuilderExtensions.cs:
#   RequiredLength 8, RequireUppercase, RequireLowercase, RequireDigit,
#   RequireNonAlphanumeric, RequiredUniqueChars 2.
#
# Output: 24 chars, guaranteed to contain one of each class, drawn from a
# base64url alphabet so the value is safe to paste into .env and shell.
set -euo pipefail

base="$(openssl rand -base64 36 | tr -d '\n=+/' | cut -c1-20)"
printf '%s' "${base}A9!z"
