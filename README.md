# Live Painting

Watch Claude, or any program, paint in your open [Aseprite](https://www.aseprite.org/) window, stroke by stroke, while
Godot reimports the result. Every stroke is an ordinary one you can undo.

- **Aseprite extension:** starts with Aseprite and paints what it is given. The status bar says when.
- **Godot addon "Open in Aseprite":** double-click an `.aseprite` file in the FileSystem dock to open it.

Made on macOS with Aseprite 1.3.18 and Godot 4.8. Not tried on Windows or Linux.

## Install

    git clone https://github.com/scaramouche-boo/live-painting.git
    cd live-painting
    python3 install.py /path/to/project     # the folder that holds project.godot

Restart Aseprite, then tick **Open in Aseprite** in Project Settings > Plugins. Add `tools/live/` to your `.gitignore`.
In Aseprite, **View > Live Painting** turns painting on or off and picks another project.

## How it works

Both sides only read and write small files in `tools/live/` inside the project:

| File | Written by | Meaning |
|---|---|---|
| `in.lua` | the painter | strokes to run; deleted once read |
| `out.txt` | the extension | `ready`, `painting`, `done`, `closed` or `error: ...` |
| `preview.png` | the extension | the drawing as it now looks, enlarged; there before `done` or `error` is |
| `open.txt` | the Godot addon | path of a file to open; deleted once read |

Write `in.lua` under another name first and then rename it, so it is never read half-finished.

    edit("door")                       -- open art/door.aseprite, on the layer called "paint"
    rect(10, 4, 6, 2, c("brass", 5))   -- x, y, width, height, colour
    pause()                            -- show progress, carry on a moment later
    line(0, 0, 15, 0, 1)
    dot(3, 3, 12)
    rows(2, 8, {                       -- a detail drawn as text; "." and spaces are left alone
      "..BB..",
      ".BSSB.",
    }, { B = c("brass", 6), S = c("signal", 5) })
    save()

`edit("door")` alone paints nothing and gives a preview, which is how a painter looks before it starts.

Colours are palette numbers, so files should be in indexed mode. Plain Lua (loops, functions, `math`, `string`,
`table`) works around these commands; Aseprite's own scripting does not, see Safety.

## Settings: `live_painting.json`, next to `project.godot` (optional)

    { "art": "art", "layer": "paint", "steps": 7, "ramps": { "concrete": 0, "brass": 2 } }

`art` is the folder with the drawings and `layer` the one to paint on. `ramps` names the rows of a palette that is
`steps` colours wide and starts at number 1, so that `c("brass", 5)` works.

## Safety

Strokes can only draw. They get the commands above and plain Lua, with no way to reach other files, other programs or
Aseprite's own scripting. `edit` opens existing drawings inside the `art` folder and nothing else, and `save` writes only
the drawing being painted.

What remains: anything that can write to `tools/live/` can paint over your drawings, and a script with an endless loop
freezes Aseprite. Turn painting off when you do not need it, and keep your art in version control.

## Licence

[MPL 2.0](LICENSE). Use it in anything, commercial or not. If you share a changed version of these files, share those
changes under the same licence. Your own game and art are not affected.
