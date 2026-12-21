# 0002. Checks are written in CEL

Status: proposed
Date: 2026-12-21

## Context

Seibi runs on users' machines next to production cloud credentials. Until now every check shipped with the tool. That is ending: users will write their own checks, and third parties may later publish packs. Seibi will then evaluate check text it did not ship, close to credentials. The check language is a security decision first.

The engine of Seibi's earlier closed-source app ran checks as SQL on an embedded PostgreSQL and trusted that SQL. We built the same checks on five engines and ported that app's 16 catalog checks to CEL and Rego. Measurements, sandbox attempts and adoption facts are in [the evidence document](../design/check-engine-evidence.md). In short, CEL has no I/O unless the host declares it, adds 5.4 MB to the binary (Rego adds 19.9 MB), builds without cgo, and isolates a malformed resource. Speed did not decide it.

## Decision

Seibi checks are written in the Common Expression Language (CEL), evaluated with `cel.dev/cel-go`. The old `github.com/google/cel-go` module name was last used in v0.31.0, and v0.32.0 is the first `cel.dev/cel-go` release. The prototype used v0.29.2 on the old path, so the implementation pins a current release.

A check is one YAML document. The engine selects resources by `resource_type` and applies a `requires` gate: listed properties must be present and non-null, or the result is `unknown`. `variables` are evaluated in order, `condition` is true when the resource fails, and `evidence` and `expected` are expressions.

## Requirements

Each requirement is binding for any release that enables the feature it covers.

1. **One profile.** Checks run in one versioned CEL profile with an explicit allowlist, enabled entry by entry, never as whole libraries. The scan time is injected as `now`. There is no ambient I/O, clock or randomness, and no check text can request cloud calls. Parameters are typed.
   - Functions and macros: `size`, `has`, `string`, `int`, `timestamp`, `duration`, `startsWith`, `matches`, `substring`, `split`, `map`, `filter`, `exists`, `sort`, `distinct`, `flatten`, `orValue`, `regex.extract` and relation lookup.
   - Syntax and operators: `in`, optional select (`.?`), map and list indexing, comparison, arithmetic, logical operators and the ternary.
   - Patterns for `matches` and `regex.extract` must be literals, or come from a literal map in the check selected by a property, as the RDS check does. They are never built from resource data.
   - Anything else is added one entry at a time, with a test bounding its time and memory.
2. **Trust boundary.** Parsing, compilation and evaluation of untrusted check text run in a separate worker, never in the process that holds credentials.
   - The worker has OS-enforced memory and wall-time limits, no network, no credential files, no inherited credentials or descriptors, and a read-only or empty filesystem view with no writes.
   - The channel back is bounded, and the parent validates result IDs and schema against what it assigned and requires exactly one result for each assigned resource and check; a missing result is an error.
   - Trust follows provenance, not location. Two kinds of check text are trusted and may run in process: checks shipped in this repository, and local checks. A local check is a file the user points Seibi at on their own machine that Seibi never fetched, cloned, updated or wrote; it is treated like the rest of the user's configuration.
   - Any text Seibi fetches, installs, clones, updates or caches is untrusted wherever it lands on disk. Seibi refuses its own cache and state directories as local check paths, and treats a URL or version-control reference in configuration as a pack source, never as a local check.
   - Per-OS confinement is not designed yet. Where it is unavailable, untrusted packs stay disabled, and Seibi v1 ships local checks without them.
3. **Budgets.** Cumulative budgets apply per resource, check and scan, and cover compilation, variables, relation construction and evidence conversion. Source, tree, literal, variable, intermediate and result sizes are bounded. Cancellation reaches every phase, and the worker has a hard external deadline.
4. **Results.** Each applicable resource yields `pass`, `fail` or `unknown`, with a reason. An invalid pack or evaluation failure is an explicit error, never a silent pass. A scan with any `unknown`, any error or incomplete collection never exits as clean. A missing property is a finding only where the source contract says absence is meaningful.
5. **Relations.** Lookups are declared in the pack and built by the engine as typed, bounded, immutable indexes scoped to one scan.
   - Keys include provider, account or tenant and location automatically.
   - Each relation declares cardinality (one, many or exists), ordering and ambiguity handling. Checks get bounded lookups and projected fields, not the index. Limits apply to keys, edges, fan-out and bytes.
   - Index-build status is tracked. A key expression error, or a malformed or non-string key, marks the index incomplete and never silently drops a resource. The same applies to a partially collected scope. Any result that depends on an incomplete index or an incomplete Go fact, including a `pass` and a positive lookup whose cardinality could change, is `unknown`.
   - Against an incomplete index, a negative lookup returns `unknown`, and so does any result that needs a complete enumeration, such as "all matches comply".
