# Open Stitch Studio — VectorCraft Full Parity Master Checklist

This document tracks **complete VectorCraft feature parity** inside **Open Stitch Studio** on top of the verified **v0.9.0** baseline (`a135a04`). It drives **Phase 10A (v0.10.0)** and the remaining **Phase 10B (v1.0.0)** backlog so no VectorCraft capability, tool, panel, menu item, or production workflow is left behind.

**Legend**: `[x]` Done · `[~]` Partial · `[ ]` Missing

---

## Summary Roadmap

| Phase | Target | Focus |
| :--- | :--- | :--- |
| **Phase 10A (Done)** | `v0.10.0` | Master Checklist (`VECTORCRAFT_PARITY.md`), Eyedropper (`I`), Offset Path (`Object` menu + Inspector), Knife / Scissors (`K`), Production Worksheet Export (HTML / Printable PDF-ready), Custom Machine Hoop Manager, `.EXP` (Melco / Bernina) Exporter |
| **Phase 10B — Batch 1 (Done)** | `v0.10.1` | Pencil / Freehand (`D`), Path Eraser (`X`), Expand Stroke, Extended Booleans (`Exclude` / `Divide` / `Trim` / `Merge`), Node Edit Join/Break (`Ctrl+J`), Rect Corner Radius & Line (`L`), Arrange (Z-Order), Distribute, Shear/Skew, Per-Object Resize/Rotate Handles, Transform Again (`Ctrl+Alt+D`), Cut/Copy/Paste/Paste in Place, Select by Color / Stitch Type |
| **Phase 10B — Batch 2 (Backlog)** | `v1.0.0` | Stroke Cap/Join/Dash, Multi-Fill/Stroke Appearance Stack, Gradients, Opacity/Blend Modes, Linked Swatches (`.GPL`/`.ASE`), Nested Layers & Isolation Mode, Multiple Artboards / Multi-Hoop Docs, Custom Ruler Guides, Snap-to-Segment/Intersection, Navigator Minimap, Wireframe Outline Mode, Custom Rebindable Shortcuts, `.PNG`/`.VP3` Export, Extended Thread Charts |

---

## 1. Drawing & Path Tools

| Status | Capability / Tool | Shortcut / Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Select / Move | `V` | Click, Shift+click multi-select, drag selected objects with smart-guide snap |
| `[x]` | Box / Marquee Select | `M` (Vector) / `B` (Stitch) | Rectangular area selection across visible objects |
| `[x]` | Node Edit (Core) | `N` | Drag vertices & cubic Bézier handles, Corner/Smooth/Symmetric modes, insert/delete nodes |
| `[~]` | Node Edit (Advanced) | `N` | Join endpoints / close loop (`Ctrl+J`) and Break path at node done; direct segment dragging still pending |
| `[x]` | Pen / Cubic Bézier | `B` (Vector) | Click corners, drag smooth handles, `Alt`-break symmetry, click start to close |
| `[x]` | Pencil / Freehand Drawing | `D` (Vector) | Freehand stroke capture with Rust RDP curve smoothing (`0.15 / 0.35 / 0.70 mm`) and auto-close near start |
| `[x]` | Shapes (Core) | `U`, `O`, `P` | Rectangle, Ellipse / Circle (`Shift` constrain), Regular Polygon & Star |
| `[~]` | Shapes (Advanced) | `L` (Line) | Live corner radius for rectangles (`.ostitch` v3 persisted) and Line primitive (`Shift` = 45°) done; Arc / Spiral primitives still pending |
| `[x]` | Eraser (Object-level) | `E` | Brush sweep excludes touched objects cleanly with Undo/Redo |
| `[x]` | Path Eraser (Geometry-level) | `X` (Vector) | Carves closed polygons via `cavalier_contours` and splits open polylines along swept brush (`1 / 2 / 4 mm`) |
| `[x]` | Text / Lettering (Core) | `T` | Straight & curved arc text, 3 styles, spacing, alignment, convert to editable paths |
| `[~]` | Text (Advanced) | — | Missing: Text-on-arbitrary-Bézier path & system `.TTF`/`.OTF` font picker |
| `[x]` | Eyedropper | `I` | Sample fill, stroke, and stitch properties onto selection or next drawn shape (`Undo`/`Redo`) |
| `[x]` | Offset Path / Expand | `Object` menu + Inspector | `cavalier_contours` positive outset / negative inset, open-path ribbon expand, keep/replace (`Undo`/`Redo`) |
| `[x]` | Knife / Scissors | `K` | Slice open and closed vector paths along a drawn line (`Shift` = 45°, `Undo`/`Redo`) |
| `[x]` | Expand Stroke (Stroke to Path) | `Object` menu + Inspector | Converts open polylines and closed polygon strokes into closed filled outline polygons via `cavalier_contours` |
| `[x]` | Simplify Path (RDP) | `Object` menu + Inspector | Rust Ramer–Douglas–Peucker simplification with tolerance slider |
| `[x]` | Boolean Core | `Object` menu + Inspector | `Union`, `Difference`, `Intersect` via `cavalier_contours` |
| `[~]` | Extended Booleans / Pathfinder | `Object` menu + Inspector | `Exclude (XOR)`, `Divide`, `Trim`, `Merge` done in Rust `cavalier_contours`; `Crop` / `Outline` / Compound Paths pending |
| `[x]` | Manual Embroidery Digitizing | `R`, `S`, `F` | Running Stitch, Satin Column, Tatami Fill interactive drawing tools |

