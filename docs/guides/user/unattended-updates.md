# Upgrade without watching

Use one scheduled `rig upgrade --unattended` to advance software and skills supported by Rig's upgrade providers. ChezMoi application, native housekeeping and unsupported provider lifecycles are not silently included.

## Preview first

```sh
rig upgrade --unattended --dry-run
```

The flag is accepted only by upgrade. Every native upgrade invocation receives standard input from `/dev/null`; Homebrew also receives `NONINTERACTIVE=1`. Selected Mac App Store upgrades are reported unavailable with `interactive-required` before invocation. Other native failures retain their native exit detail while independent targets continue. A failed cask therefore does not hide a successful formula or an excluded App Store app; each has its own result row, and unfinished work produces status 1.

EOF prevents a question on standard input from waiting for an answer. A native program can still use a controlling terminal, graphical authentication or a credential helper, so the flag does not guarantee that a run finishes within a time limit. Rig does not supervise native processes or infer that every failure is a credential problem.

After reviewing the plan, run `rig upgrade --unattended`. Use an interactive upgrade for work requiring a person.

For a failed row, inspect its `exit:N` detail and the native diagnostics before deciding what to retry. Follow the native tool's sign-in or privilege procedure when it asks for one; an ordinary failure alone is not evidence that every cask needs an interactive run.

## Read what was upgraded and what waits

Every `rig upgrade` run that is not a dry run, attended or unattended, replaces one file per machine, `${RIG_STATE_HOME:-${XDG_STATE_HOME:-$HOME/.local/state}/rig}/last-upgrade.json`, atomically, so a reader never sees half a file. Other programs can read it without running Rig:

- `finished_at` is the run's UTC time, `host` the machine, `schema` the file's version (1). A nightly run keeps the file within about 24 hours of the truth, and older after a missed run, so show `finished_at` beside anything you read from it.
- `rig upgrade --json` prints the same `waiting` and `completed` rows, with the same members, under a top-level `upgrade` member, beside its existing `sections` and `report`; a dry run lists the rows it can already see.
- `completed` lists what the run upgraded, with `from` and `to` versions (null when the provider reports none). A target that was already current is not listed, and a target its manager does not have installed is listed under `waiting` as a `failure` with reason `not-installed` and command `rig apply`.
- `waiting` lists everything the run could not finish without a person, each with a `kind`: `open-app` (the app is running and Rig never quits it), `installer-password` (a cask whose installer asks for a password), `interactive-app-store` (a Mac App Store update) or `failure`. Each also carries a plain `label`, the `reason` Rig printed, one sentence of `action` and a `command` to run, or null.

Rig also upgrades outdated Homebrew formulae and casks that no declaration names, and self-updating casks that Homebrew lists as outdated, when their app is not running. It never runs `brew cleanup` or `brew autoremove`.

A fictional example:

```json
{
  "schema": 1,
  "rig": "0.9.1",
  "finished_at": "2026-12-14T02:41:07Z",
  "host": "examplehost",
  "profile": "laptop",
  "platform": "macos",
  "unattended": true,
  "result": "incomplete",
  "status": 1,
  "counts": {"planned": 0, "completed": 4, "waiting": 3, "failed": 1, "unavailable": 1, "skipped": 120},
  "waiting": [
    {"item": "sample-editor", "provider": "homebrew", "type": "cask", "kind": "open-app", "label": "Sample Editor is open", "reason": "app-open:Sample Editor.app", "from": "4.2.0", "to": "4.3.0", "action": "Quit Sample Editor when convenient; the next nightly run upgrades it, or run rig upgrade.", "command": "rig upgrade"},
    {"item": "sample-driver", "provider": "homebrew", "type": "cask", "kind": "installer-password", "label": "sample-driver needs its installer", "reason": "installer-needs-person", "from": "1.0", "to": "1.1", "action": "Run the command in a terminal and enter your password when asked.", "command": "brew upgrade --cask sample-driver"},
    {"item": "sample-notes", "provider": "mas", "type": "mas", "kind": "interactive-app-store", "label": "sample-notes needs the App Store", "reason": "interactive-required", "from": null, "to": null, "action": "Update it in the App Store, or run mas upgrade in a terminal.", "command": "mas upgrade"},
    {"item": "sample-lib", "provider": "homebrew", "type": "formula", "kind": "failure", "label": "sample-lib did not upgrade", "reason": "exit:1", "from": "2.0.1", "to": "2.0.2", "action": "Run rig upgrade in a terminal, read the error, and tell Kitteth if it persists.", "command": "rig upgrade"}
  ],
  "completed": [
    {"item": "sample-cli", "provider": "homebrew", "type": "formula", "from": "1.4.0", "to": "1.5.0"},
    {"item": "sample-dependency", "provider": "homebrew", "type": "formula", "from": "3.1", "to": "3.2"},
    {"item": "sample-browser", "provider": "homebrew", "type": "cask", "from": "120.0", "to": "121.0"},
    {"item": "sample-runtime", "provider": "mise", "type": "mise", "from": null, "to": null}
  ]
}
```

