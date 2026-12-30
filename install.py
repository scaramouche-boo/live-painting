# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.

"""Installs Live Painting for one Godot project (macOS).

    python3 install.py /path/to/project      the folder that holds project.godot

Copies the extension into Aseprite and the addon into the project. Run it again after changing either, then restart
Aseprite and reload the Godot project.
"""
import json
import re
import shutil
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
if len(sys.argv) != 2 or not (Path(sys.argv[1]) / "project.godot").is_file():
    sys.exit(__doc__)
project = Path(sys.argv[1]).resolve()

target = Path.home() / "Library/Application Support/Aseprite/extensions/live-painting"
files = ["main.lua", "package.json"]
target.mkdir(parents=True, exist_ok=True)
for name in files:
    shutil.copyfile(here / "aseprite" / name, target / name)
(target / "__info.json").write_text(json.dumps({"installedFiles": files}))   # lets Aseprite uninstall it cleanly
prefs = target / "__pref.lua"
off = prefs.exists() and re.search(r"\bon=false\b", prefs.read_text())
root = json.dumps(str(project), ensure_ascii=False)
prefs.write_text("return {root=%s%s}" % (root, ",on=false" if off else ""))

shutil.copytree(here / "godot/addons/open_in_aseprite", project / "addons/open_in_aseprite", dirs_exist_ok=True)
print("Installed for", project)
print("Now restart Aseprite, and tick 'Open in Aseprite' in Project Settings > Plugins.")
