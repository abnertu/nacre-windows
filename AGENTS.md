# AGENTS Instructions

Vitra builds one PowerShell data file into a WinGet DSC document and a chezmoi source, and applies them to a Windows machine. Operators run it on their own live machines.

## Scope

- Build only the parts that the user named. A part is a command, an option, a package, a tool or a guide.
- Write each part that a review finding or your own idea asks for as a question to the user. Do not build it. A project otherwise grows beyond its purpose.

## Git

- Write commits in [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/) format.
- Start the type, the scope and the description in lowercase. Keep the case of code identifiers and proper nouns.
- For a non-trivial change, write a commit body that explains why.
- Mark a breaking change with `!` and a `BREAKING CHANGE:` footer.
- Author commits as the user alone. Add no agent trailers or links, such as `Co-Authored-By` or a session URL.
- Commit as the plan progresses.
- Before you push, squash related commits into one commit to keep the history clean.
- Push only after the user approves that push. A push is public and starts pipelines.
- Update Lock is the one exception. It commits as `github-actions[bot]`, pushes its branch `update-lock` and opens a pull request without approval. It never pushes to `main`.

## Releases

- Version releases with [Semantic Versioning 2.0.0](https://semver.org/). `VERSION` holds the version.
- Name each release tag with the bare version, such as `1.2.3`. If the repo already uses a tag prefix, such as `v`, keep it.
- When you create a changelog, use [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) format. Keep the format of an existing changelog.
- Release in this order:
  1. Update the version files and the changelog in one commit, such as `chore(release): prepare 1.2.3`.
  2. Push the commit to the default branch.
  3. Wait until the branch pipeline of that commit passes. The tag pipeline runs no checks.
  4. Tag that commit with an annotated tag: `git tag -a 1.2.3 -m "Release 1.2.3" <commit>`. Tag a release candidate as `1.2.3-rc.1`.
  5. Push the tag alone: `git push origin 1.2.3`. For now, a tag publishes nothing.
  6. When the user asks for the release, start `publish-release.yml` by hand on the tag.
- Push the commit and the tag in separate pushes. Do not use `git push --follow-tags`. One push starts two overlapping pipelines, and a single runner queues the tag pipeline.

## Tests

- Add a test to the repo only when it guards behavior that no existing test covers.
- The test must fail when that behavior breaks. Weigh this before you add each test. A test that cannot fail hides the break that it claims to guard.
- Run throwaway tests freely to check your work.
- Keep throwaway tests out of the repo unless they meet the bar above.
- Never touch the live home, registry, PATH, packages or `%LOCALAPPDATA%\vitra` in a test. Use temporary roots and fake native commands.
- Run a real program in a test only from a pin in `scripts/tools.psd1`, and only against a temporary root. A fake cannot prove the options and the output of the program.
- Set `VITRA_DIR` or `VITRA_HOME` in a test of the profile function or of `install.ps1`. The test then never reads the live `~/.config/vitra`.

## Validation

- Load the `code-quality` skill before you change code.
- Prove a result on the program that the user runs, in its version. A test with another copy can pass while the program of the user fails.
- After a code change, run `pwsh -NoProfile -File scripts/check.ps1`. It runs the suite under both hosts. Then it checks the format, the source, the references and whitespace.
- After a change of Markdown files only, run `pwsh -NoProfile -File scripts/check.ps1 -Part Source`.
- Install PSScriptAnalyzer 1.25.0 and the yamllint version of `scripts/tools.psd1` first. A missing program fails the check.

## CI

- Keep a CI check only when it catches a concrete failure that no existing check covers.
- Identify that failure before you add or keep the check.
- Apply the test rules to CI checks too.
- Run the repo's entry points against real inputs or isolated fixtures.
- Reject duplicate checks, source-text assertions, copied inventories and checks that only prove that a command or file exists. Such a check adds run time and catches no failure.
- Propagate command failures.
- Count a missing prerequisite or skipped required coverage as a failure. A skipped check otherwise reports success.
- Run the checks in branch and pull request pipelines, never in tag pipelines. A tag pipeline builds and smoke-tests any package, publishes it, and then creates the release. The branch pipeline already checked the tagged commit.
- Start each release job with a check that the tagged commit is on the default branch. A tag can point at a commit that no branch pipeline checked.
- Match release jobs to the tag format of the version, such as `/^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$/`.
- Protect the release tags. Only protected refs can read the release credentials.
- A tag pipeline uses the CI config of the tagged commit. Merge a CI change to the default branch before you tag.
- After you change these rules, audit the repo against them.
- Validate changes locally. Then verify the required CI on the pushed commit. The CI environment differs from the local one.
- Set a time limit for each job, such as `timeout-minutes` or `timeout`. A hung job otherwise holds a runner until the host limit.
- Report each uncovered contract and each unavailable check.
- Name CI files in kebab-case by purpose, such as `deploy-production.yml`.
- Keep reserved host filenames, including `.gitlab-ci.yml`.
- Name workflows in Title Case, such as `Deploy Production`.
- Keep the repository name out of workflow names.
- Name the workflow that validates the whole repository by its action alone, such as `Validate`.
- Name job IDs in snake_case, such as `build_image`.
- Start each GitHub step name with a verb, such as `Install Dependencies` or `Run Tests`.
- Preserve proper nouns and code identifiers when applying case.
- Prefer a specific purpose, such as `deploy-production.yml`, over a vague name, such as `production.yml`.
- Omit redundant host or artifact words, as in `github-action-build.yml` and `build-workflow.yml`.
- Name each workflow, job and step by its target and action.
- Keep job display names unique within the repository. Required checks select a job by its name.
- Update dispatch references, dependencies, release gates, required check contexts and badges together when renaming CI artifacts.
- Run the checks in a workflow on `pull_request` and on `push` to branches.
- In a workflow with a `paths` filter, include each local action and each reusable workflow that the workflow uses. A change to one of them then starts the workflow.
- Run the release in a separate workflow.
- Check out release jobs with `fetch-depth: 0`, so that the ancestry check sees the default branch.
- Keep release secrets in an environment that allows only the release tags. Protect the tags with a tag ruleset.

## Docs

- Keep each doc concise and plain. Each sentence must carry information.
- Write only general rules in `AGENTS.md`. A general rule changes how an agent does later, unrelated tasks.
- Record a fact about one place or one failure at its source: a code comment, a test, a commit body, an ADR or an issue.
- Generate a reference for options, commands and an API from the code. Write Markdown by hand only for content that no declaration holds. A hand-copied table goes stale.
- Give the reason of a rule in the same list item, when an agent cannot derive it. The reason decides the cases that the rule does not name.
- Start a section of rules with a lead paragraph only when its rules share one reason or one principle. State it in one to three descriptions.
- Write no instruction in a lead. Write each rule as a list item, one rule for each item.
- A lead must decide a case that no item names. Delete a lead for which you can name no such case.
- State only what a reader can check in the code, a test, a measurement or a source. Describe a planned feature as planned.
- Leave out praise words, such as `powerful` or `seamless`. Use `all`, `each` and `never` in a claim only when the code enforces it.
- Use the word that a developer with English as a second language knows. Explain a term of the project once, at its first use.
- Write English docs in US English. Follow these rules of [ASD-STE100](https://www.asd-ste100.org/), but not its dictionary:
  - Give one instruction in each sentence.
  - Write instructions in the imperative and in the active voice.
  - Use one word for one meaning, and one meaning for one word.
  - An instruction has 20 words or fewer. A description has 25 words or fewer.
- Review each sentence over these limits. Split it if it holds more than one instruction or fact.
- Use a numbered list for three or more instructions in a fixed order, also across sentences.
- Write a set of full-sentence items, or of more than five items, as a bullet list. Otherwise, the set can stay in one sentence, even when the sentence is over the limits.
- Write a non-English doc in two passes:
  1. Write an English draft to these rules.
  2. Translate the draft:
     1. Keep its sentence boundaries and one term for each concept.
     2. Keep commands, paths and code unchanged.
     3. Use the natural word order of the target language.
- Keep facts about a setting, a package or a command in its comment or help text. `scripts/docs.ps1` writes `docs/reference/` from them.
- Run `scripts/docs.ps1` after you change `defaults.psd1`, `roles/`, the schema or the help block.
- Leave out of the guides all that a reference or `vitra help` says.
- Read [CONTEXT.md](CONTEXT.md) before you change composition, ownership or the deployment flow.

## Secrets

- Never read or print secrets or mutable application data. Secrets include credentials, private keys, tokens and local identity.
- Keep them out of Git, artifacts, command arguments, logs and error messages.
- Use fake values in tests and fixtures.

## Code

- Support Windows PowerShell 5.1 and PowerShell 7. A new Windows host has only 5.1.
- Name files in lowercase kebab-case, such as `run-tests.ps1`. Keep home files under `files/home/` at their target names, and keep reserved tool filenames.
- Format PowerShell, Markdown, YAML and TOML files with `scripts/format.ps1`. It needs PSScriptAnalyzer 1.25.0.
- Edit formatter rules in `PSScriptAnalyzerSettings.psd1`, `.rumdl.toml` and `.yamlfmt.yml`. Edit blank-line rules in `scripts/format.ps1`.
- Pin the programs of the format and lint scripts in `scripts/tools.psd1`.
- Keep each `.ps1` and `.psd1` file ASCII with LF line endings. Windows PowerShell 5.1 reads a BOM-less script as the ANSI code page.
- Hash JSON from `ConvertTo-VitraJson` only. `ConvertTo-Json` output differs between 5.1 and 7, so artifact identifiers would differ.
- Keep the build static. Read host state only in `switch`, `rollback`, `plan`, `status`, `packages`, `checkhealth`, `changes`, `generations` and `uninstall`.
- Key each collection by identifier, so that a later layer can withdraw an entry.
- Never capture or redirect the output of `winget configure` or of a function that runs it. WinGet then drops its progress, its colors and the console encoding.
- Change `templates/machine/vitra.ps1` only for a functional reason. Each change makes `install.ps1` warn on every machine until its owner copies the file.
- A core change can break the wrapper of a machine, because the core cannot update it. Mark that commit as breaking, and name the file to copy in its footer.
- Keep no code, message or test that exists only for an earlier version or an old name. Only the user runs Vitra.

## Ownership and deployment

- Follow the packages of Forma in `roles/`. Add another package only as a substitute for a program without a Windows version.
- WinGet DSC owns packages. chezmoi owns home files and source directories.
- Vitra owns `XDG_CONFIG_HOME`, the User PATH entry `~/.local/bin`, the Development junctions and its state in `%LOCALAPPDATA%\vitra`.
- Vitra owns the module versions it installs and their staging directories.
- Leave all other PATH entries to package installers. No installer owns `~/.local/bin`. Leave `$PROFILE` lines, Git identity and credentials to the operator.
- Give each target one owner. Reject declared ownership conflicts in build. Check host-resolved module paths for ownership conflicts in preflight.
- Never apply a source archive through a link. The archive owns its directory exactly, so it would delete the worktree.
- Record intent in `pending.json` before a mutation. Clear it only after success.
- Change the state directory only under `Invoke-VitraLocked` with the kind `state`, and write its records with `Write-VitraRecord`. Otherwise a second run or a crash can damage them.
- Never run `docs/assets/demo/record.ps1` on a workstation. It installs packages and writes home files. Use `record-in-sandbox.ps1`.
- Never remove a package or a module version for a withdrawn declaration. A Windows uninstaller can delete user data, open a window or need a restart.
- Delete a withdrawn home file or Development link only while the host has it as Vitra made it. Show it in `plan` first. Keep a changed one, and print a line for it.
- Check a withdrawn entry again directly before its delete, with no other work between. The host can change after the plan.
- Copy what a switch without a question replaces and Vitra did not make to `originals` first. Stop before the first change when the copy fails.
- Delete only the declared target of a withdrawal. Never delete a directory, and never delete through a link.
- Delete staging directories owned by Vitra.
- Never capture host state into a machine repository automatically.
- Limit execution policy changes to `CurrentUser` for an installed edition with managed modules and an effective local `Restricted` policy.
- Get the user's go-ahead before you deploy, install packages or change the live environment.
