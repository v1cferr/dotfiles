"""android-iac: observe an Android phone over ADB and compare it with its declaration. Read-only."""

from __future__ import annotations

import argparse
import functools
import getpass
import json
import os
import sys
from typing import Any, Optional, Sequence

import apply
import apps
import compare
import hardware
import plan
import session
import state
import write
from adb import ENDPOINT, Adb, AdbError, NoDevice, Runner, subprocess_runner
from doctor import Pin, doctor
from parse import Device
from spec import Spec, SpecError, load

ENV_ERROR = 2
ORDER = [compare.Status.DRIFT, compare.Status.MANUAL, compare.Status.UNKNOWN,
         compare.Status.UNSUPPORTED, compare.Status.IN_SYNC]


def _table(fs: list[compare.Finding], only_problems: bool) -> str:
    rows = [f for s in ORDER for f in fs if f.status is s and not (only_problems and s is compare.Status.IN_SYNC)]
    lines = []
    for f in rows:
        d = f.as_dict()
        exp = "unset" if f.expected is None else d["expected"]
        obs = "unset" if f.observed is None and f.status is not compare.Status.UNKNOWN else d["observed"] or "?"
        if f.status is compare.Status.IN_SYNC and f.check.endswith(" (local)"):
            continue  # the apps in line are one row below; each app that is not gets its own
        lines.append(f"{f.status.value:<12} {d['check']:<52} {obs} (want {exp})" + (f"  {d['note']}" if f.note else ""))
    apps = [f for f in fs if f.check.endswith(" (local)")]
    ok = sum(f.status is compare.Status.IN_SYNC for f in apps)
    if ok and not only_problems:
        lines.append(f"{'in-sync':<12} {'apps (local)':<52} {ok} of {len(apps)} enabled (`--json` lists them)")
    return "\n".join(lines)


def _summary(fs: list[compare.Finding]) -> str:
    counts = {s: sum(f.status is s for f in fs) for s in ORDER}
    return ", ".join(f"{n} {s.value}" for s, n in counts.items() if n)


