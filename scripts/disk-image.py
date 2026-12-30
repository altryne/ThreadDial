"""Layout used by dmgbuild. Only the app and Applications shortcut are visible."""
import os

app = os.path.abspath(".build/ThreadDial.app")
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
background = os.path.abspath(".build/Installer.png")
icon = os.path.abspath("AppIcon.icns")
window_rect = ((160, 150), (584, 350))
icon_locations = {"ThreadDial.app": (144, 185), "Applications": (440, 185)}
icon_size = 110
text_size = 14
show_toolbar = False
show_status_bar = False
show_pathbar = False
show_sidebar = False
show_tab_view = False
default_view = "icon-view"
