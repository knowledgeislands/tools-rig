# rig

Rig is a declarative description and manager of a person's working setup. It gives tools, agent skills, managed resources, and private port allocations one understandable catalogue, then compares that declared intent with the machine in front of you.

Rig answers questions such as:

- What is in my setup, and why did I choose it?
- Which parts belong on this machine or in this role?
- Which native system installs or observes each part?
- What is present, missing, drifted, unavailable, or unknown?
- Which deliberately public subset can I publish without exposing machine state?

Rig configuration owns desired package selection; Homebrew, uv, mise and npm are execution mechanisms, not competing package lists. Rig does not use Homebrew Bundle or require a Brewfile. Native systems retain resolution rules, credentials and installation state; chezmoi retains its source files, templates and application semantics.

## The model

- A **catalogue** records the identity, purpose, rationale, relationships, and supported platforms of each tool.
- An **application CLI** declares a bundled command within its app's tool entry, so missing commands can be checked and restored through the native installer or explicit link materialisation.
- A **skill** records a user-level agent capability and the native authority responsible for it.
- A **managed resource** records desired services, scheduled jobs, typed machine settings, semantic layouts, and tailnet-only firewall restrictions.
- A **private port** records stable TCP intent without opening, reserving, or publishing a socket.
- A **profile** selects a complete machine or role setup, or a non-appliable view such as a public subset.
- A **provider** is the native system that materialises or observes declared intent.
- **State** is Rig's comparison between a resolved profile and provider observations on the current machine.

That makes Rig a manager of managers beneath a catalogue people can read.

## Install

Rig is a pre-v1 public preview. This checkout is the unpublished `v0.9.1` candidate; the latest published immutable release is `v0.8.0`. The candidate installer below becomes available only after publication:

```sh
curl -fsSL https://raw.githubusercontent.com/knowledgeislands/tools-rig/v0.9.1/install.sh | bash -s -- v0.9.1
```

After publication, that command installs the exact `0.9.1` contract. Review the [migration notes](docs/guides/user/migrating-command-surface.md#move-from-v080-to-v091) before changing an existing setup.

To use the current checkout while developing or evaluating those changes, link both the executable and manual:

```sh
./install.sh --link
rig --version # rig 0.9.1
```

The linked checkout exercises the candidate before publication. Tagging and publication remain separate release steps.

## Start here

Follow [Get started with Rig](docs/guides/user/getting-started.md) to write a small human-readable configuration, inspect it, check the machine, and preview the first application.

To preview just one declared change, use `rig apply --target ID --dry-run`; repeat `--target` to select several exact entries.

Use `rig init` for new, unversioned configuration and `rig repair` for a previewed legacy-schema repair proposal. `rig show [ITEM]` explains intent, `rig status` compares it with the machine, `rig apply` reconciles it, and `rig upgrade` advances declared software. `rig capture` prepares reviewed Homebrew additions; `rig doctor` evaluates health and `rig diag` gives share-safe facts. Export, help and completion remain utilities.

Use `--json`, or its equivalent `--format json`, with `show`, `status`, `doctor`, `apply`, `remove`, or `upgrade` when a script needs complete values. Long-option values may follow `=`, `-n` is short for `--dry-run`, and `--` ends the options. `status --retired` adds private, informational evidence for [explicitly retired applications](docs/guides/user/retired-applications.md), without cleanup or health findings. Capture emits discovery text or additive TOML. Use the [existing-configuration guide](docs/guides/user/migrating-command-surface.md) to review configuration and scheduled operations. Unknown commands print an error and current usage.

The [user-guide journey](docs/guides/user/_index.md) then introduces profiles, machine resources, user-level skills, provider boundaries, and publication in stages. Use `man rig` for the exhaustive command and configuration reference.

## Documentation

- [User guides](docs/guides/user/_index.md) explain how to adopt and operate Rig.
- [Developer guides](docs/guides/developer/_index.md) explain how to change and release Rig.
- [Decision Records](docs/decisions/_index.md) explain durable architectural choices.
- [Specifications](docs/specs/_index.md) define accepted, testable behaviour.
- [Roadmap](ROADMAP.md) identifies canonical forward work.

## Contributing

Pull requests are welcome. Start with [Develop Rig](docs/guides/developer/_index.md) and use the [definition of done](docs/guides/developer/definition-of-done.md) before presenting a change for review.

## License

[MIT](LICENSE) © 2026 Kris Brown.
