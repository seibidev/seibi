# Security policy

## Reporting a vulnerability

Report privately. Do not open a public issue.

- Use GitHub private vulnerability reporting: open the Security tab of this repository and choose "Report a vulnerability".
- Or email security@seibi.dev.

The maintainer, Cesar Arroba, reads every report.

## What to expect

- We acknowledge your report within 3 days.
- We assess it and tell you what we found within 7 days.
- Seibi has one maintainer, so these are best-effort targets, not guarantees. If you hear nothing, write again.

## Supported versions

There is no release yet, so nothing is supported yet. Once releases exist, only the latest minor version will receive security fixes.

## Scope

Seibi checks run with the credentials of the person who runs it. Reports about the check engine matter most: anything that lets a check or its input do more than read and evaluate, such as running code, writing to an account, reading data it should not, or misleading the output.

Reports about wrong findings or missing checks are not vulnerabilities. Open a normal issue for those.

## Reports and AI tools

If an AI tool helped you find the issue, tell us in the report. Reports must be reproduced by you: include the exact version, the steps, and the observed result, and describe the impact in your own words. We do not triage reports that are unverified tool output or that describe a sequence of steps nobody has run. Reports that appear fabricated will be closed and may lead to a block.

## No bounty

Seibi does not run a bug bounty. We will credit you in the fix if you want that.

## Safe harbor

If you act in good faith, stay within this policy, and do not access data that is not yours, we will not pursue action against you for the research. We cannot speak for other parties, such as your cloud provider, whose terms still apply.