---

## 2. Appearance & Color

| Status | Capability / Feature | Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Live Fill & Stroke Controls | Inspector (Vector) | Independent toggle, thread color, stroke width (mm), SVG/.ostitch non-destructive |
| `[ ]` | Stroke Cap / Join / Align / Dash | — | Planned for Phase 10B (butt/round/square, miter/round/bevel, inside/outside/center, dashes) |
| `[ ]` | Multi-Fill / Multi-Stroke Appearance Stack | — | Planned for Phase 10B (ordered stack of multiple fills and strokes per object) |
| `[ ]` | Gradients (Linear & Radial) | — | Planned for Phase 10B (interactive canvas stop handles + stitch quantization option) |
| `[ ]` | Opacity & Blend Modes | — | Planned for Phase 10B (per-object/layer opacity & compositing blend modes) |
| `[ ]` | Document & Global Linked Swatches | — | Planned for Phase 10B (global linked swatches, `.GPL` / `.ASE` palette import/export) |
| `[x]` | Commercial Thread Charts (Core) | Inspector + Color Picker | Brother (64 PEC), Madeira Polyneon 40, Isacord 40 with search & nearest-match conversion |
| `[~]` | Commercial Thread Charts (Extended) | — | Missing: Robison-Anton, Sulky, DMC charts + CIELAB ΔE matcher upgrade |
| `[x]` | Non-Destructive Colorways | Inspector | Light/Dark garment presets, custom named colorways, persisted in `.ostitch` v3 |

---

## 3. Organization & Canvas

| Status | Capability / Feature | Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Sequence / Object List | Right Top Panel | Drag reorder, up/down, visibility, lock, delete/restore, stitch counts, MST autoroute |
| `[ ]` | Nested Layers / Sublayers & Isolation Mode | — | Planned for Phase 10B (hierarchical tree, color tags, drag-to-reparent, double-click isolate) |
| `[x]` | Flat Groups | `Ctrl+G` / `Ctrl+Shift+G` | Group/ungroup selection, group expansion on click & drag |
| `[x]` | Custom Machine Hoop Manager | Settings + Top Bar | Add, edit, and delete named custom hoops (`40–360 mm`), persisted in `SharedPreferences` |
| `[ ]` | Multiple Artboards / Multi-Hoop Documents | — | Planned for Phase 10B (create/rename/resize/export multiple artboards per `.ostitch`) |
| `[x]` | Millimeter Rulers | `View → Rulers` | Top and left live millimeter rulers tracking cursor |
| `[x]` | Configurable Millimeter Grid | `View → Grid` / Top Bar | `1 / 2 / 5 / 10 mm` spacing + Off (Free) |
| `[x]` | Snap-to-Grid & Snap-to-Point | `View` / Top Bar | Persisted toggles, `Alt` temporarily bypasses snapping |
| `[ ]` | Snap-to-Segment / Intersection | — | Planned for Phase 10B (`rstar`-backed segment midpoint & intersection snapping) |
| `[x]` | Dynamic Smart Guides | `View → Smart Guides` | Live alignment guides to other objects and hoop center during drag |
| `[ ]` | Draggable Custom Ruler Guides | — | Planned for Phase 10B (drag horizontal/vertical guides from rulers, lock/clear) |
| `[x]` | Zoom / Pan / Fit Hoop | `Ctrl++`/`-`/`0`, `H`, wheel | Smooth cursor-anchored wheel zoom, middle/right-drag pan, floating zoom pill |
| `[ ]` | Navigator Minimap & Wireframe Outline Mode | — | Planned for Phase 10B (overview minimap palette + pure wireframe preview toggle) |

