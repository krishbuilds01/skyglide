#!/usr/bin/env python3
"""AT-SPI control list for Skyglide Linux: exact labels + screen centres.

Prints one JSON list: [{"label": ..., "role": ..., "x": px, "y": px}].
Fail-soft by design: no python3-gi, no gir1.2-atspi-2.0, no a11y bus,
or any error at all prints [] and exits 0 — the app then falls back to
OmniParser icons / pixel clicks instead of breaking. On Ubuntu:
  sudo apt install python3-gi gir1.2-atspi-2.0
and enable accessibility (GNOME Settings > Accessibility, or
gsettings set org.gnome.desktop.interface toolkit-accessibility true).
Native Wayland note: some compositors report extents as (0,0); those
controls are dropped rather than clicked blindly.
"""
import json
import sys

ROLES = {
    "push button", "toggle button", "check box", "radio button",
    "combo box", "entry", "password text", "link", "menu item",
    "check menu item", "radio menu item", "page tab", "slider",
    "spin button", "list item", "tree item", "icon",
}
MAX_CONTROLS = 48
MAX_VISITED = 1500


def collect():
    import gi
    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi

    desktop = Atspi.get_desktop(0)
    frames = []
    for i in range(desktop.get_child_count()):
        app = desktop.get_child_at_index(i)
        if app is None:
            continue
        for j in range(app.get_child_count()):
            frame = app.get_child_at_index(j)
            if frame is None:
                continue
            try:
                active = frame.get_state_set().contains(Atspi.StateType.ACTIVE)
            except Exception:
                active = False
            frames.append((active, frame))
    # The active window is what the user is looking at; walking every app
    # on the desktop is slow and its labels would collide in click_named.
    active_frames = [f for a, f in frames if a]
    roots = active_frames or [f for _, f in frames[:3]]

    out, visited = [], 0

    def walk(node, depth):
        nonlocal visited
        if node is None or depth > 14 or len(out) >= MAX_CONTROLS:
            return
        visited += 1
        if visited > MAX_VISITED:
            return
        try:
            role = node.get_role_name() or ""
            label = (node.get_name() or "").strip()
            if role in ROLES and label:
                states = node.get_state_set()
                if states.contains(Atspi.StateType.SHOWING) and \
                        states.contains(Atspi.StateType.SENSITIVE):
                    ext = node.get_extents(Atspi.CoordType.SCREEN)
                    if ext.width > 2 and ext.height > 2 and \
                            (ext.x != 0 or ext.y != 0):
                        out.append({
                            "label": label[:80], "role": role,
                            "x": ext.x + ext.width // 2,
                            "y": ext.y + ext.height // 2,
                        })
            for k in range(node.get_child_count()):
                walk(node.get_child_at_index(k), depth + 1)
        except Exception:
            return  # one broken subtree must not lose the rest

    for root in roots:
        walk(root, 0)
    return out


if __name__ == "__main__":
    try:
        print(json.dumps(collect()))
    except Exception:
        print("[]")
    sys.exit(0)
