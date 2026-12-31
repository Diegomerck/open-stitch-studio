# Open Stitch Studio — Master Expansion Roadmap (`v0.8` – `v1.0`)

> **Vision**: Make Open Stitch Studio a true offline-first, open-source **all-in-one vector design + professional embroidery digitizing powerhouse** combining the fluid illustration workflow of **VectorCraft / Illustrator** with the production stitch control of **Wilcom EmbroideryStudio / Ink/Stitch** — powered by a fast native/WASM **Rust engine (`open_stitch_core`)** and a crisp **Flutter Material 3** docked studio UI.

For architectural invariants and the v0.7 docked shell blueprint, see [STUDIO_BLUEPRINT.md](STUDIO_BLUEPRINT.md) and [AGENTS.md](AGENTS.md).

---

## 1. Current Baseline — v0.7.0 (Shipped)

| Layer | Shipped Capabilities |
| :--- | :--- |
| **Rust Core (`rust/open_stitch_core/`)** | Compiled via `flutter_rust_bridge` v2 (`open_stitch_core.dll` on Windows). Includes `vtracer` 1.0 seam-free cutout auto-tracing (`watershed` / `color-cluster`), SVG import (`usvg` + `kurbo`), `cavalier_contours` boolean ops (`Union`, `Difference`, `Intersect`) & polygon offsetting, Zhao-Saalfeld even running stitch, Tatami Fill (origin-aligned grating, 4-row stagger, directional pull comp, Eulerian/Hierholzer traversal, `rstar` interior underpathing, inset Tatami & Edge-Run underlay, small-detail handling), Satin Columns (2-rail + rungs, adaptive spacing, push/pull comp, sawtooth short-stitch inset, split points, Center/Contour/Zigzag underlay), MST/DFS auto-routing, tie-in/tie-off lock stitches. |
| **Export & Projects** | Binary **`.PES` (`#PES0001`)**, **`.DST` (Tajima)**, **`.JEF` (Janome)**, **`.SVG` (Vector)** exporters; canonical 64-color Brother PEC thread palette; self-contained **`.ostitch` v1** JSON project save/open preserving geometry, holes, satin rails, colors, visibility, lock state, soft-deleted items, and stitch parameters. |
| **Docked Studio UI (`lib/`)** | Persistent dual-mode **Vector \| Stitch** studio shell with Top Mode Bar, 50 px Left Tool Rail (`V`, `N`, `B`, `E`, `U`, `O`, `P`, `R`, `S`, `F`, `H`), Infinite Millimeter Hoop Canvas (Light Fabric / Dark Studio, rulers, zoom/pan, hoop overflow guard), Color-Object Sequence Panel + Context-Sensitive Inspector, Undo/Redo history, and floating Stitch-Out Simulator scrubber. |
| **Localization & Presets** | Bilingual **Español (default) / English** UI with embroidery tooltips; Machine Presets (**Brother SE600 `100 × 100 mm`** default, PE800, SE1900, custom hoops). |
| **Packaging** | Windows 64-bit portable bundle (`dist/OpenStitchStudio-v0.7.0-win64-portable.zip`) and Inno Setup 6 installer script (`windows/installer/open_stitch_studio.iss`) with Start Menu/Desktop shortcuts and `.ostitch` file association. |

---

## 2. Release Overview (`v0.8` → `v1.0`)

```mermaid
flowchart LR
    V07["v0.7.0\nRust Core + Docked Studio\nWin64 Portable + .iss"] --> V08["v0.8.0\nClassic Menu Bar,\nCustomizable Workspace &\nCross-Platform CI"]
    V08 --> V085["v0.8.5\nVectorCraft Core:\nPen/Bézier, Snapping,\nSmart Guides & Artboards"]
    V085 --> V09["v0.9.0\nVectorCraft Complete:\nAppearance Stack, Booleans,\nKnife/Scissors, Text & Layers"]
    V09 --> V095["v0.9.5\nWilcom Core:\nAuto-Satin, Variable Angles,\nMotifs, Appliqué & Presets"]
    V095 --> V10["v1.0.0\nProduction Suite:\nBranching, Fonts, Colorways,\nThread Charts & Web WASM"]
```

