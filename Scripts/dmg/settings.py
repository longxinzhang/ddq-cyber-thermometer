"""dmgbuild passes the input paths in defines. All artwork is local."""

import os
import subprocess

app = defines["app"]
name = os.path.basename(app)
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents", "Resources", "AppIcon.icns")
background = defines["art"]
format = "UDZO"
filesystem = "HFS+"

# Points, including on Retina. Both Iloc entries align with the arrow in Installer.svg.
window_rect = ((160, 140), (680, 444))
icon_locations = {name: (166, 188), "Applications": (514, 188)}
icon_size = 128
text_size = 13
grid_spacing = 54
show_icon_preview = True
default_view = "icon-view"
arrange_by = None
show_status_bar = show_toolbar = show_pathbar = show_sidebar = show_tab_view = False
show_item_info = False
label_pos = "bottom"


def create_hook(volume, options):
    """Check the actual mounted copy before compressing the image."""
    visible = {entry for entry in os.listdir(volume) if not entry.startswith(".")}
    if visible != set(icon_locations) or os.readlink(os.path.join(volume, "Applications")) != "/Applications":
        raise RuntimeError("Expected the app and the Applications link only")
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", os.path.join(volume, name)], check=True)
    subprocess.run(["/usr/bin/diff", "-qr", app, os.path.join(volume, name)], check=True)
