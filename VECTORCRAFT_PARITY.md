# Open Stitch Studio — VectorCraft Full Parity Master Checklist

This document tracks **complete VectorCraft feature parity** inside **Open Stitch Studio** on top of the verified **v0.9.0** baseline (`a135a04`). It drives **Phase 10A (v0.10.0)** and the remaining **Phase 10B (v1.0.0)** backlog so no VectorCraft capability, tool, panel, menu item, or production workflow is left behind.

**Legend**: `[x]` Done · `[~]` Partial · `[ ]` Missing

---

## Summary Roadmap

| Phase | Target | Focus |
| :--- | :--- | :--- |
| **Phase 10A (Done)** | `v0.10.0` | Master Checklist (`VECTORCRAFT_PARITY.md`), Eyedropper (`I`), Offset Path (`Object` menu + Inspector), Knife / Scissors (`K`), Production Worksheet Export (HTML / Printable PDF-ready), Custom Machine Hoop Manager, `.EXP` (Melco / Bernina) Exporter |
| **Phase 10B — Batch 1 (Done)** | `v0.10.1` | Pencil / Freehand (`D`), Path Eraser (`X`), Expand Stroke, Extended Booleans (`Exclude` / `Divide` / `Trim` / `Merge`), Node Edit Join/Break (`Ctrl+J`), Rect Corner Radius & Line (`L`), Arrange (Z-Order), Distribute, Shear/Skew, Per-Object Resize/Rotate Handles, Transform Again (`Ctrl+Alt+D`), Cut/Copy/Paste/Paste in Place, Select by Color / Stitch Type |
| **Phase 10B — Batch 2 (Done)** | `v1.0.0` | Stroke Cap/Join/Align/Dash, Multi-Fill/Stroke Appearance Stack, Gradients, Opacity/Blend Modes, Linked Swatches (`.GPL`/`.ASE`), Extended Thread Charts (Robison-Anton/Sulky/DMC + CIELAB ΔE), Nested Layers & Isolation Mode, Multiple Artboards / Multi-Hoop Docs, Custom Ruler Guides, Snap-to-Segment/Intersection, Navigator Minimap, Wireframe Outline Mode (`Ctrl+Y`), Numeric X/Y/W/H, Floating Palettes & Workspace Presets, Direct Curve Drag, Arc (`A`) / Spiral (`G`), Text-on-Path & `.TTF`/`.OTF` Fonts, Pathfinder `Crop`/`Outline` & Compound Paths, Rebindable Shortcuts & Profiles, `.PNG` Export, Pure-Rust `.VP3`/`.XXX`/`.HUS` Exporters |

---

## 1. Drawing & Path Tools

| Status | Capability / Tool | Shortcut / Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Select / Move | `V` | Click, Shift+click multi-select, drag selected objects with smart-guide snap |
| `[x]` | Box / Marquee Select | `M` (Vector) / `B` (Stitch) | Rectangular area selection across visible objects |
| `[x]` | Node Edit (Core) | `N` | Drag vertices & cubic Bézier handles, Corner/Smooth/Symmetric modes, insert/delete nodes |
| `[x]` | Node Edit (Advanced) | `N` | Join endpoints / close loop (`Ctrl+J`), Break path at node, and direct curved Bézier segment dragging (`hitTestBezierSegment` / `dragBezierCurveSegment`) |
| `[x]` | Pen / Cubic Bézier | `B` (Vector) | Click corners, drag smooth handles, `Alt`-break symmetry, click start to close |
| `[x]` | Pencil / Freehand Drawing | `D` (Vector) | Freehand stroke capture with Rust RDP curve smoothing (`0.15 / 0.35 / 0.70 mm`) and auto-close near start |
| `[x]` | Shapes (Core) | `U`, `O`, `P` | Rectangle, Ellipse / Circle (`Shift` constrain), Regular Polygon & Star |
| `[x]` | Shapes (Advanced) | `L`, `A`, `G` | Live rect corner radius (`.ostitch` v4), Line (`Shift` = 45°), Arc (`A`), and Spiral (`G`) primitives |
| `[x]` | Eraser (Object-level) | `E` | Brush sweep excludes touched objects cleanly with Undo/Redo |
| `[x]` | Path Eraser (Geometry-level) | `X` (Vector) | Carves closed polygons via `cavalier_contours` and splits open polylines along swept brush (`1 / 2 / 4 mm`) |
| `[x]` | Text / Lettering (Core) | `T` | Straight & curved arc text, 3 styles, spacing, alignment, convert to editable paths |
| `[x]` | Text (Advanced) | Inspector (Text) | Text on arbitrary Bézier/vector path (offset & flip side) plus pure-Dart `.TTF`/`.OTF` outline parser and OS system font picker |
| `[x]` | Eyedropper | `I` | Sample fill, stroke, and stitch properties onto selection or next drawn shape (`Undo`/`Redo`) |
| `[x]` | Offset Path / Expand | `Object` menu + Inspector | `cavalier_contours` positive outset / negative inset, open-path ribbon expand, keep/replace (`Undo`/`Redo`) |
| `[x]` | Knife / Scissors | `K` | Slice open and closed vector paths along a drawn line (`Shift` = 45°, `Undo`/`Redo`) |
| `[x]` | Expand Stroke (Stroke to Path) | `Object` menu + Inspector | Converts open polylines and closed polygon strokes into closed filled outline polygons via `cavalier_contours` |
| `[x]` | Simplify Path (RDP) | `Object` menu + Inspector | Rust Ramer–Douglas–Peucker simplification with tolerance slider |
| `[x]` | Boolean Core | `Object` menu + Inspector | `Union`, `Difference`, `Intersect` via `cavalier_contours` |
| `[x]` | Extended Booleans / Pathfinder | `Object` menu + Inspector | `Exclude (XOR)`, `Divide`, `Trim`, `Merge`, `Crop`, and `Outline` in Rust `cavalier_contours`, plus Compound Paths (`Make` / `Release`) |
| `[x]` | Manual Embroidery Digitizing | `R`, `S`, `F` | Running Stitch, Satin Column, Tatami Fill interactive drawing tools |