| Milestone | Theme | Primary Deliverables |
| :--- | :--- | :--- |
| **v0.8.0** | Classic Desktop Shell & Packaging | Classic 8-menu bar (`File`, `Edit`, `View`, `Object/Path`, `Stitch`, `Tools`, `Window`, `Help`), dockable/collapsible panels, customizable shortcuts, CLI `.ostitch` launch handling, macOS `.dmg` & Linux `.AppImage` pipelines. |
| **v0.8.5** | VectorCraft Precision Drawing | Cubic Pen/Bézier tool, node/handle types, Snap-to-Point/Grid/Intersection, dynamic Smart Guides, multi-Artboard system, Offset Path, Curve Simplification. |
| **v0.9.0** | VectorCraft Full Authoring | Live independent Stroke/Fill Appearance stack, full Pathfinder/Booleans (`Exclude/XOR`, `Divide`, `Trim`, `Merge`, Compound Paths), Knife & Scissors, Vector Text/Lettering tool, Gradients & Swatches, nested Layers hierarchy. |
| **v0.9.5** | Wilcom Advanced Digitizing | Medial-axis Satin auto-conversion for thin ink strokes, Variable Stitch Angles (split lines/curves/Florentine), Motif & Pattern fills, Appliqué & Cutwork tools, Auto-Underlay fabric presets. |
| **v1.0.0** | Wilcom Production & Universal Release | Branching & Auto-Start/End, native Satin Embroidery Fonts + TTF-to-Satin, Colorway Manager, commercial Thread Charts (Brother, Madeira, Isacord, etc.), Production Worksheets, Web WASM bundle & signed installers. |

---

## 3. Pillar 1 — Classic Desktop Menu Bar & Customizable Workspace (`v0.8.0`)

Upgrade the compact top strip into a full desktop-class menu & windowing system while keeping the dual **Vector | Stitch** mode switch instant and unobstructed.

### 3.1 Classic 8-Menu Bar
- **File**: New, Open (`.ostitch`), Open Recent (persisted MRU list), Import Raster (`PNG/JPG`) / Vector (`SVG`), Save / Save As, Export (`.PES`, `.DST`, `.JEF`, `.EXP`, `.VP3`, `.SVG`), Production Worksheet (PDF/HTML), Document Setup, Close/Exit.
- **Edit**: Undo / Redo (with named action history), Cut / Copy / Paste / Paste in Place / Duplicate, Select All / Deselect / Invert / Select by Color or Stitch Type, Find/Replace Thread Color, Preferences.
- **View**: Toggle Mode (`Vector` / `Stitch`), TrueView vs. Flat Stitches vs. Vector Outline, Needle Points, Jumps/Trims, Connectors, Fabric Backdrop, Grid & Rulers, Smart Guides, Hoop Bounds, Simulator Bar, Zoom presets (`50%`, `100%`, `200%`, Fit Hoop, Fit Selection).
- **Object / Path**: Transform (Move/Scale/Rotate/Reflect/Numeric), Group / Ungroup, Lock / Unlock, Show / Hide, Arrange (Bring/Send), Align & Distribute, Pathfinder/Booleans, Offset Path, Expand / Convert Stroke to Path, Simplify / Smooth, Join / Break Apart.
- **Stitch**: Auto-Digitize (vtracer), Convert Fill ↔ Satin ↔ Running, Auto-Satin Thin Strokes, Regenerate Stitches, Auto-Route Sequence, Optimize Color Order, Branching, Set Start/End Points, Apply Fabric Preset, Stitch Simulator Playback.
- **Tools**: Quick switcher and options drawer for all Vector and Digitizing tools (`V`, `N`, `P`, `T`, `R`, `S`, `F`, Knife, Scissors, Eyedropper, Zoom, Pan), plus Measure/Ruler tool.
- **Window**: Show/Hide/Reset docked panels (Sequence, Inspector, Layers, Swatches, Colorways, History, Trace, Navigator, Thread Charts), Workspace Presets (*Digitizing*, *Vector Illustration*, *Minimal Preview*, *Dual Monitor*), Full Screen.
- **Help**: Interactive Quick Start, Keyboard Shortcut Cheat Sheet, Machine Hoop Reference, Check for Updates, Open Logs/Diagnostics, About Open Stitch Studio & MIT License.

