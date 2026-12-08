application = defines["app"]

files = [application]
symlinks = {"Applications": "/Applications"}

icon = defines["volume_icon"]
background = defines["background"]

format = "UDZO"
filesystem = "HFS+"

window_rect = ((200, 120), (660, 400))
icon_size = 128
text_size = 13
icon_locations = {
    "Quota.app": (165, 190),
    "Applications": (495, 190),
}

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