---

## 2. Appearance & Color

| Status | Capability / Feature | Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Live Fill & Stroke Controls | Inspector (Vector) | Independent toggle, thread color, stroke width (mm), SVG/.ostitch non-destructive |
| `[x]` | Stroke Cap / Join / Align / Dash | `Object` menu + Inspector | Butt/round/square caps, miter/round/bevel joins, inside/outside/center align, and dash presets (canvas, `.ostitch` v4, `.SVG`) |
| `[x]` | Multi-Fill / Multi-Stroke Appearance Stack | Inspector (Vector) | Ordered per-object stack of fills & strokes (add, reorder, toggle, delete; canvas, `.ostitch` v4, `.SVG`) |
| `[x]` | Gradients (Linear & Radial) | Inspector (Vector) | Stop editor with linear/radial gradients, preserved in `.ostitch` v4 & `.SVG` `<defs>`, plus thread quantization option |
| `[x]` | Opacity & Blend Modes | Inspector (Vector) | Per-object/layer opacity and compositing blend modes rendered via `saveLayer` and exported to `.SVG` `mix-blend-mode` |
| `[x]` | Document & Global Linked Swatches | Inspector + Swatches | Global linked swatches with live propagation plus pure-Dart `.GPL` / `.ASE` palette import/export |
| `[x]` | Commercial Thread Charts (Core) | Inspector + Color Picker | Brother (64 PEC), Madeira Polyneon 40, Isacord 40 with search & nearest-match conversion |
| `[x]` | Commercial Thread Charts (Extended) | Inspector + Color Picker | Robison-Anton, Sulky Rayon 40, and DMC Embroidery charts with CIELAB ΔE2000 nearest-match conversion |
| `[x]` | Non-Destructive Colorways | Inspector | Light/Dark garment presets, custom named colorways, persisted in `.ostitch` v3 |

---

## 3. Organization & Canvas

