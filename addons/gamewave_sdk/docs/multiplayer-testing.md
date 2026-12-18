# Test a game's multiplayer behavior

Use the CLI's local `test` command to run a game-owned GDScript case against
the project's real main scene, one authoritative server and one or two headless
clients. The command owns process setup, isolated saves, deadlines, network
impairment and a structured report. Read `gamewave_cli test --help` for command
options and SDK source selection.

The optional developer-tool package is installed only into a temporary test
project. It does not add an Autoload, test controller or impairment hook to the
game's normal entry. The original project, SDK lock and release output are not
rewritten. Fixed SDK revisions must be installed through the CLI; do not copy
addon directories or select a different SDK merely to make a test run.

## Write one case

Add a game-owned script under `tests/`, extending `RefCounted` and implementing
`run(test)`. This same case runs separately in the `server`, `client1` and
`client2` roles. The supplied context exposes `scene` (the actual main scene),
`session` (the current public client session), and `server` (the public server
entry). Client and authority state are observed separately. For example:

```gdscript
extends RefCounted

func run(test) -> void:
    if test.role == "server":
        await test.wait_until(
            func() -> bool: return test.server != null and test.server.players().size() == 2,
            "Two players admitted by the authority")
        return
    if not await test.wait_until(
        func() -> bool: return test.session != null and test.session.is_ready(),
        "Gameplay READY"):
        return
    await test.wait_until(
        func() -> bool: return test.session.online_count == 2,
        "Client receives the admitted roster")
```

Keep the context argument untyped and the case self-contained, so ordinary
editing does not require test-package classes or parent scripts. Add
`tests/.gdignore` to hide cases from ordinary editor imports if desired; the
driver loads the selected script explicitly.

The two-client example assumes the default client count. A one-client case
must assert one admitted player instead. Ordinary connection readiness does
not establish that a map, inventory, round or interaction is usable: wait for
the game's actual prerequisites before invoking its gameplay methods.

Put business actions and assertions in this case. Call the same input,
interaction or game methods that gameplay uses, then assert both authority
results and eventual client observations. Do not implement a second fake
session, manipulate private runtime state, or count success receipts as proof
that damage, loot or persistence was committed.

`test.check(condition, label)` records a named assertion. Return after a false
result. `await test.wait_until(predicate, label, seconds)` checks a bounded
condition instead of sleeping for an assumed network delay. Cross-process
barriers use `test.mark(name, value)` and `await test.wait_mark(name, role)`;
these are run-scoped local observations, never gameplay messages.

The developer package includes a complete public-session leave/rejoin case.
Use a small real game map for routine checks, and run the complete scene when
the change affects its content or entry path.

## Network and result boundaries

Run the same case on the clean network and an impaired preset such as
`bad-wifi`. Impairment includes latency, jitter, loss and reordering. The
existing reliable-channel semantics are preserved; the protocol stress switches
for deliberately dropping or duplicating reliable messages are not realistic
network-quality presets. Fixed seeds do not promise identical game scheduling
across machines. Reports retain the chosen profile and injection counters;
an impaired run without a live injector is a failure.

The runner prepares one shared import cache, using the template's two-pass cold
import when custom fonts/themes require it. Each live
process has separate writable cache and `user://` data. Cases are bounded by
one total deadline, and every runner-owned process is reaped on failure.
Keep tests serial to avoid multiplying game resource costs.

A passing local ENet case does not establish browser/WebRTC, public TURN,
managed admission, cloud saves or production capacity. Add the corresponding
acceptance when those paths change. A process exit code alone is not a pass:
the case must finish with valid reports and no Godot script errors.

## Keep test tools out of releases

Use the template release builder's test-isolation check for Web, native and
server PCKs. It checks actual exported resources and effective entry/Autoload
configuration. Custom exporters must run the same check. Test scripts belong
under the game's excluded `tests/` directory, and production scripts must not
preload them or reference developer-tool classes. The absence of a runtime
enable flag is not a substitute for inspecting the final release artifacts.