### 3.2 Customizable Workspace Panels & Shortcuts
- **Panel System**: Collapsible, resizable, reorderable side docks (left/right/bottom slots) with saved named workspace layouts persisted via `AppSettingsController`. Floating undocked palettes for multi-monitor desktop setups.
- **Shortcut Engine**: Data-driven keymap registry supporting single-key tool shortcuts and modifier chords (`Ctrl/Cmd+...`), user rebinding with conflict detection, import/export JSON keymap profiles, and presets (*Default*, *Inkscape*, *Illustrator*, *Wilcom*). Existing invariant preserved: single-key shortcuts and `Delete`/`Backspace` never fire when an `EditableText` widget has focus.
- **OS Integration**: Parse command-line file argument in `main.dart` / `windows/runner/main.cpp` (plus macOS/Linux open-file events) so double-clicking an `.ostitch` file opens it directly into the workspace.

---

## 4. Pillar 2 — Full VectorCraft-Parity Vector Mode (`v0.8.5` – `v0.9.0`)

Make Vector Mode a genuinely capable stand-alone vector illustration editor whose geometry feeds zero-loss into Stitch Mode.

### 4.1 Pen / Bézier Curve Tool (`v0.8.5`)
- **Cubic Bézier Authoring**: Click for sharp corners, click-and-drag for smooth cubic handles, `Alt`-drag to break tangent handles independently, `Shift` to constrain angles to 45° increments, `Enter`/`Esc` to leave open or click start node to close.
- **Full Node Editing (`N`)**: Convert between *Corner*, *Smooth*, *Symmetric*, and *Cusp* nodes; insert/delete anchor points directly on segments; rubber-band preview; drag path segments to bend curves; join two open endpoints or split a path at a selected node.
- **Rust Backing**: Extend `kurbo::BezPath` editing primitives in `open_stitch_core::model::geometry` with exact cubic handle preservation and non-destructive flattening caches for stitch generation.

### 4.2 Snapping & Smart Guides (`v0.8.5`)
- **Precision Snaps**: Toggleable Snap-to-Grid (configurable spacing + subdivisions), Snap-to-Point (anchor nodes & centers), Snap-to-Segment / Midpoint, Snap-to-Intersection, Snap-to-Hoop-Center / Edges, and Snap-to-Artboard.
- **Dynamic Smart Guides**: Live magenta/cyan alignment lines showing edge/center alignments, equal spacing badges, tangent/perpendicular indicators, and live distance/angle HUD readouts during drawing and transforms.
- **Spatial Indexing**: Back snap candidate queries with `rstar` R-trees inside Rust so snapping stays sub-millisecond on complex traced artwork.

### 4.3 Artboards (`v0.8.5`)
- Multi-artboard documents (e.g., *Front Chest*, *Left Pocket*, *Cap*, *Back Patch* inside one `.ostitch` file).
- Create, duplicate, rename, reorder, resize, and drag-move artboards; option to link an artboard directly to a `MachinePreset` hoop size.
- Per-artboard export to `.SVG`, `.PNG`, `.PES`, `.DST`, `.JEF`.

### 4.4 Live Independent Stroke & Fill Appearance Controls (`v0.9.0`)
- Decoupled **Fill** and **Stroke** attributes per vector object, evolving into an ordered **Appearance Stack** (multiple fills & multiple strokes per shape, e.g., fill + outer halo + crisp inner ink stroke).
- Full stroke styling: width (mm), alignment (*center*, *inside*, *outside*), cap (*butt*, *round*, *square*), join (*miter*, *round*, *bevel*), dash/gap patterns, opacity, and blend mode.
- **Expand / Stroke-to-Path**: Convert any styled/dashed stroke into a closed outline polygon via `cavalier_contours` for boolean cutting or Satin conversion.

### 4.5 Pathfinder / Booleans, Knife, Scissors & Offset Path (`v0.9.0`)
- **Complete Pathfinder Suite** (building on existing `Union`, `Difference`, `Intersect`): Add **Exclude (XOR)**, **Divide**, **Trim**, **Merge**, **Crop**, **Outline**, and non-destructive **Compound Paths** (evenodd/nonzero winding preservation for holes).
- **Knife Tool**: Freehand or `Shift`-straight slicing line that cleanly splits crossed closed polygons into separate valid objects (preserving fills/holes).
- **Scissors Tool**: Click any anchor point or curve segment to split open or closed paths into independent segments.
- **Offset Path & Simplify**: Live numeric outset/inset (positive or negative mm) with *miter/round/bevel* joins and miter limit; interactive curve simplification slider with live node-count preview.

### 4.6 Text / Vector Lettering Tool (`v0.9.0`)
- System and bundled `.TTF` / `.OTF` font selection via `ttf-parser` / `ab_glyph` in Rust (converting glyph contours directly into exact `kurbo::BezPath` shapes with holes).
- Controls: font weight/style, size (mm), tracking, kerning, leading, alignment, horizontal/vertical stretch, **Text-on-Path** (along lines, arcs, circles, arbitrary Béziers), and **Convert to Outlines** (ready for Tatami or Satin digitizing).

