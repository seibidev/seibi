# Check engine evidence

Evidence behind [ADR 0002](../adr/0002-checks-are-cel.md). Measured on 2026-12-21 with throwaway prototypes that are not part of this repository. Adoption facts were read from public sources the same day.

## Method

We built the same checks on embedded PostgreSQL 17.5, DuckDB (cgo, go-duckdb v2.4.3), modernc SQLite, cel-go v0.29.2 and OPA v1.23.3 (Rego), on synthetic AWS, GCP and Azure shaped resources at 10,000 and 100,000, with a plain-Go oracle and engine-neutral JSON fixtures. Three checks were benchmarked: `ebs-unattached`, `backup-uncovered` (a relation by ARN or tag in the same account and region) and `acm-expiring` (a parameter and an injected `now`). All engines matched the oracle.

The machine was one M-series Mac with 8 threads, median of 3 runs, under shared load, so differences under about 20% are noise.

## Footprint

Binary size added over a stripped baseline of 2.77 MB (darwin) and 2.94 MB (linux):

| Engine | darwin/arm64 | linux/amd64 | Notes |
|---|---|---|---|
| CEL | +5.4 MB | +5.5 MB | |
| SQLite (modernc) | +4.5 MB | +4.7 MB | |
| PostgreSQL | +8.8 MB | +9.0 MB | plus the server: 30.4 MB compressed, 134 MB unpacked |
| Rego | +19.9 MB | +20.6 MB | |
| DuckDB (cgo) | +44.4 MB | +53.6 MB | linux binary is dynamic (glibc, libstdc++) |

Linked dependencies: CEL 8 modules, SQLite 10, DuckDB 5, PostgreSQL 7, Rego 21 modules and 172 packages. CEL, Rego, SQLite and PostgreSQL cross-build with `CGO_ENABLED=0` in one step. DuckDB needs a C toolchain per target, and Windows was not tested.

## Speed

Cold start (setup, load and the first run of the three checks) and peak resident memory net of baseline:

| Engine | 10k cold | 10k memory | 100k cold | 100k memory |
|---|---|---|---|---|
| CEL | 29 ms | +34 MB | 287 ms | +245 MB |
| SQLite | 26 ms | +18 MB | 329 ms | +129 MB |
| DuckDB | 34 ms | +55 MB | 234 ms | +187 MB |
| Rego | 54 ms | +62 MB | 537 ms | +400 MB |
| PostgreSQL | 702 ms (542 ms setup) | +92 MB | 1,707 ms | +248 MB (overstated by shared buffers) |

At 100,000 resources, first run of each check, CEL against Rego:

| Check | CEL | Rego |
|---|---|---|
| `ebs-unattached` | 83.2 ms | 48.8 ms |
| `backup-uncovered` (relation) | 97.2 ms | 295.7 ms |
| `acm-expiring` | 76.1 ms | 41.0 ms |

Rego was faster on both single-resource checks and slower on the cross-resource one. Every engine finished under 2 s at 100,000 resources, and a real scan is dominated by collection, not evaluation.

Passing selections into CEL for a relation was quadratic: 188 ms at 10,000 resources and 21.7 s at 100,000. A relation index built in Go took 97 ms at 100,000. A generic, declarative index (keys computed by a CEL expression, 47 lines of Go) took 214 ms in CEL and 386 ms in Rego for the backup check.

## Sandbox attempts

Each engine was attacked with the escapes and resource bombs we could write. These ran against a prototype environment, not the one we will ship.

- **CEL** (cost limit, interrupt frequency, context cancellation). File, network, environment and clock calls were rejected at compile time because they were undeclared. A string-doubling bomb aborted in 5 ms at 2 MB. Nested comprehensions were stopped by the cost limit in about 100 ms, or by the deadline in 301 ms.
- **Rego** (capability denylist, no network). Network, runtime, clock and crypto builtins failed at compile time. A CPU bomb was cancelled at 702 ms. Memory was uncapped: one `numbers.range(1, 5M)` call used 969 MB. The denylist has to be re-audited on every OPA upgrade, since builtins are allowed unless listed.
- **DuckDB** (external access off, extensions off, locked configuration, memory limit, SELECT-only parser gate). File reads, COPY, ATTACH, INSTALL, LOAD and configuration changes were denied. A CPU bomb stopped at 702 ms. A memory bomb hit out-of-memory only after 79 s, and a 5 s deadline returned after 34 s.
- **PostgreSQL** (unprivileged login role, read-only transaction, role timeouts). File, program, extension, DDL and role escapes were denied, and a CPU bomb stopped at about 700 ms. Checks must use their own login connection: `SET LOCAL ROLE` from a superuser connection allowed `SET ROLE postgres`. Still open: function memory was unbounded (a 300 MB `repeat`), `set_config('statement_timeout','0')` was allowed, and a superuser listened on localhost TCP during the scan.
- **SQLite (modernc)** (`query_only`). `ATTACH` and `VACUUM INTO` created host files and `PRAGMA query_only=off` succeeded. The driver exposes no authorizer.

