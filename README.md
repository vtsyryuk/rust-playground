# Rust Liquidity Hub Playground

[![CI](https://github.com/vtsyryuk/rust-playground/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/ci.yml)
[![Coverage](https://github.com/vtsyryuk/rust-playground/actions/workflows/coverage.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/coverage.yml)
[![CodeQL](https://github.com/vtsyryuk/rust-playground/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/codeql.yml)
[![SonarCloud](https://github.com/vtsyryuk/rust-playground/actions/workflows/sonarcloud.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/sonarcloud.yml)
[![Rust Security](https://github.com/vtsyryuk/rust-playground/actions/workflows/security.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/security.yml)
[![Dependency Review](https://github.com/vtsyryuk/rust-playground/actions/workflows/dependency-review.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/dependency-review.yml)
[![Dependency Submission](https://github.com/vtsyryuk/rust-playground/actions/workflows/dependency-submission.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/dependency-submission.yml)
[![CD](https://github.com/vtsyryuk/rust-playground/actions/workflows/cd.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/cd.yml)
[![Publish](https://github.com/vtsyryuk/rust-playground/actions/workflows/publish.yml/badge.svg)](https://github.com/vtsyryuk/rust-playground/actions/workflows/publish.yml)
[![Cloud E2E](https://github.com/vtsyryuk/rust-playground/actions/workflows/cloud-e2e.yml/badge.svg?branch=main)](https://github.com/vtsyryuk/rust-playground/actions/workflows/cloud-e2e.yml)

This repository is a learning project for building a low-latency Rust microservice for an equities cash trading platform.

The service acts as a liquidity hub:

- receives risk appetite from a central risk book
- consumes market data ticks
- consumes analytics/fair-value signals from kdb or a mocked analytics feed
- makes quote/hold decisions
- publishes decisions through a Chronicle-style low-latency transport
- exposes an operational path for build, test, deploy, logging, and OpenTelemetry

The current code is intentionally small. The hot path is in `liquidity-hub-core`, with no async runtime, no network code, and no logging.

## CI Status

| Check | What it verifies |
| --- | --- |
| CI | Formatting, Clippy, workspace tests, release binary, actual startup/admin/shutdown and Docker build |
| Coverage | LCOV from workspace tests with `cargo-llvm-cov` |
| SonarCloud | Actions analysis imports LCOV and waits for the Sonar way quality gate |
| Cloud E2E | Actual deployed `/health`, `/ready` tick count, and unknown-route behavior; URL required |

## Project Links

- [SonarCloud project](https://sonarcloud.io/project/overview?id=vtsyryuk_rust-playground)
- [Verified SonarCloud run](https://github.com/vtsyryuk/rust-playground/actions/runs/42792995545)
- [Build/test CI](https://github.com/vtsyryuk/rust-playground/actions/workflows/ci.yml)
- [Cloud E2E workflow](https://github.com/vtsyryuk/rust-playground/actions/workflows/cloud-e2e.yml)
- [Render Blueprint](render.yaml), [container](Dockerfile), and [Kubernetes manifest](deploy/k8s/liquidity-hub.yaml)

**Cloud deployment required:** no `CLOUD_BASE_URL` is configured and no hosted demo is verified. Earlier successful Cloud E2E runs only printed a missing-URL notice; they were not cloud verification. A manual run now requires a real URL, and unconfigured scheduled checks are skipped.

## Requirements

- Rust stable and Cargo; dependencies are pinned by `Cargo.lock`.
- `llvm-tools-preview` and `cargo-llvm-cov` for coverage.
- Docker for the container path; Kubernetes access only for the optional Kubernetes deployment.

## Demo Deployment

The demo is a CLI/API liquidity-hub replay using mock risk, analytics and market ticks. Its admin interface provides `/health` and `/ready`; it does not include a browser UI. It has no live exchange, kdb+ or Chronicle Enterprise connection.

```bash
cargo run -p liquidity-hub-app -- --ticks 100
cargo run -p liquidity-hub-app -- --ticks 100 --serve-admin --port 8080
```

Keep the second command running in one terminal, then use another:

```bash
curl http://localhost:8080/health  # ok
curl http://localhost:8080/ready  # processed=100
```

### Cloud Deployment — User Setup Needed

1. Create a Render Blueprint from [render.yaml](render.yaml), or deploy the provided image/manifest to your own cloud.
2. Keep `LH_SERVE_ADMIN=true` and `LH_TICKS=100` for the supplied demo checks.
3. Set GitHub repository variable `CLOUD_BASE_URL` to the actual deployed service URL.
4. Run **Cloud E2E**. A successful deployment-status event can also provide its `environment_url`.

The workflow waits for cold-start readiness, verifies `ok`, requires `processed=100`, and checks that an unknown route returns 404. If your deployment intentionally uses another tick count, set `CLOUD_EXPECTED_TICKS` to that positive count. This is an API end-to-end smoke test; it does not claim to verify a browser UI or a live trading integration.

```bash
CLOUD_BASE_URL=https://your-actual-service.example CLOUD_EXPECTED_TICKS=100 python3 .github/scripts/cloud-e2e.py
```

A Render deployment requires connecting the Blueprint in your hosting account. Kubernetes deployment requires `KUBE_CONFIG` and explicit manual `deploy_kubernetes=true`; image publication by itself does not create a cloud service. See [CI/CD operations](docs/cicd.md).

## Architecture

```mermaid
flowchart LR
    Risk["Central Risk Book"] --> RiskAdapter["Risk Adapter"]
    Kdb["kdb+/Analytics"] --> AnalyticsAdapter["Analytics Adapter"]
    Md["Market Data Feed"] --> MdAdapter["Market Data Adapter"]

    RiskAdapter --> Ingress["Chronicle Queue / Mock Queue"]
    AnalyticsAdapter --> Ingress
    MdAdapter --> Ingress

    Ingress --> Hub["Liquidity Hub Core"]
    Hub --> Decisions["Decision Queue"]
    Decisions --> Oms["OMS / Smart Order Router"]

    Hub --> Logs["Async JSON Logs"]
    Hub --> Otel["OpenTelemetry Metrics/Traces"]
```

## Design Principles

For a target of a few microseconds per decision, the architecture should separate the hot path from the operational shell.

The hot path should:

- use fixed-size integer prices and quantities, not floating point
- avoid allocation while processing each tick
- avoid logging per tick unless sampled or written to an async queue
- avoid `.await` inside the decision function
- keep state local to the thread where possible
- use structs and enums for explicit domain modeling
- use Chronicle Queue, shared memory, Aeron, or kernel-bypass networking for real low-latency boundaries

The operational shell can use:

- Tokio for lifecycle, admin tasks, signal handling, and slower IO
- OpenTelemetry for metrics and traces
- structured JSON logs with non-blocking writers
- Kubernetes for normal cloud deployment
- dedicated bare-metal or tuned compute for true microsecond production latency

Cloud Kubernetes is useful for development, integration, replay, and control-plane services. For the actual few-microsecond trading path, expect CPU pinning, tuned Linux, careful NIC/interrupt placement, and usually colocated bare metal.

## Workspace

- `crates/liquidity-hub-core`: pure decision engine and Rust basics playground
- `crates/chronicle-transport`: mock Chronicle-style queue traits and future Chronicle Enterprise adapter boundary
- `crates/liquidity-hub-app`: runnable mock service
- `docs/architecture.md`: deeper design notes
- `docs/rust-learning-path.md`: Rust concepts taught through this project
- `docs/observability.md`: logging and OpenTelemetry guidance
- `docs/cicd.md`: CI/CD publishing and deployment notes
- `deploy/k8s`: Kubernetes deployment skeleton
- `render.yaml`: Render Blueprint for a simple cloud health-check deployment
- `.github/workflows/ci.yml`: build and test pipeline

## Commands

Install Rust from [rustup.rs](https://rustup.rs), then run:

```bash
cargo fmt
cargo test
cargo run -p liquidity-hub-app -- --ticks 100
```

Useful release checks:

```bash
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release --workspace
```

Run the cloud-style health endpoint locally:

```bash
LH_SERVE_ADMIN=true RUST_LOG=info cargo run -p liquidity-hub-app -- --ticks 100
curl http://localhost:8080/health
curl http://localhost:8080/ready
```

## CI/CD

GitHub Actions are configured with:

- `.github/workflows/ci.yml`: format, clippy, tests, release build, and Docker build check
- `.github/workflows/actions.yml`: actionlint validation for workflow files
- `.github/workflows/coverage.yml`: LCOV coverage with `cargo-llvm-cov`
- `.github/workflows/codeql.yml`: Rust CodeQL analysis with SARIF results uploaded as workflow artifacts
- `.github/workflows/sonarcloud.yml`: SonarCloud analysis with LCOV import and an enforced quality gate; `SONAR_ENABLED=true` is active
- `.github/workflows/security.yml`: RustSec audit and cargo-deny policy checks
- `.github/workflows/dependency-review.yml`: dependency review for pull requests
- `.github/workflows/dependency-submission.yml`: Cargo dependency snapshot submission to GitHub's dependency graph
- `.github/workflows/cd.yml`: publish image to GitHub Container Registry on `main` and `v*` tags
- `.github/workflows/publish.yml`: release/manual image publishing
- `.github/workflows/cloud-e2e.yml`: cloud health checks against `CLOUD_BASE_URL`
- optional manual Kubernetes deploy using repository secret `KUBE_CONFIG`

See `docs/cicd.md` for operating notes.

Published images use:

```text
ghcr.io/<owner>/<repo>/liquidity-hub:<git-sha>
```

### Build Artifacts

- Release binary: `target/release/liquidity-hub-app`
- Docker image: `ghcr.io/vtsyryuk/rust-playground/liquidity-hub:<git-sha>`
- Coverage LCOV: `target/coverage/lcov.info`
- Local logs: `logs/liquidity-hub.jsonl`
- Kubernetes manifest: `deploy/k8s/liquidity-hub.yaml`
- Render Blueprint: `render.yaml`

### Quality Gates

- Formatting: `cargo fmt --all -- --check`
- Linting: `cargo clippy --workspace --all-targets -- -D warnings`
- Tests: `cargo test --workspace --locked`
- Coverage: `cargo llvm-cov --workspace --locked --lcov --output-path target/coverage/lcov.info`
- Audit: RustSec through `.github/workflows/security.yml`
- Policy: cargo-deny through `deny.toml`
- Static analysis: CodeQL SARIF artifacts and SonarCloud

## Chronicle Integration

Chronicle Queue Enterprise currently advertises native Rust support, and Chronicle publishes Rust API docs for queue builders, appenders, and tailers. This repo keeps Chronicle behind `EventSink` and `EventSource` traits so local learning and tests work without a commercial dependency.

Production integration should implement:

- `EventSink` using a Chronicle `ExcerptAppender`
- `EventSource` using a Chronicle `ExcerptTailer`
- binary serialization compatible with the rest of your platform
- one queue per traffic class: risk, analytics, market data, decisions, audit

## Latency Roadmap

1. Start with correctness: domain types, deterministic tests, replayable events.
2. Remove avoidable allocations from the tick path.
3. Add criterion benchmarks around `LiquidityEngine::on_tick`.
4. Replace JSON mock serialization with a fixed binary layout.
5. Add Chronicle Enterprise adapter.
6. Pin hub thread to a CPU and isolate it from async/admin work.
7. Add percentile latency histograms and replay tests.
8. Tune OS, CPU governor, IRQ affinity, NUMA placement, and container settings.

## SonarCloud

GitHub Actions owns analysis; Automatic Analysis is disabled and the SonarCloud primary branch is aligned to `main`. See [the SonarCloud setup guide](.github/SONARCLOUD.md) for coverage, activation and quality-gate behavior.

## Versioned native releases

Release **0.1.0** is available from [GitHub Releases](https://github.com/vtsyryuk/rust-playground/releases/tag/v0.1.0). Download `rust-playground-0.1.0-linux-x86_64.tar.gz` and `SHA256SUMS`, then verify with `sha256sum -c SHA256SUMS` before extracting.

The archive contains runnable `bin/` executables, the source version, and `BUILD-INFO.txt` with the exact source commit. Binaries target **Linux x86_64, glibc 2.35 or newer (Ubuntu 22.04 baseline)**; they are not Windows/macOS executables. Repository access is required for private release assets.

The Release binaries workflow builds and smoke-tests the extracted archive on PRs. Publishing a `v<VERSION>` GitHub release attaches the verified archive and checksums. Manual runs validate by default; `publish` requires an existing release at the exact verified commit. Update `VERSION` before releasing; published assets are never overwritten.

Run `./bin/liquidity-hub-app --ticks 3` for a local smoke test or `./bin/liquidity-hub-app --ticks 100 --serve-admin --port 8080` for deployment testing. The existing Publish/CD workflows also publish a version-tagged container: `ghcr.io/vtsyryuk/rust-playground/liquidity-hub:v0.1.0`. Container publication does not deploy a cloud service.