### 4.7 Gradients, Swatches & Eyedropper (`v0.9.0`)
- **Gradients**: Linear and radial gradient fills/strokes with interactive canvas stop handles (with optional stitch quantization to blended multi-angle/multi-color Tatami layers when switching to Stitch Mode).
- **Swatches**: Document swatches, global linked swatches (updating one updates all linked shapes), harmonies, and custom palette import/export (`.GPL`, `.ASE`, JSON).
- **Eyedropper**: Sample Fill, Stroke, Thread Color, or Stitch Parameters between objects with one click.

### 4.8 Layers Hierarchy (`v0.9.0`)
- Full nested tree of **Layers**, **Sublayers**, **Groups**, and **Objects** with drag-to-reparent, rename, color tags, visibility, lock, opacity, and double-click **Isolation Mode**.
- Explicit sync toggle between **Artistic Layer Order** (Vector Mode) and **Sew-Out Sequence Order** (Stitch Mode).

---

## 5. Pillar 3 — Wilcom-Parity Bordado / Stitch Mode (`v0.9.5` – `v1.0.0`)

Elevate Stitch Mode from solid baseline Tatami/Satin/Running generation to commercial-grade embroidery digitizing quality.

### 5.1 True Satin Column Auto-Conversion for Thin Ink Strokes (`v0.9.5`)
- **Automatic Centerline / Medial-Axis Extraction**: Compute skeleton graphs (`Voronoi` / morphological thinning + smoothing) from thin closed ink outlines and dark stroke regions.
- **Smart Junction & Corner Splitting**: Detect T-junctions, X-crossings, and sharp corners; automatically break strokes into clean non-bunched **2-rail + cross-rung Satin Columns** with proper overlap order, rounded/mitered caps, and automatic fallback to Running/Bean stitch when stroke width drops below configurable minimum (e.g., `< 0.8 mm`).
- **One-Click Convert**: Works both inside Auto-Trace (`vtracer`) and via *Stitch → Convert Stroke to Satin* on any vector stroke or outline.

### 5.2 Variable Stitch Angles (Split Lines & Curves) (`v0.9.5`)
- Replace single scalar angle per Tatami object with **Multiple Angle Lines** (user-drawn guide vectors spanning across a shape) that smoothly interpolate stitch orientation around bends (turning Tatami / Complex Turning Fill).
- **Florentine / Curved Fills**: Bend Tatami scanlines along a guide Bézier spline so fills follow organic contours (ribbons, petals, leaves, crests).
- **Radial / Circular Fills**: Concentric/spoke angle distribution around a draggable focal point with automatic center short-stitch thinning to prevent bullet-proof needle buildup.

### 5.3 Motif & Pattern Fills (`v0.9.5`)
- **Programmed Split / Embossed Tatami**: Brick, diamond, wave, twill, herringbone, honeycomb, basketweave, and custom repeating split-needle patterns stored as parametric matrices.
- **Contour & Spiral Fills**: Concentric offset rings (powered by `cavalier_contours`) following outer boundaries and holes inward.
- **Ripple Fill**: Progressive stepped spacing / offset wave fills.
- **Cross-Stitch & Redwork/Sculpted Runs**: Decorative border motifs, triple/bean runs, stem stitch, candlewicking, and user-defined **Motif Fill / Motif Run** stamping along any path or inside any polygon.

### 5.4 Appliqué & Cutwork Tools (`v0.9.5`)
- **3-Stage Appliqué Generator**: Automatically emit (1) **Placement Running Stitch**, (2) color-stop / frame-out pause + **Tackdown Run / Zigzag**, and (3) **Cover Satin / E-Stitch / Blanket Stitch** from a single vector polygon. Configurable fabric margin, cover width, and optional pre-cut **SVG / DXF** export for Cricut/Silhouette/laser cutters.
- **Cutwork Tool**: Dedicated placement, stabilizing buttonhole/satin edge, and needle-cut / color-stop sequences for eyelet and openwork embroidery.

### 5.5 Auto-Underlay & Fabric Presets (`v0.9.5`)
One-click material profiles that intelligently configure underlay stacks, pull/push compensation, stitch density, max stitch length, and optional knock-down mesh:

