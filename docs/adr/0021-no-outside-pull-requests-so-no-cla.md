# 0021 - No pull requests from outside, so no CLA

Status: accepted

## Context

ADR 0014 let anyone open a pull request and asked each contributor to sign a Contributor License Agreement (CLA), so the owner could ship their work under other terms too.
The owner has now turned outside pull requests off and wants only issues from outside.
With no outside code coming in, a CLA has nothing to cover.
Its workflow had also stopped working: since 2026-12-02 GitHub blocks `pull_request_target` on public repositories by default, so it failed at startup on every pull request after that date.
Nobody was held up, because the `main` ruleset never required its check, although 0014 said it did: it requires `test` and `conventional`.
What 0014 decided about the copyright line, the site's footer, trademarks, and `NOTICE` still holds, and this record restates it, so a reader needs only this one.

## Decision

- Only collaborators with write access can open pull requests: the repository's `pull_request_creation_policy` on GitHub is `collaborators_only`.
  Issues stay open to everyone.
- There is no CLA: `CLA.md` and `.github/workflows/cla.yml` are gone.
- Every license notice says `Copyright (C) 2026 Szymon Grącki and Tony contributors`, with © where the UI uses it: About, `NSHumanReadableCopyright` in `build/Info.plist`, `NOTICE`, and the README.
- The website's footer (`site/src/lib/Footer.svelte`) says `© 2026 Bestboy and Tony contributors`, like every Bestboy site's footer.
  Bestboy is a brand and not a legal entity, so a license notice never names it as the holder.
- `TRADEMARKS.md` keeps the names Tony and Best Boy and their logos out of the license, as AGPL section 7(e) allows: a modified version needs its own name and icon.
  The AGPL lets anyone fork Tony, but a fork shipped as "Tony" with Tony's icon would look like ours.
- `NOTICE` lists every third-party component Tony ships or downloads, with its license and the notices that license requires, and `scripts/package.ts` copies it and `LICENSE` into the app's `Contents/Resources`.
  About credits the same components.

## Consequences

- Someone with a fix or an idea opens an issue, and the owner writes the change.
- The owner can still ship Tony under other terms, such as in a closed product: on the day of this decision `git shortlog -sne` lists only the owner's own identities on `main`, the only co-author besides them is their coding agent's bot, and third-party code comes under the compatible licenses in `NOTICE`.
- That holds only while no one else's code lands: whoever opens pull requests to outsiders again, or gives someone else write access, brings back a CLA first.
  The git history has the text and the workflow, which needs an event policy that allows `pull_request_target`, and its check in the ruleset.
- Only the GitHub setting enforces this, and no test reads it.
- Two copyright lines exist, so a new surface has to pick one: a license notice names Szymon Grącki, a site footer names Bestboy.
- Forks stay free to use the code, and need their own name and icon.
- A new dependency or model adds a section to `NOTICE` and a credit to About.
  `scripts/notice.test.ts` fails when About and `NOTICE` credit different components, when a pin in `Package.resolved` is missing from `NOTICE`, when a license notice loses the copyright line, or when the site's footer loses the Bestboy line.
- Nothing checks a new model's license or that a component's notice in `NOTICE` is current.