Reading the cel-go v0.29.2 source after the prototype, we found paths the prototype did not attack. The list extension's `range` allows up to 1,000,000 elements, the string extension offers replace and join that can allocate a lot, and the regex extension materializes all matches. The cost model counts a function call by its result, so an allocation can finish before the budget stops it. CEL cost units are not bytes and not a hard CPU limit. These findings come from code reading, not from tests.

## Porting the 16 catalog checks

The 16 checks of the earlier app's catalog were ported to CEL (inside the check YAML) and to Rego, with the original SQL on embedded PostgreSQL 17 as oracle.

- For inputs inside the collector contract, 16 of 16 agreed with the SQL on the failing set and on every detail field. That covered about 190 hand-written fixtures and a random differential of 9,600 resources, 2,280 of them failing. Mutating one CEL and one Rego condition was caught by boundary fixtures.
- Every check fit the one-YAML CEL form with no check-specific Go. The three that look like joins (RDS, EKS, Lambda support dates) join against list parameters, which CEL handles with `filter`.
- Code lines without comments: CEL 91, Rego 141, SQL 193.
- In 8 of 16 checks the expected value is built from parameters, so a static string goes wrong when a parameter is overridden. The engine therefore treats `expected` as an expression.
- Two extra checks outside the catalog read other resources. They needed one generic declarative relation kind, with the index declared in YAML.

Outputs differed outside the collector contract:

| Input | SQL | CEL | Rego |
|---|---|---|---|
| ACM date without a zone | fails | unknown | unknown |
| ACM invalid date (`2027-13-45T...`) | aborts the whole check | that resource is unknown | the resource is dropped |
| CloudWatch `ActionsEnabled` null or `"false"` | fails | unknown | unknown |
| Backup plan `CopyActions: null` | aborts the whole check | unknown | false positive |
| Missing EKS cluster for a node group | n/a (not in the SQL catalog) | unknown with a reason | the resource disappears |

Rego in non-strict mode lets a bad resource vanish silently, so a bad parameter can disable a check. In strict mode one bad resource fails the whole evaluation.

## Relations

Reading the prototype showed a correctness bug: a failed key expression, a malformed key type or a non-string key was silently dropped from the index, and a missing index entry was read as "no backup covers this resource". That can produce false findings. It is why the ADR requires index-build status and `unknown` for lookups against an incomplete index.

Other findings: keys built by string concatenation leave scope isolation to the check author, the whole index could be traversed, and duplicate matches were resolved by collection order through `[0]`.

The scanners built on Rego also join outside the language. Trivy joins in Go adapters before Rego sees the data, KICS walks the document with a hand-kept list of referencing attributes, and Kubescape's dangling network policy rule loops over all resources in about 70 lines. Kubernetes admission policy has no lookup of other objects. Whichever language is used, the relation layer is Go.

## Adoption

CEL: Kubernetes CRD validation (stable in v1.29) and admission policy (stable in v1.30). The Kubernetes enhancement proposal KEP 2876 rejected Rego because it "does not offer the same sandbox constraints as CEL, nor does it type check code". Google Cloud's Security Command Center custom modules for Security Health Analytics are a YAML file with a CEL predicate over single resources, the same shape as this ADR. Gatekeeper added a CEL engine and prefers it when both exist. Other users include GCP IAM conditions, Firebase Security Rules, Envoy RBAC, Tekton Triggers, Cerbos, OpenFGA and Kyverno.

Rego: Trivy, KICS, Kubescape, Snyk IaC and Datadog IaC custom rules, plus OPA in HCP Terraform, Spacelift and env0. We found no project that dropped it. Kubescape is migrating controls to CEL and keeps a parity log of 40 agreeing, 8 gap and 12 diverging controls.

cel-go had v0.33.5 on 2026-12-16 with 115 contributors, concentrated in one maintainer. The module is `cel.dev/cel-go` from v0.32.0, and the old `github.com/google/cel-go` name was last used in v0.31.0. OPA is a CNCF graduated project, with v1.23.3 released on 2026-12-16.

## What we did not measure

- No Linux or Windows runtime numbers, and one machine under shared load.
- The catalog is 16 AWS single-resource checks. No real cross-resource, GCP or Azure checks were ported, and fixtures were derived from documentation, not real API responses.
- Relation timings have one observation per size and no memory measurement.
- The sandbox tests did not cover the cel-go extension functions, and no isolated worker was built or measured.
- Compilation, variable chaining and evidence conversion sat outside cost accounting.
- There was no 200-check workload.
- Rego's batch error behavior was a prototype choice. Per-resource strict evaluation might close that gap, and we did not benchmark it.
- The differential compared failing sets and details, not unknown outcomes, and the random domains were small and hand-selected.
