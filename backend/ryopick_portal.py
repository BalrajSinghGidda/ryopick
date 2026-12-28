#!/usr/bin/env python3
"""RyoPick: xdg-desktop-portal FileChooser backend.

Implements org.freedesktop.impl.portal.FileChooser (OpenFile/SaveFile/
SaveFiles) on the session bus as org.freedesktop.impl.portal.desktop.ryopick.
Each request launches the Quickshell picker (../picker/shell.qml), passing a
JSON request file and reading a JSON result file back.

The picker does navigation/selection/save itself (FolderListModel) and
writes the result file: {"response": 0, "uris": [...],
"choices": [[id, value], ...]}. Exiting without a result = cancelled.
"""
import json
import os
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.parse import unquote, urlparse

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

BUS_NAME = "org.freedesktop.impl.portal.desktop.ryopick"
OBJECT_PATH = "/org/freedesktop/portal/desktop"
PROJECT_DIR = Path(__file__).resolve().parent.parent
PICKER_DIR = Path(os.environ.get("RYOPICK_PICKER_DIR", PROJECT_DIR / "picker"))
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "ryopick"
LOG_FILE = STATE_DIR / "portal.log"
STATE_FILE = STATE_DIR / "state.json"
RECENT_FILE = (Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
               / "recently-used.xbel")

INTROSPECTION = """
<node>
  <interface name="org.freedesktop.impl.portal.FileChooser">
    <method name="OpenFile">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFile">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
    <method name="SaveFiles">
      <arg type="o" name="handle" direction="in"/>
      <arg type="s" name="app_id" direction="in"/>
      <arg type="s" name="parent_window" direction="in"/>
      <arg type="s" name="title" direction="in"/>
      <arg type="a{sv}" name="options" direction="in"/>
      <arg type="u" name="response" direction="out"/>
      <arg type="a{sv}" name="results" direction="out"/>
    </method>
  </interface>
  <interface name="org.freedesktop.impl.portal.Request">
    <method name="Close"/>
  </interface>
</node>
"""

PLACES = [
    ("Home", "~"),
    ("Downloads", "~/Downloads"),
    ("Documents", "~/Documents"),
    ("Pictures", "~/Pictures"),
    ("Projects", "~/Projects"),
]


def log(msg):
    line = f"{time.strftime('%Y-%m-%dT%H:%M:%S')} {msg}"
    print(line, flush=True)
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        with LOG_FILE.open("a") as fh:
            fh.write(line + "\n")
    except OSError:
        pass


def load_state():
    try:
        state = json.loads(STATE_FILE.read_text())
        return state if isinstance(state, dict) else {}
    except (OSError, ValueError):
        return {}


def save_state(state):
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        STATE_FILE.write_text(json.dumps(state))
    except OSError as exc:
        log(f"save_state: {exc}")


def recent_files(limit=50):
    """Newest-first existing files from recently-used.xbel (GTK recents)."""
    try:
        root = ET.parse(RECENT_FILE).getroot()
    except (OSError, ET.ParseError):
        return []
    newest = {}
    for bm in root.iter("bookmark"):
        href = bm.get("href") or ""
        parsed = urlparse(href)
        if parsed.scheme != "file":
            continue
        path = unquote(parsed.path)
        if not path:
            continue
        stamp = bm.get("visited") or bm.get("modified") or bm.get("added") or ""
        if stamp > newest.get(path, ""):
            newest[path] = stamp
    out = sorted(((stamp, path) for path, stamp in newest.items()), reverse=True)
    entries = []
    for _stamp, path in out:
        try:
            st = os.stat(path)
        except OSError:
            continue
        if not Path(path).is_file():
            continue
        entries.append({
            "name": Path(path).name,
            "path": path,
            "is_dir": False,
            "size": st.st_size,
            "mtime": int(st.st_mtime),
        })
        if len(entries) >= limit:
            break
    return entries


def variant_to_python(v):
    """Unpack a GLib.Variant into JSON-safe python (bytes -> str path)."""
    t = v.get_type_string()
    if t == "ay":
        return bytes(v.get_bytestring()).decode("utf-8", "surrogateescape").rstrip("\0")
    if t == "aay":
        return [bytes(b).decode("utf-8", "surrogateescape").rstrip("\0")
                for b in v.unpack()]
    return v.unpack()