| Fabric Preset | Default Underlay Stack | Pull Comp | Typical Density | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Piqué (Polo)** | Edge-Run + Tatami (90°/perp) or Center + Zigzag | `0.30–0.40 mm` | `0.38–0.40 mm` | Medium stabilization against waffle weave |
| **Fleece / Hoodie** | Heavy Knock-Down (optional) + Edge-Run + Double Tatami | `0.40–0.50 mm` | `0.36–0.40 mm` | Prevents stitches sinking into lofty pile |
| **Cotton / Woven** | Edge-Run or single inset Tatami / Center-Walk | `0.15–0.25 mm` | `0.40–0.45 mm` | Minimal distortion, crisp small text |
| **Cap / Structured** | Center-Out Routing + Center-Walk + Contour + Zigzag | `0.35–0.45 mm` | `0.38 mm` | Sews bottom-up, center-out to prevent flagging |
| **Stretch Knit / Jersey** | Soft Tatami + Double Edge-Run / Mesh | `0.35–0.45 mm` | `0.42–0.45 mm` | Avoids puckering & needle cuts |
| **Towel / Terry** | Full Knock-Down Fill + Heavy Satin Zigzag | `0.45–0.60 mm` | `0.35–0.38 mm` | Traps loops cleanly under lettering |

### 5.6 Branching & Auto-Start / End (`v1.0.0`)
- **Wilcom-Style Branching**: Select multiple same-color objects (e.g., floral stems, monogram flourishes, icon parts) and group them into a single **Branch**. Rust computes an Eulerian / Steiner-inspired hidden travel path across shared overlaps so the entire group sews continuously with **zero trims and one shared entry/exit**.
- **Global & Per-Object Auto-Start/End**: Define hoop-level start/end (e.g., *Center*, *Top Center*, *Bottom Center*, *First/Last Object*, or custom `(x, y) mm`) plus draggable per-object Entry (green diamond) and Exit (red cross) markers with closest-join propagation.

### 5.7 Lettering / Native Embroidery Fonts (`v1.0.0`)
- **Native Digitized Satin Alphabets**: Curated library of pre-digitized serif, sans-serif, block, script, and micro (`4–6 mm`) embroidery fonts with exact column rails, rungs, kerning pairs, and closest-join routing (bottom-up / inside-out connectors).
- **TTF-to-Satin Auto-Digitizer**: Automatic stroke decomposition from any system TTF/OTF font into editable Satin Columns (using the Pillar 3.1 medial-axis engine) with baseline modes (*Straight*, *Arc Up/Down*, *Circle*, *Envelope/Wave*, *On Path*).
- **Optional External Font Import**: Read Ink/Stitch-compatible SVG font packs and `.PES` alphabet glyph sets.

### 5.8 Colorway Manager (`v1.0.0`)
- Store multiple non-destructive **Colorways** inside a single `.ostitch` file (e.g., *Light Shirt*, *Dark Shirt*, *Monochrome*, *Team Red/Gold*).
- Instant switching updates canvas preview, stitch simulator, thread usage estimates, and batch multi-colorway export / production worksheet generation without duplicating geometry.

### 5.9 Commercial Thread Chart Support & Production Worksheet (`v1.0.0`)
- Built-in verified thread databases with manufacturer codes, names, hex/RGB values, and sheen notes:
  - **Brother** (PEC 64-color canonical + Brother Embroidery Poly 900)
  - **Madeira** (Classic Rayon 40, Polyneon 40)
  - **Isacord** (Polyester 40)
  - **Robison-Anton** (Rayon & Poly)
  - **Sulky** (Rayon 40)
  - **DMC** (Embroidery Floss / Cotton)
- **Auto Color Matching**: ΔE (CIELAB) nearest-thread conversion between charts (e.g., convert a whole design from Brother to Isacord in one click) and **Color Palette Export** across `.PES`, `.DST`, `.JEF`, `.EXP`, `.VP3`.
- **Production Worksheet (PDF / HTML)**: Printable operator sheet with 1:1/scaled design preview, hoop dimensions, stitch/trim/jump counts, estimated run time (at configurable SPM), estimated bobbin & top-thread length (meters), and ordered color-change table with spool codes.

---

## 6. Pillar 4 — Cross-Platform Packaging & Distribution (`v0.8` – `v1.0`)

