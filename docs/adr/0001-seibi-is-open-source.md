# 0001. Seibi is open source

Status: accepted
Date: 2026-12-21

## Context

Seibi is a command-line tool that checks cloud accounts against each provider's well-architected framework. It runs on users' machines with their cloud credentials. Users need to read the code they run, and a tool with that trust level is easier to adopt when it is open.

The core tool is the part worth releasing. A private app may build on it, so the boundary between the two needs to be written down.

## Decision

Seibi core is open source under the Apache License 2.0.

- The core is a stateless CLI: it collects, evaluates, prints and exits. It keeps no server state.
- The core has no telemetry.
- The maintainer claims the Seibi name as a trademark; registration has not been filed. The license grants no trademark rights. See TRADEMARKS.md.
- Contributions use the Developer Certificate of Origin. There is no CLA.
- The public history starts clean, from an audited initial commit.

The rules of the cut between the core and any private app:

- The core never imports anything from a private app.
- A private app may import the core as a Go module (`seibi.dev/seibi`).
- The core is its own source of truth. There is no export pipeline that copies code from a private repository into this one.

## Consequences

- Anyone can read, build and audit the code that runs with their credentials.
- The project takes on public-repository duties: security reporting, contribution review, and a clear AI-assistance policy.
- Copyright stays with each contributor under the DCO, so the license cannot be changed without every author's consent.
- A private app can build on the core, but it cannot change the core's behavior except through a public change here.
- The history before the clean start is not published.
