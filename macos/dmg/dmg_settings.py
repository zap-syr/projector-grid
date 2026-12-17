# dmgbuild settings for the macOS release image. The release workflow and a local run
# use this same file:
#
#   dmgbuild -s macos/dmg/dmg_settings.py \
#     -D app="build/macos/Build/Products/Release/Projector Grid.app" \
#     "Projector Grid <version>" ProjectorGrid-macOS.dmg
#
# The volume name and the output file are the two positional arguments; the app path
# comes from -D app=... (the `defines` dict is injected by dmgbuild).

import os.path

application = defines["app"]  # noqa: F821
appname = os.path.basename(application)

# UDZO is zlib-compressed read-only, the same format the plain hdiutil step used.
format = "UDZO"

files = [application]
symlinks = {"Applications": "/Applications"}

# Retina background: dmgbuild looks for siblings named <name>@2x.<ext> next to the image
# and combines them into one multi-resolution TIFF with `tiffutil -cathidpicheck`, so
# background.png (660 x 400) and background@2x.png (1320 x 800) are all that is needed.
# Both are rendered from background.html (see the header comment there for the headless
# Chrome command); keep the two sizes in step with window_rect below.
# The path is relative to the repository root, where the command is run (dmgbuild does
# not tell a settings file where it lives).
background = "macos/dmg/background.png"

# Plain icon view without any Finder chrome, so the picture fills the window.
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"

# Window ((x, y), (width, height)) in points. The picture is 660 x 400, but the height
# is the whole window frame including the title bar (about 32 pt), hence 432. A Finder
# with the Path Bar and Status Bar turned on in its global View settings still scrolls:
# that is a global setting the .DS_Store cannot override.
window_rect = ((200, 120), (660, 432))

# Show "Projector Grid" without ".app" even when Finder shows all extensions.
hide_extensions = [appname]

arrange_by = None
label_pos = "bottom"
icon_size = 128
text_size = 13

# Icon centres, in window content coordinates. The picture leaves a drop zone around
# each of these points, so they must match the artwork.
icon_locations = {
    appname: (180, 198),
    "Applications": (480, 198),
}
