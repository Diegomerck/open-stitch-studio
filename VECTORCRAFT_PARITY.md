# Open Stitch Studio — VectorCraft Full Parity Master Checklist

This document tracks **complete VectorCraft feature parity** inside **Open Stitch Studio** on top of the verified **v0.9.0** baseline (`a135a04`). It drives **Phase 10A (v0.10.0)** and the remaining **Phase 10B (v1.0.0)** backlog so no VectorCraft capability, tool, panel, menu item, or production workflow is left behind.

**Legend**: `[x]` Done · `[~]` Partial · `[ ]` Missing

---

## Summary Roadmap

| Phase | Target | Focus |
| :--- | :--- | :--- |
| **Phase 10A (Done)** | `v0.10.0` | Master Checklist (`VECTORCRAFT_PARITY.md`), Eyedropper (`I`), Offset Path (`Object` menu + Inspector), Knife / Scissors (`K`), Production Worksheet Export (HTML / Printable PDF-ready), Custom Machine Hoop Manager, `.EXP` (Melco / Bernina) Exporter |
| **Phase 10B (Backlog)** | `v1.0.0` | Pencil / Freehand, Expand Stroke, Extended Booleans (`Exclude`/`Divide`/`Trim`/`Merge`/`Compound`), Geometry Path Eraser, Stroke Cap/Join/Dash, Multi-Fill/Stroke Appearance Stack, Gradients, Opacity/Blend Modes, Linked Swatches (`.GPL`/`.ASE`), Nested Layers & Isolation Mode, Multiple Artboards / Multi-Hoop Docs, Custom Ruler Guides, Snap-to-Segment/Intersection, Navigator Minimap, Wireframe Outline Mode, Distribute, Shear/Skew, Transform Again, Per-Object Resize/Rotate Handles, Cut/Copy/Paste, Select by Color/Type, Custom Rebindable Shortcuts, `.PNG`/`.VP3` Export, Extended Thread Charts |

---

## 1. Drawing & Path Tools

| Status | Capability / Tool | Shortcut / Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Select / Move | `V` | Click, Shift+click multi-select, drag selected objects with smart-guide snap |
| `[x]` | Box / Marquee Select | `M` (Vector) / `B` (Stitch) | Rectangular area selection across visible objects |
| `[x]` | Node Edit (Core) | `N` | Drag vertices & cubic Bézier handles, Corner/Smooth/Symmetric modes, insert/delete nodes |
| `[~]` | Node Edit (Advanced) | `N` | Missing: direct segment dragging, join two open endpoints, break path at node |
| `[x]` | Pen / Cubic Bézier | `B` (Vector) | Click corners, drag smooth handles, `Alt`-break symmetry, click start to close |
| `[ ]` | Pencil / Freehand Drawing | — | Planned for Phase 10B (freehand stroke capture + curve smoothing) |
| `[x]` | Shapes (Core) | `U`, `O`, `P` | Rectangle, Ellipse / Circle (`Shift` constrain), Regular Polygon & Star |
| `[~]` | Shapes (Advanced) | — | Missing: live corner radius for rectangles, Line / Arc / Spiral primitives |
| `[x]` | Eraser (Object-level) | `E` | Brush sweep excludes touched objects cleanly with Undo/Redo |
| `[ ]` | Path Eraser (Geometry-level) | — | Planned for Phase 10B (carve/erase sub-segments inside a closed path) |
| `[x]` | Text / Lettering (Core) | `T` | Straight & curved arc text, 3 styles, spacing, alignment, convert to editable paths |
| `[~]` | Text (Advanced) | — | Missing: Text-on-arbitrary-Bézier path & system `.TTF`/`.OTF` font picker |
| `[x]` | Eyedropper | `I` | Sample fill, stroke, and stitch properties onto selection or next drawn shape (`Undo`/`Redo`) |
| `[x]` | Offset Path / Expand | `Object` menu + Inspector | `cavalier_contours` positive outset / negative inset, open-path ribbon expand, keep/replace (`Undo`/`Redo`) |
| `[x]` | Knife / Scissors | `K` | Slice open and closed vector paths along a drawn line (`Shift` = 45°, `Undo`/`Redo`) |
| `[ ]` | Expand Stroke (Stroke to Path) | — | Planned for Phase 10B (convert styled/dashed stroke to closed outline polygon) |
| `[x]` | Simplify Path (RDP) | `Object` menu + Inspector | Rust Ramer–Douglas–Peucker simplification with tolerance slider |
| `[x]` | Boolean Core | `Object` menu + Inspector | `Union`, `Difference`, `Intersect` via `cavalier_contours` |
| `[ ]` | Extended Booleans / Pathfinder | — | Planned for Phase 10B: `Exclude (XOR)`, `Divide`, `Trim`, `Merge`, `Crop`, `Outline`, Compound Paths |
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
| `[ ]` | Distribute | — | Planned for Phase 10B (horizontal/vertical equal spacing & center distribution) |
| `[~]` | Scale & Rotate | Inspector (Document) | Document-level W×H (aspect lock) & rotation slider done; per-object bounding-box resize/rotate handles & numeric X/Y/W/H missing |
| `[ ]` | Shear / Skew | — | Planned for Phase 10B (numeric and interactive skew transforms) |
| `[x]` | Duplicate | `Ctrl+D` / `Edit → Duplicate` | Duplicates unlocked selection offset `+3 mm` clamped inside hoop |
| `[ ]` | Transform Again / Step-and-Repeat | — | Planned for Phase 10B (repeat last move/scale/rotate transform with `Ctrl+Alt+D` or dialog) |
| `[~]` | Z-Order Arrange | Sequence Panel | Drag & up/down arrows done; `Object → Arrange` menu (Bring/Send Front/Back) missing |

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
| `[ ]` | Cut / Copy / Paste / Paste in Place | — | Planned for Phase 10B (`Ctrl+X` / `Ctrl+C` / `Ctrl+V` / `Ctrl+Shift+V` clipboard) |
| `[ ]` | Select by Color / Stitch Type | — | Planned for Phase 10B (`Edit → Select` filters) |
| `[x]` | Import Raster & Vector | `File → Import` | PNG/JPG (`vtracer` 1.0 seam-free cutout) + SVG (`usvg` + `kurbo`) |
| `[x]` | Export `.SVG` | `File → Export` | Standalone millimeter SVG with fill/stroke appearance & holes |
| `[ ]` | Export `.PNG` | — | Planned for Phase 10B (rasterized high-DPI design preview export) |
| `[x]` | Export Production Worksheet (HTML / PDF) | `File → Export` | Standalone printable HTML worksheet with inline SVG, hoop/stitch metrics, run time, & thread table |
| `[x]` | Export `.PES` (`#PES0001`), `.DST`, `.JEF` | `File → Export` | Pure-Rust validated binary stitch exporters |
| `[x]` | Export `.EXP` (Melco / Bernina) | `File → Export` | Pure-Rust binary `.EXP` exporter with unit tests & FRB bindings |
| `[ ]` | Export `.VP3` / `.XXX` / `.HUS` | — | Planned for Phase 10B (additional machine formats) |
