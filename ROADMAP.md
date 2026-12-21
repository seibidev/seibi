# Roadmap

This is direction, not a commitment. It has no dates and it may change. Seibi has one maintainer.

Seibi is pre-release. Nothing below exists yet unless it says so.

## Now

- Repository foundations: license, contribution and security policies, CI, repository settings.
- The design of the check engine: how checks are written, evaluated and tested safely, because checks run with a user's cloud credentials.

## Next

- AWS checks, built from the practices of the AWS Well-Architected Framework and validated on a real sandbox account before release.
- CLI output formats: a table, JSON with a versioned schema, CSV, and OCSF export, with documented exit codes.
- The release pipeline: signed releases with provenance and an SBOM.

## Later

- More providers, one at a time, in this order: Kubernetes, GCP, Azure, OVHcloud, OCI. Only providers with an official framework are in scope. Kubernetes is the exception.
- An exporter, as a subcommand.
- Other ideas, pulled by demand: an MCP server, a diff between scans, an HTML report, quota checks, upgrade preflight, org-wide scans, and user-defined checks.

## Where to follow along

Feature ideas will go to GitHub Discussions once it is open. A public project board with only this repository's items is planned.
