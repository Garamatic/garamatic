# Worksheet: third-party model egress

## Session
date: 2026-12-14
branch: main
services: agentic-service (config, llm_adapter, agent, new egress module)

## Done

T-22 was the last Open threat and had been carried as "a decision, not a defect".
Half of it was code after all: the provider defaulted to `openai`, so an unset
variable sent ticket text to a hosted model, and nothing minimised what left.

- **VULN-56 (Medium, 5.3; T-22 Open → Partial)** — new
  `agentic_service/egress.py`:
  - `llm_provider` now defaults to `llamacpp`; absence of configuration can no
    longer mean "third party".
  - `assert_egress_allowed` refuses `openai`/`openrouter` unless
    `ALLOW_THIRD_PARTY_LLM=1`, and is called from both entry points
    (`validate_llm_config` → 503 in both chat handlers, and `build_llm` so a
    direct caller cannot bypass it).
  - `redact_messages` replaces emails, phone numbers and IBANs in message
    content **and** tool-call arguments when the provider is hosted. The
    checkpoint keeps the real values; local providers are never redacted.
- `create_agent` applies the guarantee at the single node every model call
  passes through, so both `ainvoke` and `astream` are covered by one change.
- `tests/test_egress.py` (27 tests): classification, both refusals, the
  acknowledgement, all three identifier types, the operational text that must
  survive, and an end-to-end model call proving a hosted model never sees the
  address while a local one does.
- Wired `ALLOW_THIRD_PARTY_LLM` / `REDACT_PII_FOR_THIRD_PARTY` through all three
  agentic services in `demo/docker-compose.yml` (defaulting to `0` / `1`) and
  documented them in `.env.example`; the old compose comment that explained how
  to switch to OpenRouter without an acknowledgement was false and is replaced.

Files changed: `agentic-service/src/agentic_service/{egress.py,config.py,llm_adapter.py,agent.py}`,
`agentic-service/tests/test_egress.py`, `demo/docker-compose.yml`, `.env.example`,
`security-review/{findings-register.md,threat-model/README.md,README.md,report/report.md,proofs/scorecard.sh}`,
`bin/risk-matrix.py`.

## Decisions

- **Fail closed on the acknowledgement, not on the provider.** Refusing to start
  with `LLM_PROVIDER=openai` at all would have made the option unusable and
  pushed operators to edit code. A named flag makes it a recorded decision.
- **Redact tool-call arguments too.** The first instinct was message content
  only, but `get_customer_context("habitant@desgoffe.be")` puts the address in
  the request just as plainly. The checkpoint keeps the original, so replay
  against our own services is unaffected.
- **Do not redact for local providers.** The model runs inside the boundary;
  minimising there would only make answers worse.
- **T-22 stays Partial.** A DPA is a contractual act, not something code can
  verify. Recording that is more useful than claiming the threat is closed.

## Next

- If a hosted provider is ever enabled for real: name the processor, the DPA
  reference and the retention period in `demo/docs/`, and keep
  `REDACT_PII_FOR_THIRD_PARTY=1`.
- VULN-01 still needs the owner: revoke the key, then `just sec-rewrite-plan`.
- T-40 residual needs a malware scanner deployed; `ForwardedHeaders:KnownProxies`
  still needs the tunnel proxy named.

## Addendum — VULN-17 (T-13), the row that measured the wrong string

While checking what else was still Partial, VULN-17 turned out to be closed on
appearance only: its row grepped for `:latest`, which had already reached zero
while **33 image references still moved** — `nginx:alpine`, `odoo:17.0`,
`rabbitmq:3-management-alpine`, `postgres:15-alpine`, `llama.cpp:server`, and
every `FROM mcr.microsoft.com/dotnet/sdk:10.0` in nine Dockerfiles.

- **`bin/pin-images.py`** resolves every compose `image:` and Dockerfile `FROM`
  to its **index** digest (so one reference still covers every architecture and
  VULN-19 is not reopened). `--check` is offline and is the gate; `--refresh`
  re-resolves deliberately.
- 33 references pinned across 11 files: two compose files plus nine Dockerfiles
  in seven repositories.
- Scorecard row replaced: it now delegates to the checker, so the row and the
  gate cannot disagree. Mutations — unpin one compose image, unpin one
  Dockerfile base — each open it with the file and reference named.
- `just pin-images` / `just pin-images-check`, and `--check` added to `just sec`
  alongside the register and threat-model checkers.
- Verified the pin does not break anything: `docker compose config` on both
  files, `docker compose build portal` with a digest-pinned `FROM`, and
  `docker pull mailhog@sha256:…` all succeed.
- `.gitmodules` carries no `branch =` entry — that half of the original finding
  had been fixed earlier without the record being updated. T-13 → **Fixed**.