def main(argv: Optional[Sequence[str]] = None, runner: Optional[Runner] = None) -> int:
    ap = argparse.ArgumentParser(prog="android-iac", description=__doc__)
    ap.add_argument("--spec", help="the declared state as JSON (default: the packaged host spec)")
    ap.add_argument("--local", help="the private overlay (default: $XDG_CONFIG_HOME/android-iac/local.json)")
    ap.add_argument("--device", help="which declared device (a hosts/ folder name; default: the phone)")
    ap.add_argument("--transport-id", help="which device, when several are attached (see doctor)")
    sub = ap.add_subparsers(dest="command", required=True)
    sub.add_parser("doctor", help="check adb, the connection, the authorization and the spec")
    aud = sub.add_parser("audit", help="the whole session in one go: connect (pairing if needed), doctor, "
                         "inspect, diff, plan and its dry run, disconnect")
    aud.add_argument("--endpoint", help="IPv4:port from the device's Wireless debugging screen, for a "
                     "device with no fixed address (default: pick among the ones mDNS finds)")
    ins = sub.add_parser("inspect", help="a sanitized report of the device")
    ins.add_argument("--json", action="store_true")
    hw = sub.add_parser("hardware", help="a sanitized hardware and OS report (CPU, memory, display, "
                        "battery, connectivity, sensor types, security); never raw output")
    hw.add_argument("--json", action="store_true")
    for name, text in (("diff", "every declared check, against the device"),
                       ("verify", "only what is not in sync, and an exit code for scripts")):
        p = sub.add_parser(name, help=text)
        p.add_argument("--json", action="store_true")
    aps = sub.add_parser("apps", help="the enabled third-party apps as the local overlay's mustBeInstalled")
    aps.add_argument("--save", action="store_true", help="write them to the local overlay (never the repo)")
    pl = sub.add_parser("plan", help="the changes that would bring the managed items in line; saved, never run")
    pl.add_argument("--json", action="store_true")
    apl = sub.add_parser("apply", help="run a rehearsed plan on the phone, one verified step at a time")
    apl.add_argument("plan", nargs="?", help="the plan file (default: the latest saved plan)")
    apl.add_argument("--dry-run", action="store_true", help="print the exact commands, run none")
    apl.add_argument("--json", action="store_true")
    apl.add_argument("--verbose", action="store_true", help="with --dry-run: each exact adb command and its undo")
    sub.add_parser("rollback", help="undo what an apply did, newest first").add_argument(
        "journal", nargs="?", help="the journal (default: the latest)")
    for p in (ins, *[sub.choices[n] for n in ("diff", "verify")]):
        p.add_argument("--permissions", action="store_true",
                       help="also read each third-party app's granted permissions (slower)")
    args = ap.parse_args(argv)
    if args.spec and args.device:
        ap.error("--spec and --device name two declarations: pass one")

    serial_set = "ANDROID_SERIAL" in os.environ
    adb = Adb(runner or subprocess_runner())  # device listing only: every read goes through a pin
    if args.command == "doctor":
        return doctor(adb, args.spec, args.local, args.transport_id, args.device,
                      _pinner(runner, False, serial_set, args.transport_id))
    try:
        spec, overlay = load(args.spec, args.local, args.device)
    except SpecError as e:
        print(f"android-iac: spec: {e}", file=sys.stderr)
        return ENV_ERROR
    pin = _pinner(runner, bool(spec.managed), serial_set, args.transport_id)
    if args.command == "audit":
        return audit(adb, spec, (args.spec, args.local), overlay is not None, args.transport_id, runner,
                     device=args.device, endpoint=args.endpoint)
    try:
        target = pin(state.select(adb, args.transport_id, serial_set, spec.model))
        observed = state.observe(target, spec, getattr(args, "permissions", False))
        if args.command == "hardware":
            return _hardware(target, observed, args.json)
        if args.command == "plan":
            return plan.run(spec, observed, args.json)
        if args.command == "apps":
            return apps.run(observed, args.save, args.local)
        if args.command == "apply" and args.dry_run:
            return apply.dry_run(spec, observed, args.plan, args.json, args.verbose)
        if args.command in ("apply", "rollback"):
            ask: write.Ask = functools.partial(_ask, secret=False)
            if args.command == "apply":
                return write.run_apply(spec, observed, target, args.plan, ask)
            return write.run_rollback(target, args.journal, ask)
        if args.command == "inspect":
            report = state.report(target, observed)
            if args.json:
                print(json.dumps(report, indent=2, sort_keys=True))
            else:
                _print_inspect(report)
            return 0
    except AdbError as e:
        print(f"android-iac: {e}", file=sys.stderr)
        return ENV_ERROR
    return _compare(spec, observed, overlay is not None, args.command == "verify", args.json)


def _pinner(runner: Optional[Runner], writable: bool, serial_set: bool, transport_id: Optional[str]) -> Pin:
    """An Adb bound to the selected device by transport id, so a second device that connects
    mid-run cannot receive a read. ANDROID_SERIAL alone is honored as adb's own selection."""
    def pin(d: Device) -> Adb:
        tid = d.transport_id if (transport_id is not None or not serial_set) else None
        return Adb(runner or subprocess_runner(["-t", tid] if tid else []), writable)
    return pin


def _hardware(adb: Adb, o: state.Observed, as_json: bool) -> int:
    report = hardware.report(o.hardware or hardware.read(adb, o.props), o.props)
    if as_json:
        print(json.dumps(report, indent=2, sort_keys=True))
        return 0
    for section, values in report.items():
        print(f"[{section}]")
        items = values.items() if isinstance(values, dict) else [("types", values)]
        for k, v in items:
            shown = "unknown" if v is None or v == [] or v == {} else ", ".join(map(str, v)) if isinstance(v, list) else v
            print(f"  {k:<20} {shown}")
    print("\nNo raw command output is kept or printed; a value that could not be read says unknown.")
    return 0


def _ask(prompt: str, secret: bool) -> str:
    if not sys.stdin.isatty():  # a timer: waiting for an answer nobody gives would hang it
        raise AdbError("the phone needs a person (wireless debugging off, or a new pairing): run `android-iac audit` by hand")
    return getpass.getpass(prompt) if secret else input(prompt)


