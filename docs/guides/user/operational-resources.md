# Manage operational resources and private ports

Rig treats selected machine policy as part of a working setup. Put desired state in private Rig configuration, select it through a complete profile, inspect it without execution, and review the complete plan before applying it.

Built-in providers such as `launchd`, `macos-defaults`, and `macos-dock` need no provider table, adapter name, capability list, or extension protocol configuration.

## Record a private port allocation

Declare a port when its number is durable personal machine intent rather than an ephemeral application choice:

```toml
[port.example-api]
name = "Example API"
purpose = "Keep a local endpoint predictable"
rationale = "Several development tools connect to the same private endpoint"
protocol = "tcp"
port = 3333
scope = "loopback"
mode = "required"
owner = "service:example-daemon"
profiles = ["workstation"]
```

Use `scope = "loopback"` when a listener must not be reachable through normal network interfaces. Use `all-interfaces` only when broader binding is deliberate.

Choose a lifecycle mode that matches the owner:

- `required` expects the selected owner to be listening continuously; absence is a finding.
- `on-demand` permits absence, but an active listener must match the expected scope and owner.
- `allocated` records planning ownership; absence is healthy, while a positively different occupant is a conflict.

The owner must be a qualified `tool:ID`, `service:ID`, or `scheduled-job:ID`. Rig observes supported listeners but never opens, reserves, closes, or kills a socket. `rig status --unmanaged` can show listeners whose port has no declaration. Rig finds `lsof` through `RIG_LSOF_COMMAND`, then `PATH`, then its fixed system directories, so a scheduled job whose `PATH` stops at `/bin` observes ports exactly as an interactive run does; a port reported `unavailable` with `lsof-missing` means no location named the tool, while `listener-observation-unavailable` means it ran and failed.

Port declarations and observations are always private. They never enter exported data, even if a port is accidentally assigned to a view.

## Declare a service

```toml
[service.example-daemon]
name = "Example daemon"
purpose = "Keep a local example endpoint available"
rationale = "The selected development profile depends on the endpoint"
provider = "launchd"
locator = "example.daemon"
platforms = ["macos"]
tool = "example"
desired-state = "running"
program = ["~/bin/example", "serve", "--foreground"]
environment = ["EXAMPLE_CONFIG=~/.config/example/config.toml"]
restart-policy = "always"
start-policy = "load"
standard-output = "~/Library/Logs/example-daemon.log"
standard-error = "~/Library/Logs/example-daemon.log"
profiles = ["workstation"]
```

The provider field identifies native authority. Rig already knows how supported launchd resources are observed, rendered, loaded, stopped, and retired.

An apply reloads a launch agent only when it differs: a plist that already matches the rendered one, with the agent loaded or unloaded as declared, is left alone, so a full `rig apply` does not restart healthy services. Rig also refuses to unload the agent that hosts it, such as the server behind the terminal you run it in, and fails that resource with a message; run that apply from a terminal outside the agent.

`tool = "example"` says that this service configures the catalogue tool `example`. Settings, scheduled jobs, firewalls and default applications take the same field. The tool is also a prerequisite, exactly as `requires = ["example"]` would make it, so selecting the resource selects the tool. Use `requires` alone when a resource only needs a tool without configuring it, as a Dock layout needs `dockutil`.

`rig show TOOL` then lists the resource under `Configured by`, and `rig show --format json` reports it in that tool's `configured_by` array for each profile that selects the resource. The tool table gains a `CONFIGURED` column when the profile configures any selected tool.

## Declare a scheduled job

```toml
[scheduled-job.good-morning]
name = "Good morning"
purpose = "Show a daily workstation notification"
rationale = "A visible job makes scheduler failures easy to notice"
provider = "launchd"
locator = "example.good-morning"
platforms = ["macos"]
desired-state = "enabled"
program = [
  "/usr/bin/osascript",
  "-e",
  "display notification \"Ready\"",
]
schedule.calendar = ["hour=8,minute=0"]
run-policy = "scheduled-only"
priority = "background"
standard-output = "~/Library/Logs/example.good-morning.log"
standard-error = "~/Library/Logs/example.good-morning.log"
profiles = ["workstation"]
```

Use `schedule.interval = "3600"` instead of `schedule.calendar` for a positive interval in seconds. Calendar entries accept comma-separated decimal pairs for `minute`, `hour`, `day`, `weekday`, and `month`. Declare exactly one schedule form.

A job whose program is `rig upgrade --unattended` keeps every declared manager current on one schedule; [Upgrade without watching](unattended-updates.md) carries that recipe and what the run records.

