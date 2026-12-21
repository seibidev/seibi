# Seibi

Seibi is an open-source command-line tool that will check cloud accounts against each provider's own well-architected framework and print what needs maintenance.

## Status

Pre-release. This repository holds the project foundations only. There are no checks and no installable release yet. Nothing here is ready to run against a cloud account.

See [ROADMAP.md](ROADMAP.md) for direction. It describes intent, not a commitment.

## How this is built

Seibi is written with AI coding assistants. A human maintainer reads and reviews every change before it merges, and every change must pass these gates as they land: tests against real services, linting, static analysis, dependency and vulnerability scanning, and a reproducible release build.

We say this plainly because Seibi runs with read access to your cloud accounts, and you should know how it was made. The assistants speed up the typing; they do not replace review, tests, or the security design. The test suite and the release workflow will live in this repository, open for anyone to read.

If you find a bug, a wrong finding, or an unsafe default, open an issue or see [SECURITY.md](SECURITY.md). Provenance and license questions are welcome too.

## No telemetry

Seibi collects no telemetry. The CLI does not phone home, and it will not.

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) first. Open an issue before you write code. Report security problems as described in [SECURITY.md](SECURITY.md), never in a public issue.

---

Licensed under Apache-2.0. Copyright The Seibi Authors. Maintainer: see MAINTAINERS.md.
