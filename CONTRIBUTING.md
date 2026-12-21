# Contributing to Seibi

Thanks for your interest. Seibi is pre-release and has one maintainer, so response times are best effort.

## Before you start

- Open an issue before you write code. Anything beyond a typo fix needs a conversation first, so nobody wastes time on a change that will not merge.
- Keep each pull request to one concern. Small PRs get reviewed; large ones may be closed without review.
- Be kind. This project follows the [Code of Conduct](CODE_OF_CONDUCT.md).
- Report security problems privately, as described in [SECURITY.md](SECURITY.md). Never use a public issue for them.

## Development setup

Seibi is written in Go. Go version is pinned in go.mod once code lands.

This section is a placeholder. Build, test and lint commands will be added here with the first code.

## Adding a check

This is an outline only. The check format is not decided yet, and this section will change once it is.

1. Open a "new check" issue. Name the provider, the framework practice ID the check covers, the intent, how to detect it through the provider's API, and the risk of false positives.
2. Wait for the maintainer to confirm the check fits the catalog.
3. Implement the check in the agreed format, with a positive fixture that must produce a finding.
4. Link the framework practice the check is based on in the PR.
5. Document the check in the same PR.

## Pull requests

- Link the issue the PR resolves.
- Add or update tests. For a bug fix, show the failure you observed first.
- Update the docs in the same PR.
- Do not edit or weaken existing tests to make a change pass.

## Sign your commits (DCO)

Seibi uses the [Developer Certificate of Origin](https://developercertificate.org/) instead of a CLA. Every commit needs a `Signed-off-by` line, which says you wrote the change or have the right to submit it under Apache-2.0.

```sh
git commit -s -m "Describe the change"
```

The sign-off must come from a human. An AI agent must never sign off a commit. You sign off only after you have reviewed the change and are ready to take responsibility for it.

## AI-assisted contributions

AI-assisted pull requests are welcome. You are responsible for what you submit, whatever tool wrote it.

- **Understand it.** You must be able to explain every change and how it fits the rest of the system without the assistant's help. If you cannot, please do not submit it.
- **Disclose it.** If an assistant wrote or substantially shaped the change, say so in the PR description, with the tool and what it did (code, tests, docs). Light use such as autocomplete or grammar fixes needs no mention. We do not add AI trailers to commits.
- **Show it works.** Include tests and the commands you ran. For a bug fix, show the failure you observed. Do not edit or weaken existing tests to make a change pass.
- **Keep it small.** One concern per PR. Large or bulk PRs, unreviewed agent output, and drive-by changes that spread across the repo may be closed without review.
- **Own the license.** You must have the right to submit the code under Apache-2.0. Do not paste code from other projects or from a model that may reproduce it. Do not put credentials, customer data, or cloud account details into prompts to external tools.
- **Write your own words.** Issue and PR descriptions and replies to review should be your own words, not pasted assistant text.

Maintainers may close any contribution that costs more to review than it is worth. Repeated low-effort or unreviewed submissions can lead to being blocked from the project.

## License

By contributing, you agree that your contribution is licensed under the [Apache License 2.0](LICENSE).