def parse_options(options_variant):
    opts = {}
    for i in range(options_variant.n_children()):
        item = options_variant.get_child_value(i)
        key = item.get_child_value(0).get_string()
        opts[key] = variant_to_python(item.get_child_value(1).get_variant())
    return opts


def list_folder(folder):
    entries = []
    try:
        with os.scandir(folder) as scan:
            for entry in scan:
                if entry.name.startswith("."):
                    continue
                try:
                    st = entry.stat()
                    is_dir = entry.is_dir()
                except OSError:
                    continue
                entries.append({
                    "name": entry.name,
                    "is_dir": is_dir,
                    "size": 0 if is_dir else st.st_size,
                    "mtime": int(st.st_mtime),
                })
    except OSError as exc:
        log(f"list_folder {folder}: {exc}")
    entries.sort(key=lambda e: (not e["is_dir"], e["name"].lower()))
    return entries[:300]


class Request:
    def __init__(self, mode, handle, app_id, parent_window, title, options, invocation):
        self.mode = mode
        self.handle = handle
        self.app_id = app_id
        self.parent_window = parent_window
        self.title = title
        self.options = options
        self.invocation = invocation
        self.proc = None
        self.tmpdir = None
        self.result_path = None
        self.request_reg_id = 0
        self.done = False