## Name a resource so its owner is obvious

A `locator` is the native label, and `~/Library/LaunchAgents` holds Rig's rendered agents beside every agent an installer put there itself. Give the labels you invent a reverse-DNS form carrying `rig` as their last element before the identifier — `uk.me.kris.rig.good-morning` for `[scheduled-job.good-morning]` — so the label, the file name, and the `rig status` row all read the same, and the managed agents sort together.

Keep a label its own vendor defines. Adopting `sh.example.daemon` unchanged is what stops that tool installing a second agent of its own alongside Rig's, so the prefix is a convention for new labels rather than a rule applied to every resource.

Ownership is therefore recorded in the file rather than in its name. Every rendered plist opens with a comment naming Rig and the declaration it came from, so `grep -l 'Managed by rig' ~/Library/LaunchAgents/*.plist` answers which agents Rig will replace or retire, including those keeping a vendor label.

## Present a resource in Login Items

macOS lists background agents in System Settings, under General, Login Items & Extensions. An agent appears there under the file name of the program it runs, never under its label, so `[scheduled-job.good-morning]` running `~/bin/report` is listed as `report`. Naming the program after the job is what makes that list legible. Name one or more application bundle identifiers to ask for the entry to be presented under an application instead:

```toml
associated-applications = ["com.example.ExampleApp"]
```

Rig renders these as `AssociatedBundleIdentifiers`. macOS decides whether to honour the association, and it honours one only for an agent whose own program carries a code signature: a shell script cannot carry one, so such an agent is recorded with no association and no developer name whatever bundle identifier it names, and keeps its program's file name and a generic icon. `sudo sfltool dumpbtm` shows which of the two happened. Treat the field as a request about presentation, never as a claim about what the agent runs.

## Declare a typed macOS setting

```toml
[setting.show-file-extensions]
name = "Show file extensions"
purpose = "Keep file identities visible in Finder"
rationale = "Visible extensions reduce ambiguity when working with source files"
provider = "macos-defaults"
platforms = ["macos"]
domain = "NSGlobalDomain"
key = "AppleShowAllExtensions"
value-type = "bool"
value = "true"
profiles = ["workstation"]
```

Add `tool = "ID"` when the setting configures one catalogue tool, such as an application's own preference domain.

The explicit value type lets Rig validate, compare, and apply the setting without a provider-owned YAML file or arbitrary workstation script.

String settings may use exact whole-value `~`, `~/...`, `$HOME`, or `$HOME/...` forms. File URLs may use exact `file://$HOME` forms. Rig does not expand embedded variables, unrelated environment names, or shell syntax.

## Declare a semantic Dock layout

A Dock layout names ordered items. Applications and folders retain their semantic options:

```toml
[dock-item.system-settings]
kind = "application"
path = "/System/Applications/System Settings.app"

[dock-item.downloads]
kind = "folder"
path = "~/Downloads"
view = "grid"
display = "folder"

[dock.primary]
name = "Primary Dock"
purpose = "Keep frequent workstation destinations in stable order"
rationale = "A semantic layout is portable across equivalent Macs"
provider = "macos-dock"
platforms = ["macos"]
items = ["system-settings", "downloads"]
profiles = ["workstation"]
```

### Share one Dock order across profiles

One layout can serve several machine profiles. Link a machine-specific item to the tool that owns it with `tool = "ID"`; each resolved profile then shows only the linked items whose tool it selects, in the declared order, while unlinked items always show:

```toml
[dock-item.lightroom]
kind = "application"
path = "/Applications/Adobe Lightroom Classic/Adobe Lightroom Classic.app"
tool = "lightroom"
```

The link only filters. It never selects the tool or makes the Dock wait for it. `rig show dock:primary --profile studio` lists each item's declared position, its compact position when included, or `excluded=profile` or `excluded=platform`.

Rig validates resolved item paths before replacing a selected Dock layout. A missing path for an excluded item is ignored; a missing path for an included item is drift. The same exact whole-value home forms are available for Dock paths; other text remains literal.

Status and doctor compare paths and order, then any folder `view` and `display` values you explicitly declared. An omitted attribute is not constrained. A manually changed declared view or display is drift, with a detail naming the item; inaccessible or ambiguous native evidence is unknown, not agreement. Observation reads one shared native Dock snapshot when needed and never changes the Dock. Check the reported difference and your intended declaration before applying a replacement layout.

## Observe a menu bar layout

A menu bar layout names the icons you expect, left to right, and whether each is shown. Rig observes it but never changes it: macOS gives no supported way to move another application's icon, so you rearrange icons yourself by holding Command and dragging them.