| Status | Capability / Feature | Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Sequence / Object List | Right Top Panel | Drag reorder, up/down, visibility, lock, delete/restore, stitch counts, MST autoroute |
| `[x]` | Nested Layers / Sublayers & Isolation Mode | Right Top Panel + Canvas | Hierarchical layer tree with color tags, visibility/lock propagation, cycle-guarded reparenting, and double-click Isolation Mode (`Esc` exits) |
| `[x]` | Flat Groups | `Ctrl+G` / `Ctrl+Shift+G` | Group/ungroup selection, group expansion on click & drag |
| `[x]` | Custom Machine Hoop Manager | Settings + Top Bar | Add, edit, and delete named custom hoops (`40–360 mm`), persisted in `SharedPreferences` |
| `[x]` | Multiple Artboards / Multi-Hoop Documents | Inspector + Canvas | Create, rename, resize, reorder, and export `.SVG` per artboard inside a single `.ostitch` v4 document |
| `[x]` | Millimeter Rulers | `View → Rulers` | Top and left live millimeter rulers tracking cursor |
| `[x]` | Configurable Millimeter Grid | `View → Grid` / Top Bar | `1 / 2 / 5 / 10 mm` spacing + Off (Free) |
| `[x]` | Snap-to-Grid & Snap-to-Point | `View` / Top Bar | Persisted toggles, `Alt` temporarily bypasses snapping |
| `[x]` | Snap-to-Segment / Intersection | `View` / Canvas | Segment midpoint, edge, and line-segment intersection snapping integrated into `snap_engine.dart` (`Alt` bypasses) |
| `[x]` | Dynamic Smart Guides | `View → Smart Guides` | Live alignment guides to other objects and hoop center during drag |
| `[x]` | Draggable Custom Ruler Guides | Rulers + `View` | Drag horizontal/vertical guides from top/left rulers with guide snapping, lock, and clear |
| `[x]` | Zoom / Pan / Fit Hoop | `Ctrl++`/`-`/`0`, `H`, wheel | Smooth cursor-anchored wheel zoom, middle/right-drag pan, floating zoom pill |
| `[x]` | Navigator Minimap & Wireframe Outline Mode | `View` / `Ctrl+Y` | Live overview navigator minimap palette plus pure wireframe/outline view mode (`Ctrl+Y`) with canvas badge |

---

## 4. Transform & Layout

| Status | Capability / Feature | Location | Notes |
| :---: | :--- | :--- | :--- |
| `[x]` | Flip Horizontal / Vertical | `Object` menu + Inspector | Mirrors selected objects, Bézier handles, and text metadata around selection pivot |
| `[x]` | Align (6-Way) | `Object → Align` + Inspector | Left, Center H, Right, Top, Middle V, Bottom |
| `[x]` | Distribute | `Object → Distribute` + Inspector | Horizontal/vertical equal spacing & center distribution (3+ objects, `Undo`/`Redo`) |
| `[x]` | Scale & Rotate | Canvas handles + Inspector | Document W×H/rotation, per-object corner scale (`Shift` aspect lock) + top rotation knob (`Shift` = 15°), and numeric per-object `X`/`Y`/`W`/`H` inputs |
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
| `[x]` | Workspace Layout Customization | `Window` menu | Collapsible/resizable panels, draggable floating palette overlays, built-in & custom named presets persisted in `SharedPreferences`, and Reset Layout |
| `[x]` | Bilingual ES/EN & Dark/Light Theme | Top Bar + Settings | Español default with full English parity, persisted locally |
| `[x]` | CLI `.ostitch` Launch Handling | Startup | Direct project open via command-line argument |
| `[x]` | Keyboard Shortcut Reference Dialog | `Help → Keyboard Shortcuts` | Categorized read-only reference modal |
| `[x]` | Custom Rebindable Shortcuts & Profiles | `Settings → Shortcuts` | All 32 `StudioShortcutAction` bindings rebindable live with conflict detection, Reset Defaults, `SharedPreferences` persistence, and JSON import/export |
| `[x]` | Cut / Copy / Paste / Paste in Place | `Edit` menu / `Ctrl+X/C/V/Shift+V` | Cross-tab safe internal clipboard with `+3 mm` cumulative offset or in-place paste |
| `[x]` | Select by Color / Stitch Type | `Edit → Select Same` | Same Color (brand+code/Brother RGB) and Same Stitch Type filters |
| `[x]` | Import Raster & Vector | `File → Import` | PNG/JPG (`vtracer` 1.0 seam-free cutout) + SVG (`usvg` + `kurbo`) |
| `[x]` | Export `.SVG` | `File → Export` | Standalone millimeter SVG with fill/stroke appearance & holes |
| `[x]` | Export `.PNG` | `File → Export` | High-DPI rasterized `.PNG` export with transparent/white background, scale picker (`1x–4x`), and Vector or Stitch render mode |
| `[x]` | Export Production Worksheet (HTML / PDF) | `File → Export` | Standalone printable HTML worksheet with inline SVG, hoop/stitch metrics, run time, & thread table |
| `[x]` | Export `.PES` (`#PES0001`), `.DST`, `.JEF` | `File → Export` | Pure-Rust validated binary stitch exporters |
| `[x]` | Export `.EXP` (Melco / Bernina) | `File → Export` | Pure-Rust binary `.EXP` exporter with unit tests & FRB bindings |
| `[x]` | Export `.VP3` / `.XXX` / `.HUS` | `File → Export` | Pure-Rust WASM-safe `.VP3`, `.XXX`, and `.HUS` binary stitch exporters with validators, unit tests, and FRB bindings |