## Declare a schedule

Rig uses a declared native job rather than implementing a scheduler:

```toml
[scheduled-job.rig-upgrade]
name = "Rig upgrade"
purpose = "Advance declared software on one schedule"
rationale = "One visible report across supported managers"
provider = "launchd"
locator = "example.rig-upgrade"
platforms = ["macos"]
desired-state = "enabled"
program = ["~/.local/bin/rig", "upgrade", "--unattended"]
schedule.calendar = ["hour=4,minute=0"]
run-policy = "scheduled-only"
priority = "background"
standard-output = "~/Library/Logs/example.rig-upgrade.log"
standard-error = "~/Library/Logs/example.rig-upgrade.log"
```

Omitted membership selects the default configuration. Add `--profile NAME` to the program only when another selection is intended. Preview the job with `rig apply --target scheduled-job:rig-upgrade --dry-run`; apply it only after review.

A calendar schedule can recover missed work after sleep, whereas a native interval schedule has different sleep semantics. Use the schedule appropriate to the machine.

## Read the report

Every unattended run that dispatches work atomically replaces `${XDG_STATE_HOME:-$HOME/.local/state}/rig/last-upgrade`, or the same filename below `RIG_STATE_HOME`. A dry run writes nothing.

An upgrade refuses to start while a `rig apply`, a `rig remove --apply` or another upgrade holds the operation lock for the platform; it does not wait. An unattended run refused this way still replaces the report, with status `2`, result `failed`, detail such as `operation-lock=active owner=apply`, zero counts and no rows, so a wrapper can tell that nothing ran and why. A `stale` owner names a lock whose process has gone; Rig never removes it. Run `rig doctor`, which names the lock and prints the exact command to remove it; check that no apply, upgrade or removal is running, then run that command yourself.

The tab-separated report starts with `rig-last-run` and version `1`, followed by `action`, `profile`, `platform`, `finished`, `status`, `result`, `detail`, and `summary` records, then the result rows. The action is `upgrade`. Each target retains its own result, including `unavailable` with `interactive-required`, `failed` with `exit:N`, or `completed` with `upgrade`. Use the status, counts and rows rather than parsing terminal spacing. An unsafe report target is left untouched.

Rig does not send notifications. A host-owned wrapper can read this report and use the platform's notification tool. Migrating wrappers must change both the command and the former `last-update` path; old reports are not deleted and do not describe new runs.

## Review other timers

Doctor can report an observed Homebrew autoupdate agent as information, not a health failure. Rig does not install, reconfigure or delete that agent. Choose whether to retain it alongside Rig's schedule or retire it deliberately through Homebrew. Old `autoupdate-interval` and `autoupdate-options` Rig fields are rejected.

Personal scheduled jobs and wrappers managed by chezmoi must be reviewed in their owning repository. This guide does not imply that changing the Rig executable migrates them.

See [Choose a command](commands.md), [Manage operational resources](operational-resources.md) and [Review configuration and automation](migrating-command-surface.md).