Each item names the preference domain that records the icon and the icon's autosave name. To find them, list the position keys in a candidate domain:

```sh
defaults read com.apple.controlcenter | grep 'NSStatusItem'
```

A line such as `"NSStatusItem Preferred Position Sound" = 325;` gives the autosave name `Sound`. Third-party applications usually record their icons in their own domain, often with names such as `Item-0`:

```toml
[menu-bar-item.dropbox]
domain = "com.getdropbox.dropbox"
autosave = "Item-0"
tool = "dropbox"

[menu-bar-item.sound]
domain = "com.apple.controlcenter"
autosave = "Sound"

[menu-bar-item.wifi]
domain = "com.apple.controlcenter"
autosave = "WiFi"
visible = false

[menu-bar.main]
name = "Main menu bar"
purpose = "Keep status icons in a predictable order"
rationale = "A stable order makes each icon quick to find"
provider = "macos-menu-bar"
platforms = ["macos"]
items = ["dropbox", "sound", "wifi"]
profiles = ["workstation"]
```

`visible` defaults to `true`; a hidden item takes no part in the order. A `tool` link filters the item by profile in the same way as a Dock item and never selects the tool.

Status and doctor read each domain once and report one finding:

- `present`: every visible item is shown in the declared order and every hidden item is hidden.
- `unknown` with `domain-unreadable:DOMAIN`: Rig could not read that domain, often because the application has never run.
- `missing` with `menu-bar-item-unplaced:ITEM`: the item should be shown but has no recorded position.
- `drifted` with `visibility:ITEM`: the item is shown when declared hidden, or hidden when declared shown.
- `drifted` with `order:EARLIER-before-LATER`: the first pair of visible items that sit in the wrong order.

`rig apply` skips a menu bar layout with `observe-only`, prints a reminder to Command-drag the icons, and does not count it as a failure. `rig show menu-bar:main` lists each item, its domain and autosave name, its visibility and its compact position, or why the profile excludes it.

## Restrict a listener to the tailnet

Some macOS listeners, such as Screen Sharing on port 5900, bind every address and offer no setting to bind one interface. A `[firewall.ID]` declaration keeps chosen ports reachable from loopback and from other devices on your tailnet, and blocks them from any other network:

```toml
[firewall.screen-sharing-tailnet]
name = "Screen Sharing on the tailnet only"
purpose = "Keep remote screen sessions off shared networks"
rationale = "Screen Sharing listens on every address and macOS cannot bind it to one interface"
provider = "macos-pf"
locator = "org.example.rig.firewall.screen-sharing"
platforms = ["macos"]
ports = ["tcp:5900", "udp:5900"]
allow = ["tailnet"]
```

`tailnet` means a source in Tailscale's ranges, `100.64.0.0/10` or `fd7a:115c:a1e0::/48`, sent to your Mac's own tailnet address. Rig reads both of your Mac's tailnet addresses, IPv4 and IPv6, from `ifconfig` each time it checks or applies the firewall, and writes them into the rules. A neighbour on a carrier-grade NAT or hotspot network that hands out `100.64.0.0/10` addresses therefore cannot reach the port by scanning that network.

This is tailnet-only by address, not a guarantee that a connection came through Tailscale. The rule names no interface, because Tailscale's interface name changes from boot to boot. A host on the same local network that deliberately sends to your Mac's tailnet address through that network still passes, over TCP as well as UDP. On an untrusted shared network, turn Screen Sharing or the other listener off.

If Rig cannot find your Mac's tailnet addresses, for example because Tailscale is not running, it reports the firewall as `unknown` with `tailnet-address-undiscoverable` and apply changes nothing. A firewall already installed keeps working, because Tailscale keeps a machine's addresses for its lifetime. If those addresses do change, status reports `tailnet-address-stale` until the next `rig apply --sudo` rewrites them. Each port is `tcp:N` or `udp:N`. Rig rejects port 22 for either protocol, because SSH is how you undo a mistake. `allow` accepts no other value, and the locator is a reverse-DNS label outside `com.apple`.

Rig writes two root-owned files and touches nothing else:

- `/etc/pf.anchors/LOCATOR`, a pf anchor with four rules per port: pass on `lo0`, pass IPv4 from the tailnet to your Mac's tailnet address, pass the same for IPv6, then block.
- `/Library/LaunchDaemons/LOCATOR.plist`, a system LaunchDaemon that loads the anchor as `com.apple/LOCATOR` at every boot and whenever `/etc/pf.conf` changes.

