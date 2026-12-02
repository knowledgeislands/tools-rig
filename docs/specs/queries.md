# Catalogue queries — RIG-QUERY

This area of the [Rig Specifications](_index.md) defines read-only ways to answer catalogue questions under [PDR-KI-TOOL-RIG-001](../decisions/PDR-KI-TOOL-RIG-001-catalogue-led-working-setup.md) and within the non-execution boundary established by [XDR-KI-TOOL-RIG-001](../decisions/XDR-KI-TOOL-RIG-001-executable-provider-boundary.md).

## Resolved views

### RIG-QUERY-001 — Show a rig

`rig show` MUST describe the resolved default profile, and `rig show --profile NAME` MUST describe a named profile without changing the configured default. The output MUST present profile metadata, a human-readable aligned tool table or narrow-terminal labelled entries, and concise selected service, scheduled-job, setting, and Dock-layout sections. Table descriptions MUST wrap without abbreviation within current terminal width or a deterministic plain 120-column fallback; identifiers and qualified `rig show` metadata MUST remain complete.

_Conformance:_ conforming

_Verify:_ Bats tests compare exact default and named profile summaries, every selected declaration kind, complete wrapped descriptions and real terminal geometry with stacked fallback.

_Evidence:_ `rig_command_show`, `rig_print_profile_tool_table`, and `rig_print_profile_resource_tables` render the resolved profile within the width budget; `show describes the resolved profile in an aligned table` and the typed macOS query test cover tool and managed-resource sections.

### RIG-QUERY-002 — Browse catalogue tools

`rig show --all` MUST list catalogue tools deterministically, including unselected tools, and support `--category`. `rig show --category ID` MUST filter tools within the selected default or named profile. `--all` and `--profile` MUST be mutually exclusive. Item detail MUST reject selection filters.

_Conformance:_ conforming

_Verify:_ Run isolated Bats tests for valid, invalid, unavailable and dry-run cases.

_Evidence:_ `rig_command_show`, catalogue selection helpers and `tests/rig.bats` cover deterministic selection and strict grammar.

### RIG-QUERY-003 — Explain a tool

`rig show TOOL` MUST report the tool's name, category, purpose, rationale, platforms, relationships, profile membership, the resources that configure it, and compatible installation metadata. Its `Configured by` line MUST list, independent of profile, every declared resource whose subject `tool` names the tool as a qualified `kind:id` identity in bytewise order, or `none`. Each `Requires`, `Related`, and `Alternatives` endpoint MUST render as `identifier (Display Name)` in declaration order, or `none` when empty; the structured export MUST retain identifiers.

_Conformance:_ conforming

_Verify:_ Bats tests explain fixture tools and assert every declared and derived field, `none` for absent relationships, ordered `identifier (Display Name)` endpoints, and punctuation in names.

_Evidence:_ `rig_join_query_tool_names` resolves the three tool relationship fields for `rig_command_explain_impl`; `tests/rig.bats` checks exact identity and meaning fields plus sorted platforms, named requirements and relationships, profile membership, and active-platform installation; `tests/rig-subject-links.bats` checks the `Configured by` line.

### RIG-QUERY-004 — Declarative query boundary

`rig show`, `rig show --all`, and `rig show` MUST NOT invoke a built-in or external provider.

_Conformance:_ conforming

_Verify:_ Bats tests configure marker providers, run every query form, and assert the marker log remains absent.

_Evidence:_ `tests/rig.bats` runs all three public query forms against an executable marker provider and proves its marker file is never created.

### RIG-QUERY-005 — Unknown query identity

Rig MUST reject an unknown category, profile, tool, or qualified managed-resource query with status 2 and a namespaced diagnostic.

_Conformance:_ conforming

_Verify:_ Bats tests query each unknown identity class and assert status 2, stderr naming, and no provider invocation.

_Evidence:_ `rig_command_show`, `rig_show_catalogue`, `rig_command_explain_impl`, and `rig_explain_resource` fail closed on unknown identities; `catalogue queries reject unknown identities with status two` covers category, profile, and tool diagnostics without provider execution.

### RIG-QUERY-006 — Managed resource disclosure

`rig show` MUST include every managed resource selected by the resolved profile. `rig show service:ID`, `rig show scheduled-job:ID`, `rig show setting:ID`, and `rig show dock:ID` MUST report complete declarative identity, profile membership, native ownership, desired values, literal items, paths, policies, and defaults appropriate to that kind. Dock explanation MUST include ordered item details. The commands MUST NOT invoke any provider or write state.

_Conformance:_ conforming

_Verify:_ Bats tests compare selected resource sections and complete qualified explanations while provider markers and an isolated state directory remain untouched.

_Evidence:_ `rig_explain_resource` expands Dock item identities and their ordered kind, path, view, and display fields without dispatching providers; `dock explanation expands ordered semantic item details` covers the complete projection.

### RIG-QUERY-007 — Private port disclosure

`rig show` MUST list every private port selected by the resolved profile with identity, name, number, scope, mode, and qualified owner; `rig show port:ID` MUST report its complete authored intent and profile membership. Both commands MUST remain inert and MUST NOT inspect listeners or mutate sockets.

_Conformance:_ conforming

_Verify:_ Bats invokes both queries with a recording listener command and asserts deterministic content and no command invocation.

_Evidence:_ `rig_print_profile_ports`, `rig_explain_resource`, and the private-port query test implement and verify the contract.

### RIG-QUERY-008 — User-level skill disclosure

`rig show` MUST render selected skills deterministically and `rig show skill:ID` MUST report their meaning, authority, source, pinned version (`-` when unpinned), runtime projections, trust and profile membership. Both forms MUST remain inert and MUST NOT invoke a skill authority. Verbose doctor MAY include declared counts alongside its separate read-only observations.

_Conformance:_ conforming

_Verify:_ Run isolated Bats tests for valid, invalid, unavailable and dry-run cases.

_Evidence:_ `rig_print_profile_skills`, `rig_explain_skill` and `tests/rig-skills.bats` verify inert declaration queries.

### RIG-QUERY-009 — Show JSON tool entry

Every `tools[]` entry in `rig show [--profile NAME] --format json` MUST carry string `id`, `name`, `category` and `purpose`, in that order, followed by a `configured_by` array. `configured_by` MUST list, as qualified `kind:id` identities in bytewise order, each setting, service, scheduled job, firewall or default application selected by the resolved profile whose subject `tool` names the entry's tool, and MUST be empty when there is none. A `requires`-only link, a port owner and a Dock item's `tool` filter MUST NOT count. The human tool table MUST add a trailing `CONFIGURED` column marking each configured tool `yes` only when the profile configures at least one selected tool, and MUST otherwise render unchanged.

_Conformance:_ conforming

_Verify:_ Bats tests compare the JSON tool entries of two profiles that select the same tools with and without subject links, a profile whose only member arrives through a subject link, a `requires`-only resource, the conditional table column, and byte-identical public export with and without links.

_Evidence:_ `rig_collect_subject_links` and `rig_tool_configured_by` feed `rig_show_json` and `rig_print_profile_tools`; `tests/rig-subject-links.bats` covers the clause.