---

## 4. Transform & Layout

| Status | Capability / Feature | Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Flip Horizontal / Vertical | `Object` menu + Inspector | Mirrors selected objects, Bézier handles, and text metadata around selection pivot |
| `[x]` | Align (6-Way) | `Object → Align` + Inspector | Left, Center H, Right, Top, Middle V, Bottom |
| `[x]` | Distribute | `Object → Distribute` + Inspector | Horizontal/vertical equal spacing & center distribution (3+ objects, `Undo`/`Redo`) |
| `[~]` | Scale & Rotate | Canvas handles + Inspector | Document W×H/rotation AND per-object corner scale (`Shift` aspect lock) + top rotation knob (`Shift` = 15°) done; numeric per-object X/Y/W/H inputs pending |
| `[x]` | Shear / Skew | Inspector | Numeric Skew X / Skew Y sliders (`-45°..+45°`) with Apply & `Undo`/`Redo` |
| `[x]` | Duplicate | `Ctrl+D` / `Edit → Duplicate` | Duplicates unlocked selection offset `+3 mm` clamped inside hoop |
| `[x]` | Transform Again / Step-and-Repeat | `Ctrl+Alt+D` / `Object` + Inspector | Repeats last translate, scale, rotate, shear, or duplicate transform |
| `[x]` | Z-Order Arrange | `Object → Arrange` + Sequence Panel | Drag/arrows plus Bring to Front, Bring Forward, Send Backward, Send to Back (`Ctrl+[/]`) |

---

## 5. File, Shell & Export

| Status | Capability / Feature | Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Classic Desktop Menu Bar | Top Strip | `File`, `Edit`, `View`, `Object`, `Stitch`, `Window`, `Help` with tooltips & shortcuts |
| `[x]` | Multi-Project Tabs | `Ctrl+N` / `Ctrl+W` | Independent tabs with per-tab controller, undo stack, and canvas viewport |
| `[x]` | Dirty Guards | Close / Replace / Exit | Save / Don't Save / Cancel confirmation dialogs on unsaved tabs |
| `[x]` | Auto-Save & Crash Recovery | Settings + Background Timer | Configurable interval, max snapshots/project, custom folder, history list & recovery prompt |
| `[x]` | Open Recent (MRU) | `File → Open Recent` | Deduplicated persisted recent files and auto-save snapshots |
| `[~]` | Workspace Layout Customization | `Window` menu | Collapsible/resizable panels & Reset Layout done; floating palettes & named presets missing |
| `[x]` | Bilingual ES/EN & Dark/Light Theme | Top Bar + Settings | Español default with full English parity, persisted locally |
| `[x]` | CLI `.ostitch` Launch Handling | Startup | Direct project open via command-line argument |
| `[x]` | Keyboard Shortcut Reference Dialog | `Help → Keyboard Shortcuts` | Categorized read-only reference modal |
| `[ ]` | Custom Rebindable Shortcuts & Profiles | — | Planned for Phase 10B (user keymap rebinding, conflict detection, JSON profiles) |
| `[x]` | Cut / Copy / Paste / Paste in Place | `Edit` menu / `Ctrl+X/C/V/Shift+V` | Cross-tab safe internal clipboard with `+3 mm` cumulative offset or in-place paste |
| `[x]` | Select by Color / Stitch Type | `Edit → Select Same` | Same Color (brand+code/Brother RGB) and Same Stitch Type filters |
| `[x]` | Import Raster & Vector | `File → Import` | PNG/JPG (`vtracer` 1.0 seam-free cutout) + SVG (`usvg` + `kurbo`) |
| `[x]` | Export `.SVG` | `File → Export` | Standalone millimeter SVG with fill/stroke appearance & holes |
| `[ ]` | Export `.PNG` | — | Planned for Phase 10B (rasterized high-DPI design preview export) |
| `[x]` | Export Production Worksheet (HTML / PDF) | `File → Export` | Standalone printable HTML worksheet with inline SVG, hoop/stitch metrics, run time, & thread table |
| `[x]` | Export `.PES` (`#PES0001`), `.DST`, `.JEF` | `File → Export` | Pure-Rust validated binary stitch exporters |
| `[x]` | Export `.EXP` (Melco / Bernina) | `File → Export` | Pure-Rust binary `.EXP` exporter with unit tests & FRB bindings |
| `[ ]` | Export `.VP3` / `.XXX` / `.HUS` | — | Planned for Phase 10B (additional machine formats) |