Rig never edits `/etc/pf.conf`, never uses the application firewall, and never flushes an anchor it does not own. The anchor sits beneath Apple's own `com.apple/*` anchor point, so a macOS update that restores `/etc/pf.conf` removes nothing Rig owns, and the daemon reloads the anchor afterwards.

Before you apply a firewall for the first time, keep this rollback to hand. It needs no Rig and works over SSH:

```sh
sudo launchctl bootout system/LOCATOR
sudo pfctl -a com.apple/LOCATOR -F all
```

The first command stops the daemon reloading the anchor; the second removes the loaded rules. The files stay until you delete the declaration and apply again, or remove them yourself.

Preview the rendered rules, files and commands, then apply with an attended administrator session:

```sh
rig show firewall:screen-sharing-tailnet
rig apply --target firewall:screen-sharing-tailnet --dry-run
rig apply --target firewall:screen-sharing-tailnet --sudo
```

Without `--sudo`, apply leaves a firewall that needs work untouched and reports it as skipped with `administrator-grant-required`. With the grant, Rig checks the rendered anchor with `pfctl -n` before installing anything, installs the files, loads the daemon, loads the anchor, then rereads the loaded rules and fails unless they match. A correct firewall needs no grant and no prompt.

Status and doctor never use administrator rights. They compare both files with what Rig would render, read the daemon's load state and last exit code, and check whether a declared port listens on every address. A matching firewall reports `present` with `kernel-rules-unverified`, because reading loaded pf rules needs root; `apply --sudo` checks them on every run. A port observed listening on every address while the firewall is missing or drifted adds `listening-all-addresses,kernel-rules-unverified` to the observation detail, including the full doctor finding (the status table may wrap it). That is a point-in-time `netstat` observation, which a socket-activated listener such as Screen Sharing may show in one run and not the next, and the loaded pf rules were not read, as `rig show firewall:ID` says beside it; it does not prove the port is reachable from beyond the tailnet, and its absence does not prove the firewall has been repaired.

Deleting the declaration and applying with `--sudo` unloads the daemon, flushes only Rig's anchor and removes its two files. pf stays enabled: other components may rely on it, and Apple's anchors alone filter nothing. Removing the firewall from a profile while the catalogue still declares it retires nothing.

On Linux, declare the same restriction with the `linux-nftables` provider and `platforms = ["linux"]`. A profile serving both platforms holds one declaration for each, with the same ports; Rig selects the one for the running platform:

```toml
[firewall.dev-server-tailnet]
name = "Development server on the tailnet only"
purpose = "Keep agent-started listeners off the VPC and the internet"
rationale = "Development servers bind every address by default"
provider = "linux-nftables"
locator = "org.example.rig.firewall.dev-server"
platforms = ["linux"]
ports = ["tcp:3000"]
allow = ["tailnet"]
```

Rig writes two root-owned files and owns one nftables table, `inet rig_NAME`, where NAME is the locator with each `.` and `-` replaced by `_`:

- `/etc/rig/firewall/LOCATOR.nft`, the table with one `input` chain whose policy is accept and four rules per port: accept on `lo`, accept IPv4 tailnet to tailnet, accept IPv6 tailnet to tailnet, then drop.
- `/etc/systemd/system/LOCATOR.service`, a unit that loads the table at every boot, after `nftables.service` and `ufw.service`, and deletes only its own table when stopped.

The chain drops nothing but the declared ports, so it never blocks SSH or another service. Rig never runs `ufw` or `iptables`, never edits `/etc/nftables.conf`, and never flushes the ruleset. If `ufw` is active it keeps governing every other port, and a `ufw` deny on a declared port still wins. Restarting `nftables.service` by hand flushes the whole ruleset, including Rig's table, until the next boot or `rig apply --sudo`. Install the `nftables` package first; without `nft`, apply reports the firewall unavailable. Do not declare Tailscale's own UDP port 41641: peers would fall back to relays. Ports published from a container through a bridge pass the `forward` hook and are not restricted.

Keep this rollback to hand. It needs no Rig and works over Tailscale SSH:

```sh
sudo systemctl disable --now LOCATOR.service
sudo nft delete table inet rig_NAME
```

Apply and preview exactly as on macOS. With the grant, Rig checks the rendered table with `nft -c` before installing anything, installs the files, reloads systemd when the unit changed, enables and restarts the unit, then rereads the table with `nft list table` and fails unless it matches. Status and doctor compare both files, read the unit's state through `systemctl show`, and check listeners with `ss`; the drift reasons are `rules-missing`, `rules-changed`, `unit-missing`, `unit-changed`, `unit-not-enabled`, `unit-not-active` and `unit-result:RESULT`. Retirement disables and stops the unit, deletes only Rig's table and removes its two files.