def audit(adb: Adb, spec: Spec, paths: tuple[Optional[str], Optional[str]], has_overlay: bool, transport_id: Optional[str],
          runner: Optional[Runner], ask: session.Ask = _ask, browse: session.Browse = session.avahi_browse,
          device: Optional[str] = None, endpoint: Optional[str] = None) -> int:
    """One command for a whole session. A device already attached is used and left attached; one
    this run connected is disconnected at the end, whatever happened."""
    opened = None
    serial_set = "ANDROID_SERIAL" in os.environ
    pin = _pinner(runner, bool(spec.managed), serial_set, transport_id)
    try:
        try:
            chosen = state.select(adb, transport_id, serial_set, spec.model)
        except NoDevice:
            address, port = _where(spec, endpoint, ask, browse)
            opened = session.open_session(adb, address, ask, browse, port)
            chosen = state.select(adb, None, serial_set, spec.model)
        target = pin(chosen)
        print("== doctor ==")
        if doctor(adb, *paths, chosen.transport_id, device, lambda _: target) == 2:
            return ENV_ERROR
        observed = state.observe(target, spec)
        print("\n== inspect ==")
        _print_inspect(state.report(target, observed))
        if spec.hardware is not None:
            print("\n== hardware ==")
            _hardware(target, observed, False)
        print("\n== diff ==")
        code = _compare(spec, observed, has_overlay, False, False)
        if spec.managed:
            print("\n== plan ==")
            if plan.run(spec, observed, False) == 1:
                print("\n== apply --dry-run ==")  # a fresh read, as a rehearsal requires
                apply.dry_run(spec, state.observe(target, spec), None, False)
        return code
    except AdbError as e:
        print(f"android-iac: {e}", file=sys.stderr)
        return ENV_ERROR
    finally:
        session.close_session(adb, opened)


def _where(spec: Spec, endpoint: Optional[str], ask: session.Ask, browse: session.Browse) -> tuple[str, Optional[str]]:
    """Where to connect: --endpoint, else the declared fixed address, else a CHOICE among what mDNS
    announces (never a guess: the identity check refuses the wrong device after connecting)."""
    if endpoint is not None:
        if not ENDPOINT.match(endpoint):
            raise AdbError(f"--endpoint: not IPv4:port: {endpoint!r}")
        address, port = endpoint.rsplit(":", 1)
        return address, port
    if spec.address is not None:
        return spec.address, None
    found = session.endpoints(browse)
    if not found:
        answer = ask(f"No device announces wireless debugging. {spec.name}'s IP address & Port, "
                     "from its Wireless debugging screen: ", False).strip()
        return _where(spec, answer, ask, browse)
    print(f"{spec.name} has no fixed address; wireless debugging is announced at:")
    for i, ep in enumerate(found, 1):
        print(f"  {i}. {ep}")
    pick = ask(f"Which one is {spec.name}? (the number; check the device's Wireless debugging screen): ", False).strip()
    if not (pick.isdigit() and 1 <= int(pick) <= len(found)):
        raise AdbError(f"not one of 1-{len(found)}: {pick!r}")
    return _where(spec, found[int(pick) - 1], ask, browse)


def _compare(spec: Spec, observed: state.Observed, has_overlay: bool, only_problems: bool, as_json: bool) -> int:
    fs = compare.findings(spec, observed)
    code = compare.exit_code(fs)
    if as_json:
        print(json.dumps({"spec": spec.name, "exit": code, "findings": [f.as_dict() for f in fs]}, indent=2))
        return code
    print(_table(fs, only_problems) or "everything declared is in sync")
    print(f"\n{spec.name}: {_summary(fs)}")
    if not has_overlay:
        print("no local overlay: private apps were not checked (see `android-iac doctor`)")
    return code


def _print_inspect(r: dict[str, Any]) -> None:
    for section in ("device", "boot"):
        print(f"[{section}]")
        for k, v in r[section].items():
            print(f"  {k:<18} {v}")
    print(f"[security]\n  {'nfc':<18} {r['nfc']}\n  {'lockScreenDisabled':<18} {r['lockScreenDisabled']}")
    pk = r["packages"]
    print("[packages]")
    for k, v in pk.items():
        print(f"  {k:<18} {'unknown' if v is None else len(v)}")
    print("\nThe full report, settings and package names included: `android-iac inspect --json`.")
    print("It is personal: keep it out of the repo.")


def run() -> int:
    """The entry point: Ctrl-C ends with the shell's 130, not a traceback."""
    try:
        return main()
    except KeyboardInterrupt:
        print("\ninterrupted", file=sys.stderr)
        return 130


if __name__ == "__main__":
    sys.exit(run())
