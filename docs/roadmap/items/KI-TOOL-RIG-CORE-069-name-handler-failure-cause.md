---
ki-id: KI-TOOL-RIG-CORE-069
ki-area: CORE
title: Name handler failure cause
ki-purpose: corrective
ki-kind: deliver
ki-project: rig-hardening
ki-status: cancelled
ki-resolution: rejected
ki-priority: medium
ki-size: s
ki-assignee: owner
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-10-19T22:30:17Z
ki-updated-at: 2026-12-27T20:00:08Z
---

# Name handler failure cause

## Goal

When a default-application handler cannot be assigned, `rig apply` and `rig doctor` name the failure's cause rather than a bare Launch Services code.

## Context

On 19 October 2026 the chezmoi work's [apply-carry run](/Users/krisbrown/.local/state/ki/agents/chezmoi/apply-carry.report.md) ran `rig apply --target default-application:toml` on `sol`. It failed with `handler assignment failed: -50`. `toml` resolves to the dynamic type `dyn.age81k55rru`: Zed's and Warp's `Info.plist` files list the extension but declare no type for it. Warp stays the handler and `rig doctor` reports `default-application.toml` as drifted. The 23 October evidence below supersedes the initial expectation that terra would fail the same way.

The [toml-review run](/Users/krisbrown/.local/state/ki/agents/chezmoi/toml-review.report.md) confirmed that the declaration is correct and the gap is portable behaviour. In the embedded bridge in `src/rig/29-default-applications.bash`, `contentType()` turns an extension into a type with `UTTypeCreatePreferredIdentifierForTag`, and apply passes that type to `LSSetDefaultRoleHandlerForContentType`, which returned -50 in the recorded sol apply. There is no fallback. The review did not reproduce the setter failure independently, so the dynamic-type cause is consistent with the evidence but not yet isolated.

## Boundary

- **In:** naming a failure's cause in `rig apply` and `rig doctor`, such as `undeclared-content-type` when an extension resolves only to a dynamic `dyn.*` type and assignment fails, with its tests and a line in the [default applications guide](../../guides/user/default-applications.md).
- **Out:** any fallback or other new way of assigning a handler, and any apply or handler write on `sol` or `terra`.

## Pull

### Approach

Where a handler assignment fails for an extension that resolves only to a dynamic type, report `undeclared-content-type` in `rig apply` and `rig doctor`, with no success receipt. Files: `src/rig/29-default-applications.bash`, `tests/rig-default-applications.bats`, the default applications guide and changelog, and the regenerated `bin/rig`.

### Acceptance