## Select and inspect the workstation

A workstation is a complete profile, not a provider:

```toml
[profile.workstation]
name = "Workstation"
purpose = "Complete everyday machine intent"
kind = "complete"
```

When `workstation` is not the configured default, place `profiles = ["workstation"]` in each selected declaration. Then inspect the complete profile before mutation:

```sh
rig show --profile workstation
rig show service:example-daemon
rig show scheduled-job:good-morning
rig show setting:show-file-extensions
rig show dock:primary
rig show port:example-api
rig show firewall:screen-sharing-tailnet
rig status --profile workstation
rig doctor --profile workstation
rig apply --profile workstation --dry-run
```

Declaration queries are inert. Status and doctor only observe. Dry run preflights the complete plan and discloses programs, schedules, settings, ordered Dock items, paths, policies, and pending retirements without provider mutation or state writes.

## Order related resources

Use qualified `depends-on` references when one managed resource must reconcile before another:

```toml
[service.example-daemon]
# Other service fields appear above.
depends-on = ["setting:show-file-extensions"]

[scheduled-job.good-morning]
# Other scheduled-job fields appear above.
depends-on = ["service:example-daemon"]
```

Supported prefixes are `service:`, `scheduled-job:`, `setting:`, `dock:`, and `firewall:`. Rig selects dependencies transitively and produces a deterministic dependency-first plan. Missing targets and cycles fail during configuration loading. A failed resource blocks only its transitive dependants; independent resources remain available.

Dependencies cannot contain conditions, commands, or lifecycle hooks.

## Apply and retire resources

By default, `rig apply` reconciles the exact selected complete profile after full-plan preflight. For one change, preview `rig apply --target scheduled-job:good-morning --dry-run`, then omit `--dry-run` to reconcile only that job and any missing prerequisites. Repeat `--target` for several exact IDs; it composes with `--scope` by intersection. A port target selects its declared owner for reconciliation but does not materialise the port. A targeted apply never retires unrelated stale resources, and its receipt records only the resources it actually reconciled. Apply also stages supported selected manager prerequisites. It needs no bootstrap provider and accepts no arbitrary setup operations.

Rig records only the minimal evidence required to retire a previously managed long-lived resource safely. A receipt is not observed state or configuration authority. Retirement follows the catalogue, not profile membership: a native locator still declared with the same provider and resource kind for this platform is retained even when its resource is absent from the selected profile. Removing its declaration or changing its provider, kind or locator can make the former receipt entry eligible for retirement on a subsequent untargeted application, or on a targeted one that names it.

A former entry the catalogue no longer declares is retire-pending: `rig status` and `rig doctor` report it, and doctor names the one targeted apply that retires it, such as `rig apply --profile default --scope resources --target scheduled-job:old-sync`. Naming a retire-pending entry as a target retires exactly that resource, by the same path an untargeted apply uses, and touches nothing else: for a launchd job it unloads the job if loaded, removes its plist if present and drops the receipt row, so an entry with nothing left only loses its row. Preview with `--dry-run` first; a failed retirement keeps the row for a later attempt. Rig accepts such a target only while the receipt lists it and the catalogue no longer declares it for the platform; an ID that is neither selected nor retire-pending is still rejected, and so is a receipted resource the catalogue still declares outside the selected profile. A firewall retirement still needs `--sudo`, which doctor's command includes.

When `--scope` would exclude a missing prerequisite of a requested target, Rig rejects that selection before dispatch. Widen the scope or bring the prerequisite to `present` first.

A resource-local preflight finding prevents that resource from being invoked while independent resources may continue. Any selected resource failure withholds stale-resource retirement, but not the receipt: every live apply with resource work records the resources it completed and keeps every earlier entry it did not retire, so a failed or targeted run never makes Rig forget a resource it still runs. Always review `rig apply --dry-run` after changing profile membership.

If the apply history shows a selected service, scheduled job or firewall restriction applied successfully but the receipt lacks it, `rig doctor` lists it under Warnings as `unreceipted` and prints a `Receipt repair` command; a live apply prints the same warning. The command is a targeted `rig apply --scope resources` naming exactly those resources: it retires nothing, and it reloads a launchd job only if its installed plist or load state differs from the declaration. Preview it with `--dry-run` first.

For log inspection, restart, or running one scheduled job, use the component's documented native command. Rig has no public imperative action runner. Use an [external provider](provider-actions.md) only when a built-in provider cannot express the required observation or desired-state application.
