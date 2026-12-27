# My Cat Cursor

A personal macOS menu bar app that replaces the pointer with a small black cat. The dot is the
exact click point; the cat follows it. All art is original and drawn in code.

```bash
./scripts/build.sh            # dist/My Cat Cursor.app
./scripts/build.sh --install  # also copy to /Applications and open
swift test
.build/release/CatCursor --sheet out.png [Black|Ginger|Smoke|Cream]   # every motion as stills
.build/release/CatCursor --headings out.png  # all the way round, at a walk, a trot and a run
.build/release/CatCursor --hitting out.png   # her paw coming down on the dot
.build/release/CatCursor --following out.png # doubling back, frame by frame
.build/release/CatCursor --dashing out.png   # thrown from edge to edge
.build/release/CatCursor --pacing out.png    # six steady paces, and there and back along the diagonals
.build/release/CatCursor --creeping out.png  # very slow mouse movement along the diagonals
.build/release/CatCursor --turning out.png   # the cat coming round, frame by frame
CAT_DEMO=1 "dist/My Cat Cursor.app/Contents/MacOS/CatCursor"          # scripted path, real pointer untouched
```

| File | Job |
| --- | --- |
| `CatKit/Pose.swift` | Her skeleton and the poses she can hold. Change her proportions here |
| `CatKit/Motion.swift` | Each motion as a function of time, and the easing between them |
| `CatKit/Silhouette.swift` | Melts the bones into one smooth outline |
| `CatKit/Painter.swift` | Fur, sticker edge, face, effects, coats |
| `CatKit/Brain.swift` | What she does in response to the pointer (pure, tested) |
| `CatKit/Shortcut.swift` | The key combination that turns her on and off (⌃⌥⌘C unless changed in Settings) |
| `CatCursor/` | Windows, pointer hiding, volume and CPU watchers, settings |

Hiding the pointer (`SetsCursorInBackground`) and staying put while desktops slide (`CGSSpaceCreate`)
use private macOS calls, so this cannot go on the App Store. Quitting or crashing always restores the pointer. No permissions, no network.