A test through the bridge fixture shows both commands naming the cause, and the full gate in [Develop Rig](../../guides/developer/_index.md#verify-the-repository) passes. No live handler apply is part of delivery.

### Dependencies

None.

### Open questions

Kris's approval of the plan before the record is Ready.

### Repositories

tools-rig.

### Package

Held by the owner until the plan is approved.

## Cancelled

Cancelled on 27 December 2026 with Kris's agreement, in the Knowledge Islands roadmap cut: it is a diagnostic nicety for one TOML handler. It leaves no outstanding change.

## Discussion

The scope is now only naming the cause. What follows about a fallback, a probe or a setter route is history.

### Diagnosis at planning

Historical diagnosis grounded at `66c9c57` on 20 October 2026 from source and read-only Launch Services observation on `sol` (macOS 27.0.1, build 26A434). No handler was registered or set.

- **Bridge.** [`29-default-applications.bash`](../../../src/rig/29-default-applications.bash) holds the static bridge `RIG_DEFAULT_HANDLER_SCRIPT`. Its `contentType()` calls `UTTypeCreatePreferredIdentifierForTag` with a null conforming type. Observe calls `LSCopyDefaultRoleHandlerForContentType` and apply calls `LSSetDefaultRoleHandlerForContentType`, both with all roles. A non-zero setter code throws `handler assignment failed: <code>`. Nothing in the bridge detects a dynamic type.
- **Two dynamic identifiers.** For `toml`, the legacy call with a null conforming type returns `dyn.age81k55rru`. `UTType typeWithFilenameExtension:` and the legacy call conforming to `public.data` both return `dyn.ah62d4rv4ge81k55rru`, with `dynamic` true. `rs` shows the same split (`dyn.age81e62` against `dyn.ah62d4rv4ge81e62`). For declared extensions (`md`, `yaml`, `json`) all three routes return the same identifier.
- **Observers agree today.** Copying the handler for either `toml` identifier returns `dev.warp.Warp-Stable`, and `NSWorkspace` `URLForApplicationToOpenContentType:` returns `/Applications/Warp.app`. Warp holds `toml` through its extension claim: `LSHandlers` in the Launch Services secure preferences has no `toml` or `dyn.*` entry. A Rig-assigned declared type, `net.daringfireball.markdown`, is stored there with `LSHandlerRoleAll = dev.zed.zed`.
- **Native interface present.** `NSWorkspace` responds to `setDefaultApplicationAtURL:toOpenContentType:completionHandler:`, and the bridge can load `UTType` from `UniformTypeIdentifiers` via `NSClassFromString`. `ObjC.import("UniformTypeIdentifiers")` fails, because the framework has no bridge support. JXA under `osascript` runs a JavaScript function as a block, and a main-queue block completes while the bridge spins `NSRunLoop`.
- **Unproved.** No read-only check can show which setter accepts a dynamic type, so three things remain open. First, -50 is still attributed to the dynamic type only by the carry report. Second, it is unknown whether `LSSetDefaultRoleHandlerForContentType` accepts the `public.data`-conforming `dyn.ah62…` identifier. Third, it is unknown whether `NSWorkspace` calls its completion handler on a thread JXA can receive, and whether it asks for consent. Step 1 settles these on a real Mac with Kris present.
- **Tests.** [`tests/rig-default-applications.bats`](../../../tests/rig-default-applications.bats) stubs `osascript`. The fixture requires the bridge text to contain `LSRegisterURL`, `LSSetDefaultHandlerForURLScheme` and `LSSetDefaultRoleHandlerForContentType`, keys its state by `kind-value`, and models `apply-fail`, `decline`, `observe-fail` and `invalid`. Two macOS-only tests compile and reflect the real bridge, and observe a scheme, without calling a setter.
- **Specifications.** [RIG-ORCH-044](../../specs/orchestration.md) requires extensions to resolve to content types and file types to be assigned with all roles. [RIG-STATE-044](../../specs/state.md) requires observation to compare handlers through Launch Services. Neither mentions dynamic types.

Planning rechecked against `80ab019ae96fa4b01adfa28ecd7622ce59b73b44` on 30 October 2026. Record history contains the 20 October diagnosis (`6e060d096f1f39fc297fcc4589c43a8f86b6b4bc`) and the 23 October terra evidence (`6ecdd0457bf89cccceaa2b1d2725c6a35dd9c7cf`), with no later probe result. The latter proves that the existing setter can work for TOML on terra, so dynamic types are not universally rejected; it does not establish a working route or explain -50 on sol.

[Handler read-back after confirmation](https://github.com/knowledgeislands/tools-rig/blob/9c09a464878dd673d128a37bdfebfb283793866c/docs/roadmap/KI-TOOL-RIG-CORE-070-handler-read-back-after-confirmation.md) is awaiting review, with its implementation already present in `e882998`: `rig_default_application_confirmed` polls after a successful setter, using `RIG_HANDLER_CONFIRMATION_TIMEOUT` (120 seconds for a terminal, 0 unattended by default) and `RIG_HANDLER_CONFIRMATION_INTERVAL` (2 seconds by default). The bridge still uses the legacy null-conforming identifier and setter. Its non-zero result returns before the confirmation helper, so that change does not resolve sol's recorded -50. The fixture now also models `confirm-after:<n>`; preserve that coverage and the distinct confirmation outcomes.

### Native interface and identifier rationale

- `NSWorkspace`'s setter is asynchronous and may need user consent for some types. A read-only check on 20 October 2026 showed that JXA runs a function as a block and receives a main-queue completion while it spins the run loop. Whether `NSWorkspace` delivers its completion that way, and whether it asks for consent, is left to step 1.
- The split between `dyn.age81k55rru` and `dyn.ah62d4rv4ge81k55rru` is the likely cause of a quieter defect. Even if a setter accepted the bridge's null-conforming identifier, `NSWorkspace` and Finder resolve the `public.data`-conforming one, so step 3 makes observe and apply agree on a single identifier.
- Pulling `[default-application.toml]` from the private declaration would hide the owner's intent, so the fix belongs here rather than in chezmoi.

### Historical probe proposal

This is the 20 October proposal, retained for review before any separately authorised attended run. Step 1 supplies the current safety and evidence requirements; the snippet alone is not an execution instruction.

- Attended probe for step 1. Rung `legacy` confirms or refutes the -50 cause. Rung `modern` tests whether the `public.data`-conforming identifier is enough. Rung `workspace` tests the `NSWorkspace` route, its completion delivery and any consent prompt.

```js
// osascript -l JavaScript probe.js <rung> /Applications/Zed.app dev.zed.Zed
ObjC.import("Foundation"); ObjC.import("AppKit"); ObjC.import("CoreServices");
function s(r) { var v = ObjC.unwrap(ObjC.castRefToObject(r)); return v ? String(v) : "-"; }
function run(a) {
  $.NSBundle.bundleWithPath("/System/Library/Frameworks/UniformTypeIdentifiers.framework").load;
  var UT = $.NSClassFromString($("UTType")), t = UT.typeWithFilenameExtension($("toml"));
  var legacy = $.UTTypeCreatePreferredIdentifierForTag($.kUTTagClassFilenameExtension, $("toml"), null);
  var modern = t.identifier, ws = $.NSWorkspace.sharedWorkspace, app = $.NSURL.fileURLWithPath($(a[1]));
  if (a[0] === "observe") { var u = ws.URLForApplicationToOpenContentType(t);
    return [s(legacy), s($.LSCopyDefaultRoleHandlerForContentType(legacy, $.kLSRolesAll)), ObjC.unwrap(modern),
      s($.LSCopyDefaultRoleHandlerForContentType(modern, $.kLSRolesAll)), u.isNil() ? "-" : ObjC.unwrap(u.path)].join(" "); }
  if (a[0] === "legacy") return "code " + $.LSSetDefaultRoleHandlerForContentType(legacy, $.kLSRolesAll, $(a[2]));
  if (a[0] === "modern") return "code " + $.LSSetDefaultRoleHandlerForContentType(modern, $.kLSRolesAll, $(a[2]));
  if (a[0] === "workspace") { var done = false, err = "none";
    ws.setDefaultApplicationAtURLToOpenContentTypeCompletionHandler(app, t, function (e) {
      err = (e && !e.isNil()) ? ObjC.unwrap(e.localizedDescription) : "none"; done = true; });
    var end = $.NSDate.dateWithTimeIntervalSinceNow(30);
    while (!done && $.NSDate.date.compare(end) < 0)
      $.NSRunLoop.currentRunLoop.runModeBeforeDate($.NSDefaultRunLoopMode, $.NSDate.dateWithTimeIntervalSinceNow(0.1));
    return done ? "completed error=" + err : "timeout"; }
  throw new Error("rung must be observe, legacy, modern or workspace");
}
```

### Terra evidence

Evidence from `terra`, 23 October 2026 (Rig `87fa261`, macOS 27), from the chezmoi work's attended applies ([stage3](/Users/krisbrown/.local/state/ki/agents/chezmoi/stage3.report.md), [handlers-retry](/Users/krisbrown/.local/state/ki/agents/chezmoi/handlers-retry.report.md), [drift-resolve](/Users/krisbrown/.local/state/ki/agents/chezmoi/drift-resolve.report.md)):

- `rig apply --target default-application:toml` on `terra` did not fail with -50. macOS showed a confirmation prompt, the apply reported "handler assignment not effective; native confirmation may be required" (exit 1), and after Kris accepted the prompt `.toml` resolved to Zed (`dev.zed.Zed`). A second, unprompted apply completed (`reconciled:extension:toml`) and cleared the 19 October failed-apply record. `rig doctor` on `terra` no longer reports `default-application.toml`. So on `terra` the existing Launch Services route took effect for the dynamic type once the prompt was answered; step 1's probe on `sol` should establish whether `sol`'s -50 is a difference of machine or macOS build rather than of the type.
- `.sh` and `.zsh` failed in exactly the same way first time and now resolve to Zed after the same accept-then-re-run sequence. They are declared types (`public.shell-script`, `public.zsh-script`), not dynamic ones, so their failure is not this record's defect: it is the read-back timing captured as [KI-TOOL-RIG-CORE-070](https://github.com/knowledgeislands/tools-rig/blob/9c09a464878dd673d128a37bdfebfb283793866c/docs/roadmap/KI-TOOL-RIG-CORE-070-handler-read-back-after-confirmation.md), which very likely also explains the first `.toml` failure on `terra`.
- All three extensions now open in Zed on `terra`; `sol` still has `.toml` held.

### Planning authority

Planning is bounded: no live probe, handler write or implementation. The coordinator authorised proceeding despite the unrelated missing-size audit warning on the tailnet listener record; it remains untouched.

Adoption: Kris's OVERNIGHT decision of 20 October 2026 at 00:28 BST ([mac-studio-setup decisions log](/Users/krisbrown/workspaces/knowledge-islands/ki-principal/+/_WORK/ki.mac-studio-setup/decisions.md)) authorised acting on the [triage review](/Users/krisbrown/.local/state/ki/agents/mac-studio-setup/triage-review.report.md)'s high-confidence recommendations: adopted into Now, confidence high, for diagnosis and planning, because a recorded assignment failure exposes a bounded portable handler gap whose exact cause and working fallback remain unproved. Diagnosis stays isolated: no live handler change, `duti` call or apply on `sol` or `terra` is authorised.

RIG-069-PROBE, from household-sol's offload of the [Mac Studio setup handover](/Users/krisbrown/kis/knowledge-islands/ki-principal/+/_WORK/ki.prj.mac-studio-setup/setup/handover.md) on 3 November 2026: the attended sol probe above is still owed and this record is still draft. On 2 November, and again at 00:59 GMT on 3 November, sol's `rig doctor` reports `default-application.toml` drifted, VS Code where Zed is declared. household-sol runs the probe with Kris at sol; the tools-rig owner then decides whether the record is Ready.

### Terra, 13 November 2026

Terra's housekeeper, from its HK-TERRA-4 level on 13 November 2026 (macOS 27.0.1, Rig `83bd2ae`), answers the first and third unproved points for `toml`. `rig apply --target default-application:toml` failed: `LSSetDefaultRoleHandlerForContentType` returned -50 for the extension, and the apply exited 1. Setting the handler through `NSWorkspace` `setDefaultApplicationAtURL:toOpenContentType:completionHandler:` worked, after which the same scoped `rig apply` reconciled and `rig doctor` reported no findings. So the -50 is not specific to sol, and the `NSWorkspace` route this record names as the candidate fallback works for a dynamic type on macOS 27.0.1. Sol has no handler drifted on 14 November, so it has nothing to probe now; a new or drifted extension handler on either Mac will hit the -50 until the fallback lands.

Moved from `now` to `next`. It is a draft, not ready to start, and `now` holds work in flight. Its Dependencies now note that terra's 13 November evidence may make it plannable.
