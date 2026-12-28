#!/usr/bin/env python3
"""Trigger a FileChooser request and print the response.

  test_request.py frontend   via org.freedesktop.portal.Desktop (real route)
  test_request.py backend    direct to the RyoPick impl backend
  test_request.py save       frontend SaveFile instead of OpenFile

The picker window appears; cancel it (Esc / Cancel) and this prints
response=1. Timeout 120s.
"""
import sys

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

mode = sys.argv[1] if len(sys.argv) > 1 else "frontend"
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()
result = {}


def on_response(_conn, _sender, _path, _iface, _signal, params):
    response, results = params.unpack()
    result["response"] = response
    result["results"] = results
    loop.quit()


if mode == "backend":
    handle = "/org/freedesktop/portal/desktop/request/ryopicktest1"
    bus.call(
        "org.freedesktop.impl.portal.desktop.ryopick",
        "/org/freedesktop/portal/desktop",
        "org.freedesktop.impl.portal.FileChooser", "OpenFile",
        GLib.Variant("(osssa{sv})", (handle, "ryopick.test", "",
                                      "RyoPick Phase 0 test", {})),
        GLib.VariantType("(ua{sv})"), Gio.DBusCallFlags.NONE, 120000, None,
        lambda _b, res: (result.update(
            zip(("response", "results"), bus.call_finish(res).unpack())),
            loop.quit()))
else:
    method = "SaveFile" if mode == "save" else "OpenFile"
    token = "ryopicktest1"
    sender = bus.get_unique_name()[1:].replace(".", "_")
    handle = f"/org/freedesktop/portal/desktop/request/{sender}/{token}"
    bus.signal_subscribe(
        "org.freedesktop.portal.Desktop", "org.freedesktop.portal.Request",
        "Response", handle, None, Gio.DBusSignalFlags.NONE, on_response)
    options = {"handle_token": GLib.Variant("s", token), "modal": GLib.Variant("b", True)}
    if method == "SaveFile":
        options["current_name"] = GLib.Variant("s", "untitled.txt")
    reply = bus.call_sync(
        "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
        "org.freedesktop.portal.FileChooser", method,
        GLib.Variant("(ssa{sv})", ("", "RyoPick Phase 0 test", options)),
        GLib.VariantType("(o)"), Gio.DBusCallFlags.NONE, 10000, None)
    print(f"handle: {reply.unpack()[0]}", flush=True)

GLib.timeout_add_seconds(120, lambda: (result.setdefault("response", "timeout"),
                                      loop.quit(), False)[2])
loop.run()
print(f"response={result.get('response')} results={result.get('results')}")