class Portal:
    def __init__(self, connection):
        self.connection = connection
        self.node_info = Gio.DBusNodeInfo.new_for_xml(INTROSPECTION)
        self.queue = []
        self.active = None
        connection.register_object(
            OBJECT_PATH,
            self.node_info.lookup_interface("org.freedesktop.impl.portal.FileChooser"),
            self.on_method_call, None, None)

    # -- D-Bus entry points -------------------------------------------------
    def on_method_call(self, _conn, _sender, _path, interface, method, params, invocation):
        if interface == "org.freedesktop.impl.portal.Request" and method == "Close":
            self.on_close(_path)
            invocation.return_value(None)
            return
        try:
            handle, app_id, parent_window, title = (params.get_child_value(i).unpack()
                                                    for i in range(4))
            options = parse_options(params.get_child_value(4))
        except Exception as exc:  # never leave the frontend hanging
            log(f"{method}: bad params: {exc!r}")
            invocation.return_value(GLib.Variant("(ua{sv})", (2, {})))
            return
        req = Request(method, handle, app_id, parent_window, title, options, invocation)
        log(f"{method} app_id={app_id!r} title={title!r} parent_window={parent_window!r} "
            f"options={json.dumps(options, default=str)}")
        try:
            req.request_reg_id = self.connection.register_object(
                handle,
                self.node_info.lookup_interface("org.freedesktop.impl.portal.Request"),
                self.on_method_call, None, None)
        except GLib.Error as exc:
            log(f"could not export Request at {handle}: {exc.message}")
        self.queue.append(req)
        self.pump()

    def on_close(self, handle_path):
        for req in list(self.queue):
            if req.handle == handle_path:
                log(f"Close for queued {req.mode} {handle_path}")
                self.queue.remove(req)
                self.finish(req, 2, {})
                return
        if self.active and self.active.handle == handle_path:
            log(f"Close for active {self.active.mode} {handle_path}")
            req = self.active
            if req.proc and req.proc.poll() is None:
                req.proc.terminate()
            self.finish(req, 2, {})

    # -- picker lifecycle ---------------------------------------------------
    def pump(self):
        if self.active is not None or not self.queue:
            return
        self.active = self.queue.pop(0)
        self.launch(self.active)

    def launch(self, req):
        current_file = req.options.get("current_file") or ""
        folder = req.options.get("current_folder") or ""
        if not folder and current_file:
            folder = str(Path(current_file).parent)
        state = load_state()
        if not folder:
            # app gave no starting point: reopen where Balraj last picked
            last = state.get("last_folder") or ""
            if last and Path(last).is_dir():
                folder = last
        if not folder or not Path(folder).is_dir():
            folder = str(Path.home())
        recents = []
        places = [{"name": n, "path": str(Path(p).expanduser())} for n, p in PLACES]
        if req.mode == "OpenFile" and not req.options.get("directory"):
            recents = recent_files()
            if recents:
                places.insert(0, {"name": "Recent", "path": "recent://"})
        payload = {
            "mode": req.mode,
            "title": req.title,
            "app_id": req.app_id,
            "parent_window": req.parent_window,
            "folder": folder,
            "accept_label": req.options.get("accept_label", ""),
            "current_name": req.options.get("current_name", ""),
            "current_file": current_file,
            "files": req.options.get("files", []),
            "multiple": bool(req.options.get("multiple", False)),
            "directory": bool(req.options.get("directory", False)),
            "modal": bool(req.options.get("modal", False)),
            "filters": req.options.get("filters", []),
            "current_filter": req.options.get("current_filter"),
            "choices": req.options.get("choices", []),
            "places": places,
            "recents": recents,
            "sort": state.get("sort") or "name",
            "entries": list_folder(folder),
        }
        runtime = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
        req.tmpdir = tempfile.mkdtemp(prefix="ryopick-", dir=runtime)
        request_path = Path(req.tmpdir) / "request.json"
        req.result_path = Path(req.tmpdir) / "result.json"
        request_path.write_text(json.dumps(payload))
        env = dict(os.environ,
                   RYOPICK_REQUEST=str(request_path),
                   RYOPICK_RESULT=str(req.result_path))
        try:
            STATE_DIR.mkdir(parents=True, exist_ok=True)
            picker_log = (STATE_DIR / "picker.log").open("ab")
            req.proc = subprocess.Popen(
                ["qs", "-p", str(PICKER_DIR)],
                env=env, stdout=picker_log, stderr=picker_log)
        except OSError as exc:
            log(f"failed to launch picker: {exc}")
            self.finish(req, 2, {})
            return
        log(f"picker launched pid={req.proc.pid} folder={folder}")
        GLib.timeout_add(100, self.poll, req)

    def poll(self, req):
        if req.done:
            return False
        if req.result_path.exists():
            try:
                result = json.loads(req.result_path.read_text())
            except (OSError, ValueError) as exc:
                log(f"bad result file: {exc}")
                result = {"response": 1}
            response = int(result.get("response", 1))
            results = {}
            if response == 0:
                uris = result.get("uris", [])
                results["uris"] = GLib.Variant("as", uris)
                choices = result.get("choices", [])
                if choices:
                    results["choices"] = GLib.Variant(
                        "a(ss)", [(str(c[0]), str(c[1])) for c in choices])
                if result.get("current_filter") is not None:
                    results["current_filter"] = GLib.Variant(
                        "(sa(us))", result["current_filter"])
                state = load_state()
                folder = result.get("folder") or ""
                if not folder or folder == "recent://" or not Path(folder).is_dir():
                    # e.g. picked from Recents: remember that file's folder
                    first = (result.get("uris") or [""])[0]
                    parsed = urlparse(first)
                    if parsed.scheme == "file" and parsed.path:
                        folder = str(Path(unquote(parsed.path)).parent)
                if folder and Path(folder).is_dir():
                    state["last_folder"] = folder
                if result.get("sort") in ("name", "date", "size"):
                    state["sort"] = result["sort"]
                save_state(state)
            if req.proc and req.proc.poll() is None:
                req.proc.terminate()
            self.finish(req, response, results)
            return False
        if req.proc.poll() is not None:
            # Window closed / Esc without a result file: user cancelled.
            log(f"picker exited rc={req.proc.returncode} without result; cancelled")
            self.finish(req, 1, {})
            return False
        return True

    def finish(self, req, response, results):
        if req.done:
            return
        req.done = True
        log(f"{req.mode} -> response={response} results={list(results)}")
        req.invocation.return_value(GLib.Variant("(ua{sv})", (response, results)))
        if req.request_reg_id:
            self.connection.unregister_object(req.request_reg_id)
        if self.active is req:
            self.active = None
        GLib.idle_add(self.pump)


def main():
    loop = GLib.MainLoop()

    def on_bus_acquired(connection, _name):
        Portal(connection)
        log(f"owning {BUS_NAME}, picker at {PICKER_DIR}")

    def on_name_lost(_connection, _name):
        log("lost bus name; exiting")
        loop.quit()

    Gio.bus_own_name(Gio.BusType.SESSION, BUS_NAME,
                     Gio.BusNameOwnerFlags.NONE,
                     on_bus_acquired, None, on_name_lost)
    try:
        loop.run()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
