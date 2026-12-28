# Manage user-level skills

Use Rig to describe agent skills that belong in your personal setup, explain why they are present, and compare the declaration with their native authority. Rig records intent and provenance; it does not copy, inspect, or evaluate skill instructions.

## Choose the native authority

Every `[skill.ID]` names one authority matching the real ownership boundary:

- **`skills-cli`** means a deliberately installed `skills` executable owns a remote global skill. Rig invokes that executable directly and never falls back to unqualified `npx`.
- **`ki`** means Knowledge Islands owns the projection. Rig reports observation unavailable until KI exposes a stable machine-readable inventory.
- **`local`** means a reviewed local source is projected into declared runtime roots through leaf symlinks.
- **`runtime` or `plugin`** means a runtime or plugin manager owns the skill. Rig observes the declared projection but does not materialise or update it.

Repository-local skills remain repository concerns. Runtime-bundled and plugin-provided skills should use their existing owners rather than being copied into a global store.

## Declare a remote global skill

```toml
[skill.caveman]
name = "Caveman"
purpose = "Provide compact communication mode"
rationale = "Keeps low-token collaboration available across agent runtimes"
authority = "skills-cli"
source = "JuliusBrussee/caveman"
source-skill = "caveman"
trust = "reviewed"
platforms = ["macos"]
runtimes = ["claude-code", "codex"]
profiles = ["default", "public"]
public-source = "https://github.com/JuliusBrussee/caveman"
```

`source-skill` is optional when the native skill name matches the Rig ID. `public-source` is an optional reviewed HTTP or HTTPS URL for public export; it is not a materialisation source.

The Skills CLI may itself be a normal tool in the catalogue when bootstrap needs to make it present first. Use `requires = ["skills-cli"]` on the skill when that ordering should be explicit.

A `skills-cli` source may carry its pin the usual way, as `owner/repo@v1.2.3` or `owner/repo#v1.2.3`; see below. Any other suffix is refused: the Skills CLI reads `owner/repo@name` as a choice of skill, which belongs in `source-skill`.

## Pin a skill to a version

Add `version` to a `skills-cli` skill to hold it at one release version or one commit:

```toml
[skill.archify]
name = "Archify"
purpose = "Draw architecture and workflow diagrams"
rationale = "Keeps diagrams consistent across agent runtimes"
authority = "skills-cli"
source = "tt-a1i/archify"
version = "v3.2.0"
trust = "reviewed"
platforms = ["macos"]
runtimes = ["claude-code", "codex"]
```

The same pin can be written on the source, the usual way to name a version:

```toml
source = "tt-a1i/archify@v3.2.0"
```

Rig splits the suffix off. It compares and installs `tt-a1i/archify`, the source the Skills CLI records, at `v3.2.0`, and `rig show skill:archify` reports `Source: tt-a1i/archify` and `Version: v3.2.0`. A `#v3.2.0` fragment works the same way and is the form to use on a full Git URL. If you also declare `version`, it must match the suffix.

`version`, and a source suffix, take a release version, such as `v3.2.0`, `3.2` or `3.2.0-rc.1`, or a full 40-character commit SHA. Rig refuses a branch name such as `main`, or a shortened commit, because a branch moves on while the pin would still look current and `rig upgrade` would skip it; to follow a branch, leave `version` out.

`rig apply` installs the skill with `skills add tt-a1i/archify#v3.2.0`, the form the Skills CLI itself uses for a ref. `skills list` does not report the ref, so Rig reads it from the Skills CLI's global lock, `$XDG_STATE_HOME/skills/.skill-lock.json` when `XDG_STATE_HOME` is set and `~/.agents/.skill-lock.json` otherwise, without running anything:

- At its pin, the skill is `present` with `verified-pin:v3.2.0`, and apply leaves it alone.
- At another ref, or none, it is `drifted` with `version-mismatch:installed=REF`; `rig doctor` gives the action `reinstall-declared-version-with-rig-apply`, and the next apply reinstalls the pin.
- When the lock is absent, unreadable, malformed, of an older format or has no entry for the skill, it is `unavailable` with `pin-unverifiable:REASON` rather than guessed; apply reinstalls the pin, which is harmless.

The lock's place depends on `XDG_STATE_HOME`, for the Skills CLI and for Rig alike. A scheduled job that runs `rig` or `skills` therefore needs the same `XDG_STATE_HOME` as your shell in its `environment`: without it both look in `~/.agents/`, a pinned skill reads as `pin-unverifiable:lock-missing`, and `skills update` finds no installed skills to update.

`rig upgrade` reports a pinned skill as `skipped` with `pinned:v3.2.0` and does not ask the Skills CLI to update it. To move the pin, change `version` and run `rig apply`. To unpin, remove `version` and run `rig apply`: until the skill is reinstalled without a ref, Rig reports it as drifted, because the Skills CLI would otherwise keep updating it at the old ref. `rig show skill:ID` reports the pin on its `Version:` line, `-` when there is none.

## Declare a bounded local projection

Use `local` only for source you control and have reviewed:

```toml
[skill.personal-audits]
name = "Personal audits"
purpose = "Run personal workstation audits"
rationale = "Keeps private maintenance guidance available to selected agents"
authority = "local"
source = "$HOME/src/personal-audits"
trust = "reviewed"
platforms = ["macos"]
runtimes = ["claude-code", "codex"]
```

Before creating a projection, Rig canonicalises the source and runtime root, confirms the source is a real non-symlink directory, verifies the target remains inside the runtime root, and revalidates immediately before creating one missing leaf symlink. An existing file, directory, or symlink collision remains untouched.

## Inspect and materialise skills

Declaration and observation commands remain read-only:

```sh
rig show
rig show skill:caveman
rig status --unmanaged
rig doctor
```

For `skills-cli`, `status --unmanaged` asks the installed executable for global skills not represented by a declaration. An absent executable, unsupported version, failed command, or malformed machine output makes inventory unavailable rather than guessed.

Preview before materialising:

```sh
rig apply --scope skills --dry-run
rig apply --scope skills
```

Full application orders tools → skills → resources. Apply installs a `skills-cli` skill only when it is not already present as declared, so a present skill is never reinstalled or quietly advanced. `rig upgrade --dry-run` previews explicit Skills CLI updates, and `rig upgrade` advances selected `skills-cli` skills other than pinned ones. It reads the skill's entry in the Skills CLI's global lock before and after `skills update`: an unchanged entry is `skipped` with `current`, and a skill missing from the lock the Skills CLI reads is `failed` with `not-installed`, although the Skills CLI exits 0 in both cases. When the Skills CLI itself is not installed, each `skills-cli` skill is reported as `unavailable` and the rest of the update still runs. Maintenance, cleanup, and profile selection never remove a skill.

## Publish only deliberate metadata

An exported view must select a skill explicitly. Public output emits only its identity, explanatory metadata, and optional reviewed public source. It never emits authority details, install source, runtime mappings, local paths, locks, arguments, observed state, or unmanaged inventory.

Inspect `rig export` output before handing it to a site. Being installed or selected by a complete profile never makes a skill public.
