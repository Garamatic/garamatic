#!/bin/sh
# Fail loudly when a required runtime secret is missing.
#
# nginx's envsubst step only substitutes variables that are *set*, so an unset
# ${PORTAL_SECRET} survives into default.conf as a literal, which nginx
# then rejects with the unhelpful `unknown "portal_secret" variable`.
# Checking first turns a cryptic crash-loop into a one-line diagnosis.
set -eu
missing=""
for var in PORTAL_SECRET; do
    eval "value=\${$var:-}"
    [ -n "$value" ] || missing="$missing $var"
done
if [ -n "$missing" ]; then
    echo "portal: missing required environment variable(s):$missing" >&2
    echo "portal: set them at run time, e.g. docker run -e PORTAL_SECRET=... " >&2
    echo "portal: (the demo stack generates them with 'make secrets')" >&2
    exit 1
fi