| Platform | Runtime Library | Package Formats | OS Integration | Target |
| :--- | :--- | :--- | :--- | :--- |
| **Windows (x64)** | `open_stitch_core.dll` | Portable `.zip`, Inno Setup `.exe` (`windows/installer/open_stitch_studio.iss`), future WinGet manifest + code signing | Start Menu/Desktop shortcuts, `.ostitch` file association, CLI launch arg | `v0.7.0` (built) → `v0.8.0` (CI + signing) |
| **macOS (Universal / arm64 + x64)** | `libopen_stitch_core.dylib` | Signed & notarized `.dmg` wrapping `.app` bundle (with `@rpath` / `Frameworks/` dylib embedding) | `.ostitch` UTI / `CFBundleDocumentTypes`, native macOS menu bar | `v0.8.0` |
| **Linux (x64)** | `libopen_stitch_core.so` | `.AppImage` + `.deb` (and future Flatpak) | `.desktop` launcher, MIME XML for `application/x-open-stitch`, icon cache | `v0.8.0` |
| **Web (PWA / WASM)** | `open_stitch_core.wasm` (via `flutter_rust_bridge` + `wasm-pack`) | Static offline-first PWA bundle (GitHub Pages ready) | Browser file open/download, IndexedDB recent projects, zero server calls | `v1.0.0` |

### Release Automation Goals
- **GitHub Actions Multi-OS Release Workflow**: Triggered on `v*` tags to run `cargo test`, `flutter analyze`, `flutter test`, build native Rust libs + Flutter bundles for Windows, macOS, Linux, and Web WASM, compile the Inno Setup installer on `windows-latest`, verify checksums (SHA-256), and attach all artifacts to the GitHub Release draft.

---

## 7. Architecture & `.ostitch` Schema Evolution

All heavy geometry, tracing, stitch synthesis, thread matching, and binary encoding remain in **Rust (`rust/open_stitch_core/`)** behind coarse-grained async `flutter_rust_bridge` v2 calls. Flutter owns viewport rendering (60 fps packed `Float32List` stitch buffers), docked UI, shortcuts, and settings.

| Feature Family | Rust (`open_stitch_core`) Responsibility | Flutter (`lib/`) Responsibility | `.ostitch` Schema |
| :--- | :--- | :--- | :--- |
| **Menus, Workspace & Shortcuts** | — | Menu bar, panel layout engine, keymap registry, MRU list | Local app settings (`SharedPreferences` / JSON) |
| **Pen / Bézier / Artboards / Appearance** | `kurbo::BezPath` ops, boolean Pathfinder, Knife/Scissors, `ttf-parser` outlines, `rstar` snap queries | Canvas handles, Smart Guide overlays, Artboard UI, Appearance stack editor | **v2**: `artboards[]`, `layers[]`, cubic `bezPaths`, `appearances[]`, `gradients[]`, `swatches[]` |
| **Auto-Satin / Angles / Motifs / Appliqué** | Medial-axis skeletonization, turning Tatami, Florentine splines, pattern matrices, appliqué generator, `cavalier_contours` offsets | Angle-line canvas gizmos, Motif browser, Appliqué wizard, Fabric Preset selector | **v3**: `angleGuides[]`, `motifDef`, `appliqueConfig`, `fabricPresetId` |
| **Branching / Fonts / Colorways / Charts** | Steiner/Eulerian branching, native font layout & closest-join, CIELAB ΔE chart matcher, PDF/HTML worksheet data | Branch group UI, Lettering inspector, Colorway switcher, Thread Chart picker | **v4**: `branches[]`, `letteringObjects[]`, `colorways[]`, `threadChartId`, `autoStartEnd` |
| **Backward Compatibility** | Versioned serde migration loader | Clear migration prompt when opening older v1–v3 `.ostitch` files | Always preserve v1 read compatibility |

---

## 8. Non-Negotiable Quality Invariants

- **Offline-First & Zero Lock-In**: Every feature runs locally with no mandatory cloud services or subscriptions.
- **MIT License Preservation**: Keep `LICENSE` untouched.
- **Fast Viewport**: Maintain 60 fps pan/zoom on 25,000+ stitch designs via packed typed buffers and coarse-grained async FFI calls.
- **Bilingual Parity**: Every new menu item, tool tooltip, fabric preset, and error state ships simultaneously in **Español (default)** and **English**.
- **Test-Backed Engine**: Every new Rust geometry, stitch, routing, or export module lands with deterministic `cargo test` coverage and binary format validation (`.PES` `#PES0001`, `.DST`, `.JEF`, `.EXP`, `.VP3`).