6. **Complex analysis stays in Go.** Network exposure, effective IAM access and similar analyses are reviewed Go, exposed to checks as versioned facts with provenance and completeness.
7. **Pack contract.** A closed schema, namespaced unique IDs, declared inputs and versions, bounded typed evidence, safe terminal output, allowlisted documentation hosts and reproducible digests, detailed in the pack specification (to be written).
8. **Data contract.** Checks read immutable run observations with provider-neutral scoped identities, versioned provider schemas and explicit source completeness. A data-model ADR (0003, to be written) defines them. Until it is accepted, this ADR assumes those four properties and no more.
9. **Compatibility.** The check envelope, resource schema, result model and fixture format do not depend on cel-go types. Compiled checks are cached by content digest, profile version and execution context (in process or worker). Seibi v1 has one check language.

## Gates

The pack format stays experimental, and third-party packs unsupported, until each gate passes. Because the Cross-resource gate is passed per provider, packs for a provider leave experimental status only when every gate has passed for that provider:

- **Containment.** On every OS where untrusted packs are enabled, the exact shipped environment, inside the worker, faces file, network, metadata endpoint and credential-file attacks, and CPU and memory bombs through every allowlisted function. Pass: every attack ends in an error or kill within its declared budget, with no access outside the allowed view.
- **Cross-resource.** The gate is passed per provider. For each supported provider, at least three real security checks that read other resources are ported, including one internet-exposure and one access check built on Go facts. Tests cover partial inventories, duplicate IDs across scopes, reordered input, skewed relations and malformed values. Pass: every test gives its expected result.
- **Outcomes.** An independent corpus gives every shipped check a fixture for each of pass, fail, unknown and error that the check can reach, with sanitized provider responses and numeric boundaries. Unknowns are compared as well as findings. Pass: no mismatch.
- **Performance.** The worker design is benchmarked on each supported OS against the in-process baseline (287 ms cold at 100,000 resources on the prototype workload). Pass: the numbers are recorded and the maintainer accepts them in an amendment to this ADR.
- **Supply chain.** `cel.dev/cel-go` is pinned, releases carry an SBOM, and license and vulnerability audits are clean or their exceptions written down. Pass: a cel-go upgrade merges only when the Outcomes suite passes in CI, plus the Containment suite wherever untrusted packs are enabled.

Checks shipped in this repository that run in process are exempt from the Containment and Performance gates only. Requirements 1 and 3 to 9, the Cross-resource and Outcomes gates and the Supply chain gate bind them like any pack. Local checks are bound by Requirements 1 and 3 to 9; Seibi cannot gate files it has never seen, so their fixtures are the user's responsibility.

## Consequences

- Language and confinement both constrain untrusted text. Neither is enough alone, and confinement is not built yet.
- Local checks run with the user's trust. Seibi never fetches them, so a user who copies a stranger's check into a local file trusts it, as with any script they run. Trusted checks share the process that holds credentials and get only the in-process budgets of Requirement 3, not OS-enforced limits, so an engine defect or a hostile local file can hang or exhaust that process.
- The public pack format is the hardest part to reverse: once contributors depend on loose maps, index traversal or implicit missing-value behavior, replacing the engine is a language migration. Hence the narrow profile and the experimental label.
- Every relation kind and complex analysis is maintainer Go code. That is the price of small, sandboxable check text.
- Checks that join several resource types need a type list and a coverage rule in the pack format.
- cel-go rests on one main maintainer, and its module path has already moved once.

We would revisit this if the real catalog needs ten or more relation kinds that the declarative index and facts cannot express (which favors Rego), if containment cannot be built on a supported OS, if cel-go's maintenance, license or hosting changes materially, or if the threat model drops untrusted check text.

## Alternatives considered

- **Rego (OPA, embedded).** Rejected: about 20 MB more binary, builtins allowed unless a denylist removes them, memory uncapped in our test, and errors that either hid a resource or failed the whole run. Rego was faster on both single-resource checks and slower on the cross-resource one.
- **SQL on embedded PostgreSQL (the earlier engine).** Rejected: 0.5 s of initdb per scan, a 134 MB server, and function memory and the statement timeout left open.
- **DuckDB (cgo).** Rejected: cgo per target, 44 to 54 MB more binary, no permission model beyond a parser gate.
- **SQLite (modernc).** Rejected: our attempts wrote host files and turned off `query_only`.
- **Checks as Go code.** No sandbox for contributed Go.
- **A custom DSL, or CEL plus Rego.** The first makes us own a language and its security review. The second doubles the security and compatibility obligations.
