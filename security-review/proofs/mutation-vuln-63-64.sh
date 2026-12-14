#!/usr/bin/env bash
# Mutation log for VULN-63 / VULN-64 — 2026-12-14.
#
# Each defect is reintroduced, the guard must fail, then the tree is restored from a
# backup and verified byte-identical. Run from the meta-repo root:
#   bash security-review/proofs/mutation-vuln-63-64.sh
#
# `git checkout -- <file>` is deliberately not used: it restores HEAD, and the change
# under test is the working tree, so using it once deleted the fix being measured.
set -u

cd "$(dirname "$0")/../.." || exit 1

T=mailing-service/src/MailingService/Services/EmailTemplateService.cs
E=mailing-service/src/MailingService/Services/EmailService.cs
S=mailing-service/src/MailingService/Security/SharedToken.cs
P=mailing-service/src/MailingService/Program.cs
C=demo/docker-compose.yml

BAK=$(mktemp -d)
cp "$T" "$BAK/T"; cp "$E" "$BAK/E"; cp "$S" "$BAK/S"; cp "$P" "$BAK/P"; cp "$C" "$BAK/C"
trap 'cp "$BAK/T" "$T"; cp "$BAK/E" "$E"; cp "$BAK/S" "$S"; cp "$BAK/P" "$P"; cp "$BAK/C" "$C"; rm -rf "$BAK"' EXIT

suite() { ( cd mailing-service && dotnet test tests/MailingService.Tests/MailingService.Tests.csproj --nologo 2>&1 \
          | grep -E '^(Passed!|Failed!)' | sed 's/^/        /' ); }
chk()  { python3 bin/check-mail-template-escaping.py 2>&1 | sed 's/^/        /'
         python3 bin/check-mail-send-auth.py 2>&1 | sed 's/^/        /'; }

echo "# Mutation log for VULN-63 / VULN-64 — $(date -u +%Y-%m-%d)"
echo
echo "M0  baseline"
suite; chk

echo
echo "M1  EmailTemplateService: the encode binding for 'priority' removed"
python3 - "$T" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("        priority = HtmlEncoder.Default.Encode(priority ?? string.Empty);\n", "", 1)
p.write_text(s)
PY
suite; chk; cp "$BAK/T" "$T"

echo
echo "M2  a new builder whose parameter is never encoded"
python3 - "$T" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace(
    "    public string BuildTicketAssignedTemplate(",
    '    public string BuildReminderTemplate(string note)\n    {\n        return $"<p>{note}</p>";\n    }\n\n    public string BuildTicketAssignedTemplate(',
    1,
)
p.write_text(s)
PY
suite; chk; cp "$BAK/T" "$T"

echo
echo "M3  EmailService: the CR/LF check removed"
python3 - "$E" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace(
    '        if (HasControlCharacters(toEmail) || HasControlCharacters(subject))\n'
    '            return "recipient or subject contains a control character";\n',
    "", 1,
)
p.write_text(s)
PY
suite; chk; cp "$BAK/E" "$E"

echo
echo "M4  SharedToken: an unset variable is accepted"
python3 - "$S" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("        if (expected.Length == 0)\n            return false;",
              "        if (expected.Length == 0)\n            return true;", 1)
p.write_text(s)
PY
suite; chk; cp "$BAK/S" "$S"

echo
echo "M5  Program.cs: the /send route without its token check"
python3 - "$P" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace(
    '    if (!SharedToken.Matches(context, "MAILING_SEND_TOKEN"))\n'
    '    {\n'
    '        return Results.Json(new { status = "unauthorized" }, statusCode: 401);\n'
    '    }\n\n',
    "", 1,
)
p.write_text(s)
PY
chk; cp "$BAK/P" "$P"

echo
echo "M6  compose: MAILING_SEND_TOKEN made optional (\`:-''\` instead of \`:?\`)"
python3 - "$C" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("MAILING_SEND_TOKEN:?MAILING_SEND_TOKEN must be set",
              'MAILING_SEND_TOKEN:-""', 1)
p.write_text(s)
PY
chk; cp "$BAK/C" "$C"

echo
echo "# Notes on what each mutation proves, read from this transcript:"
echo "#   M1 flips both the suite and the checker: removing one parameter's encoding is"
echo "#      visible to a test that pushes its payload through every parameter."
echo "#   M2 flips only the checker. A builder that has no test yet is exactly what a"
echo "#      structural check is for; the suite covers the seven builders that exist."
echo "#   M3/M4 flip the suite (address guard, token helper). M5/M6 need no test: the"
echo "#      guard is wiring, and the checker reads the route and the compose files."
echo
echo "R   restored"
suite; chk
cmp "$T" "$BAK/T" && cmp "$E" "$BAK/E" && cmp "$S" "$BAK/S" \
  && cmp "$P" "$BAK/P" && cmp "$C" "$BAK/C" \
  && echo "        tree restored byte-identical"
