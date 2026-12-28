#!/usr/bin/env python3
"""Trigger a FileChooser request and print the response.

  test_request.py frontend|backend|save [options]

Old positional modes still work (frontend=OpenFile via portal frontend,
backend=direct to impl, save=frontend SaveFile). Extra flags shape the
request for Phase 1 tests:

  --method OpenFile|SaveFile|SaveFiles
  --folder PATH          current_folder
  --current-file PATH    current_file
  --current-name NAME    current_name (SaveFile)
  --files a.txt,b.txt    files (SaveFiles)
  --multiple --directory
  --filter "Images:*.png,*.jpg"   (repeatable; glob patterns)
  --accept-label LABEL
  --title TITLE
  --choice id:Label:true          boolean choice
  --choice id:Label:a=A,b=B:a     option choice, initial a
  --timeout SECONDS
"""
import argparse
import os
import sys

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument("mode", nargs="?", default="frontend",
                choices=["frontend", "backend", "save"])
ap.add_argument("--method", default=None)
ap.add_argument("--folder")
ap.add_argument("--current-file")
ap.add_argument("--current-name")
ap.add_argument("--files")
ap.add_argument("--multiple", action="store_true")
ap.add_argument("--directory", action="store_true")
ap.add_argument("--filter", action="append", default=[])
ap.add_argument("--accept-label")
ap.add_argument("--title", default="RyoPick test")
ap.add_argument("--choice", action="append", default=[])
ap.add_argument("--timeout", type=int, default=120)
args = ap.parse_args()

method = args.method or ("SaveFile" if args.mode == "save" else "OpenFile")


def ay(path):
    return GLib.Variant("ay", os.fsencode(path) + b"\0")


options = {}
if args.folder:
    options["current_folder"] = ay(args.folder)
if args.current_file:
    options["current_file"] = ay(args.current_file)
if args.current_name:
    options["current_name"] = GLib.Variant("s", args.current_name)
if args.files:
    options["files"] = GLib.Variant(
        "aay", [os.fsencode(f) + b"\0" for f in args.files.split(",")])
if args.multiple:
    options["multiple"] = GLib.Variant("b", True)
if args.directory:
    options["directory"] = GLib.Variant("b", True)
if args.accept_label:
    options["accept_label"] = GLib.Variant("s", args.accept_label)
if args.filter:
    filters = []
    for spec in args.filter:
        name, _, globs = spec.partition(":")
        filters.append((name, [(0, g) for g in globs.split(",") if g]))
    options["filters"] = GLib.Variant("a(sa(us))", filters)
    options["current_filter"] = GLib.Variant("(sa(us))", filters[0])
if args.choice:
    choices = []
    for spec in args.choice:
        parts = spec.split(":")
        cid, label = parts[0], parts[1]
        if len(parts) == 3:  # boolean
            choices.append((cid, label, [], parts[2]))
        else:                # id:Label:a=A,b=B:initial
            opts = [tuple(o.split("=", 1)) for o in parts[2].split(",")]
            choices.append((cid, label, opts, parts[3]))
    options["choices"] = GLib.Variant("a(ssa(ss)s)", choices)

bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()
result = {}


def on_response(_conn, _sender, _path, _iface, _signal, params):
    response, results = params.unpack()
    result["response"] = response
    result["results"] = results
    loop.quit()


if args.mode == "backend":
    handle = "/org/freedesktop/portal/desktop/request/ryopicktest1"
    bus.call(
        "org.freedesktop.impl.portal.desktop.ryopick",
        "/org/freedesktop/portal/desktop",
        "org.freedesktop.impl.portal.FileChooser", method,
        GLib.Variant("(osssa{sv})", (handle, "ryopick.test", "",
                                      args.title, options)),
        GLib.VariantType("(ua{sv})"), Gio.DBusCallFlags.NONE,
        args.timeout * 1000, None,
        lambda _b, res: (result.update(
            zip(("response", "results"), bus.call_finish(res).unpack())),
            loop.quit()))
else:
    token = "ryopicktest1"
    sender = bus.get_unique_name()[1:].replace(".", "_")
    handle = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"
    bus.signal_subscribe(
        "org.freedesktop.portal.Desktop", "org.freedesktop.portal.Request",
        "Response", handle, None, Gio.DBusSignalFlags.NONE, on_response)
    options["handle_token"] = GLib.Variant("s", token)
    options["modal"] = GLib.Variant("b", True)
    reply = bus.call_sync(
        "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
        "org.freedesktop.portal.FileChooser", method,
        GLib.Variant("(ssa{sv})", ("", args.title, options)),
        GLib.VariantType("(o)"), Gio.DBusCallFlags.NONE, 10000, None)
    print(f"handle: {reply.unpack()[0]}", flush=True)

GLib.timeout_add_seconds(args.timeout,
                         lambda: (result.setdefault("response", "timeout"),
                                  loop.quit(), False)[2])
loop.run()
print(f"response={result.get('response')} results={result.get('results')}")
sys.exit(0 if result.get("response") != "timeout" else 1)
