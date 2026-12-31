# Open Stitch Studio — Architecture & Docked Studio Blueprint

> **Purpose**: Single source of truth for pivoting `open_stitch_studio` from its v0.1 4-step pure-Dart wizard into a **Wilcom / Inkscape-style docked embroidery digitizing studio** powered by a Rust core (`open_stitch_core`) connected via `flutter_rust_bridge` (Desktop Windows/macOS/Linux + Web WASM).
>
> Grounded in our audit of `../inkstitch-ref/lib/` and our existing `open_stitch_studio` codebase (`lib/l10n/app_strings.dart`, `lib/models/machine_preset.dart`, `lib/main.dart`, `lib/ui/app_settings.dart`).

---

## 1. Exact Docked Studio Layout

The 4-step wizard (`1. Import → 2. Clean Colors → 3. Generate Stitches → 4. Preview & Export`) is replaced by a persistent, single-workspace docked CAD/digitizing layout where vector geometry, stitch preview, color sequencing, and machine constraints stay live at all times.

```text
+---------------------------------------------------------------------------------------------------+
| [Logo] Archivo  Edición  Trazar  Ver  Máquina  |  [Undo] [Redo]  [Importar] [Auto-Trazar] [Export] |
|                                                |  [TrueView][Puntadas][Vectores][Saltos] [🌙] [⚙]  |  <- Top Menu / Mode Bar (48 px)
+------+-----------------------------------------------------------------------+--------------------+
| [V]  |  0   10   20   30   40   50   60   70   80   90  100 mm               | SECUENCIA (COLOR)  |
| [N]  | +-------------------------------------------------------------------+ | [Restaurar (N)]    |
| [B]  | |               Brother SE600 · Bastidor 100×100 mm                 | | ▾ #58 Harvest Gold |
| [E]  | |             +-------------------------------------+               | |   👁 🔒 Tatami  4.4k|
| ---- | |             |                                     |               | | ▾ #20 Black        |
| [T]  | |             |      Infinite Millimeter Canvas     |               | |   👁 🔒 Satín   1.9k|
| [R]  | |             |      (Vector + Live Stitches +      |               | |   👁 🔒 Tatami  0.6k|
| [S]  | |             |       Nodes / Satin Rails+Rungs)    |               | | ▾ #29 White        |
| [F]  | |             |                                     |               | |   👁 🔒 Tatami  0.2k|
| ---- | |             +-------------------------------------+               | +--------------------+
| [M]  | |                                                                   | | PROPIEDADES        |
| [H]  | |           [ ◀  ▶  ━━━━━━━━━●━━━━━━━━━━  4,812 / 9,640 ]           | | Tipo: [Tatami|Satín|
| [⌖]  | |                        (Optional Simulator Scrubber)              | |       Pespunte]    |
|      | +-------------------------------------------------------------------+ | Ángulo / Densidad  |
|      |                                                                       | Underlay / Comp.   |
+------+-----------------------------------------------------------------------+--------------------+
| Puntadas: 9,640  |  Saltos/Cortes: 24  |  84.2 × 81.6 mm (OK)  |  X: 42.1 Y: 38.5 mm  | 125% | SE600 |  <- Status Bar (30 px)
+---------------------------------------------------------------------------------------------------+
  50px                             Flex Expanded                                       340 px
```

### 1.1 Top Menu & Mode Bar (`48 px` height)
- **Left — Menus & Document Actions**:
  - Brand mark (`Open Stitch Studio`) + File actions: **Nuevo** (`New`), **Importar imagen** (`PNG/JPG` → backdrop + auto-trace popover), **Importar SVG**, **Exportar `.PES`** (and future `.DST` / `.JEF` via `libembroidery`), **Deshacer / Rehacer** (`Ctrl+Z` / `Ctrl+Y`).
- **Center — View & Rendering Toggles**:
  - **Tela clara / Estudio oscuro** (canvas fabric background toggle, default Light Fabric `#F2F2EE`).
  - **TrueView** (shaded 3D thread rendering) vs. **Puntadas** (flat thread lines), **Vectores** (editable Bezier outlines/rails), **Pinchazos** (needle drop dots), **Saltos** (dashed jump/trim paths), **Cuadrícula** (10 mm / 50 mm grid), **Bastidor** (active machine hoop guide).
  - **Simulador** toggle (reveals floating stitch-out playback scrubber at bottom of canvas).
- **Right — Environment Controls**:
  - Compact **Machine Preset** pill (`Brother SE600 · 100×100 mm`) clicking directly to switch machine or open custom hoop size.
  - Quick **Light / Dark UI Theme** toggle (`buildLightTheme()` / `buildDarkTheme()`).
  - **Configuración** (`Settings`) modal/drawer button (Language `Español` default / `English`, Appearance, Machine Preset).

### 1.2 Left Vertical Drawing & Digitizing Toolbar (`50 px` width)
Exclusive tool groups with localized hover tooltips (Wilcom/Ink/Stitch terminology) and single-key shortcuts:
1. **Selection & Cleanup**:
   - `V` **Seleccionar** (`Select`): Click object to inspect/edit; `Shift+Click` toggles multi-selection; `Delete`/`Backspace` excludes (guarded when any text field has focus).
   - `N` **Editar nodos** (`Node / Reshape`): Direct Bezier anchor/handle editing, stitch-angle handle dragging, Satin rail/rung node editing, and start/stop entry-exit marker placement.
   - `B` **Selección por área** (`Box Select`): Drag dashed cyan marquee rectangle to select all objects whose center or bounds fall inside.
   - `E` **Borrador** (`Eraser`): Circular brush cursor with interpolated swipe sampling to exclude touched elements in one stroke.
2. **Trace & Digitize Creation**:
   - `T` **Auto-trazar imagen** (`Trace Raster`): Opens docked/floating `vtracer` 1.0 panel (color count `2–8`, `watershed` vs `color-cluster`, `cutout` seam-free mode, dark outline snap, speckle filter, preview & commit into editable vector objects).
   - `R` **Pespunte** (`Running Stitch`): Click-draw open/closed vector strokes (single run, triple/bean stitch).
   - `S` **Columna Satín** (`Satin Column`): Draw two parallel rails + cross-rungs (Ink/Stitch ladder model) or convert stroke to satin.
   - `F` **Relleno Tatami** (`Tatami Fill`): Draw closed filled polygons (with optional interior hole cutouts).
3. **Transform & Viewport**:
   - `M` **Mover / Transformar** (`Transform`): Drag to reposition design/selection inside hoop, scale with locked/unlocked aspect ratio, rotate around center.
   - `H` **Mano / Desplazar** (`Pan`, also `Space + drag` / middle mouse).
   - `⌖` **Centrar en bastidor** (`Center in Hoop`): Snaps design center to `(0, 0) mm`.

### 1.3 Center Infinite Hoop Canvas (`Expanded`)
- **Coordinate System**: True millimeter world coordinates centered on the active machine hoop origin `(0, 0) mm`.
- **Default Hoop**: **Brother SE600 (`100 × 100 mm`)** from `MachinePresets.defaultPreset`, updating live when switching to `PE800` (`130 × 180 mm`), `SE1900`, or `Custom` (`40–360 mm`).
- **Visual Layers (back to front)**:
  1. Canvas background (`#F2F2EE` Light Fabric default or `#0E1318` Dark Studio) + 10 mm minor / 50 mm major millimeter grid + optional top/left ruler strips.
  2. Optional translucent source raster backdrop (toggleable opacity for manual digitizing/tracing).
  3. Centered machine hoop outline (switches to high-contrast red warning outline when `preset.exceedsHoop(design)`).
  4. Generated stitch segments from `open_stitch_core` (rendered from packed `Float32List` buffers for smooth 60 fps pan/zoom at 25,000+ stitches), plus optional jump connectors and needle drop dots.
  5. Vector overlay (Bezier outlines, Satin rails + rungs, active cyan selection halos, Bezier/angle/entry-exit handles, dashed Box Select marquee, circular Eraser brush).
- **Floating Overlays**: Bottom-right zoom controls (`-`, `Ajustar`, `+`) and optional bottom-center Stitch-Out Simulator scrubber.

### 1.4 Right Docked Panel (`340 px` width, resizable `300–420 px`, vertical split)
- **Top Half — Color-Object Sequence List** (Wilcom Color-Object List):
  - Displays the exact machine sew-out order grouped by thread color block (`#58 Harvest Gold`, `#20 Black`, `#29 White`, etc.) with expandable child stitch objects.
  - **Drag-and-drop reordering** of both color blocks and individual objects (re-runs fast Rust routing/jump optimization).
  - Per-row controls: color swatch (click to pick from Brother 64-color palette), stitch type pill (`Tatami`, `Satín`, `Pespunte`), stitch count, visibility eye (`👁`), lock (`🔒`), and quick exclude/delete.
  - Persistent **Restaurar eliminados (`N`)** banner whenever `excludedRegionCount > 0`.
  - **Auto-Optimize Sequence** button (color-sort + nearest-neighbor routing to minimize trims/jumps).
- **Bottom Half — Context-Sensitive Properties Inspector**:
  - **Single Fill/Tatami Object selected**: Stitch type switcher, Stitch Angle (`0–180°`), Row Spacing (`0.25–1.00 mm`), Max Stitch Length (`1.5–12.0 mm`), Stagger (`3–4` rows), Directional Pull Compensation (`mm` & `%`), Shape Expand (`mm`), Gap Fill Rows, Underlay stack (`Edge-Run`, `Tatami Underlay` angle/spacing/inset), Underpath toggle, Lock Stitches (Start/End), and **Eliminar / Excluir**.
  - **Single Satin Object selected**: Satin method (`Satín`, `Zigzag`, `Puntada E`, `Puntada S`), Density/Spacing (`0.25–1.00 mm`), Pull Compensation (`mm` / `%`), Push Compensation (`mm`), Max Stitch Length & Split Method (`Estándar`, `Simple`, `Escalonado`), Short-Stitch Sawtooth Inset, Underlay stack (`Refuerzo central`, `Contorno`, `Zigzag / Alemán`), Reverse Rails, and **Eliminar / Excluir**.
  - **Single Running Stitch Object selected**: Stitch length (`1.0–6.0 mm`), Curve tolerance (`mm`), Repeats / Bean stitch (`1×`, `3×`), Lock stitches.
  - **Multiple Objects selected**: Count header (`N elementos seleccionados`), batch stitch-type override, alignment tools, and **Eliminar N seleccionados**.
  - **No Object selected (Document Inspector)**: Design label (`LA:`, max 16 ASCII), exact physical Width/Height (mm) + aspect lock, Rotation (`0–360°`), Hoop Offset (`X, Y mm`), Hoop Overflow warning banner, and Export `.PES` button.

### 1.5 Bottom Status Bar (`30 px` height)
Single non-wrapping horizontal bar with crisp tabular numerals:
- **Total Stitches** (`Puntadas: 9,640`)
- **Jumps / Trims** (`Saltos/Cortes: 24`)
- **Active Colors** (`Colores: 5 / 6`)
- **Dimensions & Hoop Status** (`84.2 × 81.6 mm` — green check or red `Excede el bastidor` indicator)
- **Live Cursor Coords** (`X: 42.1 mm, Y: 38.5 mm`)
- **Zoom Level** (`125%`, click to reset to Fit Hoop)
- **Active Machine Preset** (`Brother SE600 · 100×100 mm · .PES`, click to switch)

---

## 2. What to Keep vs. Scrap

| Status | Path | Decision & Rationale |
| :--- | :--- | :--- |
| **KEEP** | `lib/l10n/app_strings.dart` | Pure-Dart Spanish (default) + English localization with Wilcom/embroidery tooltips. Extend with new docked studio, tool, node-edit, and simulator strings. |
| **KEEP** | `lib/models/machine_preset.dart` | Clean pure-Dart `MachinePreset` / `MachinePresets` (`Brother SE600` `100×100 mm` default, `PE800`, `SE1900`, `Custom`, overflow math). |
| **KEEP** | `lib/main.dart` | Retain `buildLightTheme()`, `buildDarkTheme()`, and `OpenStitchStudioApp` shell; point `home:` to the new `StudioScreen` once Phase 3 lands. |
| **KEEP** | `lib/ui/app_settings.dart` | Persisted `AppSettingsController` & `AppSettingsScope` (`SharedPreferences` for language, theme, machine preset, custom hoop). |
| **KEEP** | `lib/ui/settings_screen.dart` | Clean localized Settings UI; convert from full-page swap to modal dialog / side drawer in the docked studio. |
| **KEEP** | `lib/ui/machine_preset_selector.dart` | Reusable machine dropdown + spec pills + custom hoop sliders; reuse inside Settings and Top Bar / Document Inspector. |
| **KEEP** | `lib/exporters/brother_palette.dart` | Canonical 64-color Brother PEC thread RGB palette (indices `1..64`) and nearest-color lookup. Mirror identical RGB table in Rust `open_stitch_core`. |
| **KEEP** | `LICENSE` | Untouched MIT license (strict invariant). |
| **KEEP** | `test/machine_preset_test.dart`, `test/settings_and_l10n_test.dart` | Keep and update UI tests to target the docked `StudioScreen` in Phase 3. |
| **ADAPT** | `lib/models/stitch_point.dart`, `lib/models/stitch_object.dart`, `lib/models/design.dart` | Evolve into lightweight Dart view-models / DTO wrappers around `flutter_rust_bridge` structs (adding Satin rails+rungs, lock-stitch metadata, color-block sequence order, packed stitch buffers, and undo/redo document snapshots). |
| **ADAPT** | `lib/ui/stitch_canvas.dart` | Upgrade from wizard preview canvas into the infinite millimeter studio canvas: keep `Light Fabric / Dark Studio`, hoop overflow, grid, Box Select, and Eraser; add rulers, vector/node handles, Satin rail+rung visualization, TrueView rendering, and Simulator scrubber. |
| **ADAPT → RETIRE** | `lib/exporters/pes_exporter.dart`, `lib/exporters/exporter_base.dart`, `test/pes_exporter_test.dart` | Keep during Phase 1–2 as a golden `#PES0001` binary parity reference for verifying Rust `libembroidery` output; retire or retain strictly as an offline verification test once Rust export parity is green. |
| **SCRAP** | `lib/ui/home_screen.dart` | Scrap 4-step wizard state machine (`WorkflowStep` stepper, dual image preview pane) and replace with `StudioScreen` docked shell in Phase 3. |
| **SCRAP** | `lib/ui/properties_panel.dart` | Scrap 2,300-line wizard-coupled panel and split cleanly into `sequence_panel.dart` (Color-Object list) + `inspector_panel.dart` (context-sensitive properties) + `trace_panel.dart` (on-demand vtracer controls). |
| **SCRAP** | `lib/pipeline/color_quantizer.dart` | Replaced by Rust `open_stitch_core::trace` (`vtracer` 1.0 full-resolution color clustering / watershed without destructive downscale). |
| **SCRAP** | `lib/pipeline/vectorizer.dart`, `svg_path_parser.dart`, `vtracer_bridge_stub.dart`, `vtracer_bridge_web.dart` | Replaced by native Rust `vtracer` 1.0 + `usvg`/`kurbo` inside `open_stitch_core` (compiled natively on Desktop and to WASM on Web via `flutter_rust_bridge`). |
| **SCRAP** | `lib/pipeline/stitch_generator.dart` | Replaced by Ink/Stitch-grade Rust geometry & stitch engine (`open_stitch_core::fill`, `satin`, `geom`, `routing`). |
| **SCRAP** | `web/vtracer/*`, `test/vtracer_and_svg_test.dart`, legacy parts of `test/stitch_generator_test.dart` | Replaced by `flutter_rust_bridge` WASM bundle and native `cargo test` + FRB integration tests in Phase 4. |

---

## 3. Rust Engine Architecture (`open_stitch_core`)

### 3.1 Workspace & Bridge Stack
- **Location**: `rust/open_stitch_core/` (Rust Cargo crate compiled as `cdylib` + `staticlib` + `rlib` for Windows/macOS/Linux native FFI and `wasm32-unknown-unknown` for Web PWA).
- **Bridge**: `flutter_rust_bridge` v2 (generated Dart bindings in `lib/src/rust/`), executing all heavy tracing, polygon offsetting, Tatami/Satin generation, and export asynchronously off the Flutter UI isolate / main thread.
- **Core Rust Dependencies**:
  - `vtracer` (`1.0` / `visioncortex`) — native raster-to-vector Bezier spline tracing (`cutout` + `watershed` / `color-cluster`).
  - `geo` + `geo-clipper` / `i_overlay` (or `cavalier_contours`) — numerically exact polygon offsetting (shrink/expand), boolean cutouts, self-intersection repair (`make_valid`), and line-polygon grating intersections.
  - `kurbo` — exact cubic/quadratic Bezier flattening, arc-length parameterization, and tangent/normal evaluation.
  - `petgraph` — Eulerian fill stitch graph, Hierholzer traversal, Dijkstra shortest-path interior underpathing, and component auto-routing.
  - `rstar` — R-tree spatial index replacing Shapely's `STRtree` for fast fill-row / travel-edge crossing queries and canvas hit-testing.
  - `image` — pure-Rust PNG/JPG decoding and optional clean pre-quantization.
  - `libembroidery` (vendored C library compiled via `build.rs` + `cc` crate, with a safe Rust FFI module; pure-Rust `#PES0001` fallback/validator for WASM if C-to-WASM compilation requires a shim).

### 3.2 Module Layout & Porting Map from `../inkstitch-ref/lib/`

```text
rust/open_stitch_core/
├── Cargo.toml
├── build.rs                      # Compiles vendored libembroidery C sources for native targets
└── src/
    ├── lib.rs
    ├── api/
    │   └── bridge_api.rs         # Coarse-grained FRB v2 async API & packed Flutter DTOs
    ├── model/
    │   ├── geometry.rs           # Point2D, BezierPath, Polygon2D (outer + holes), SatinRails
    │   ├── element.rs            # StudioObject enum: TatamiFill | SatinColumn | RunningStitch
    │   ├── stitch_plan.rs        # StitchCommand (Stitch/Jump/Trim/ColorChange/End), ColorBlock
    │   └── palette.rs            # Canonical 64-color Brother PEC RGB palette & nearest matcher
    ├── trace/
    │   ├── vtracer_engine.rs     # vtracer 1.0 wrapper (cutout seam-free + watershed/color-cluster)
    │   └── svg_import.rs         # Vector SVG path & color importer via kurbo/usvg
    ├── geom/
    │   ├── offset.rs             # Exact polygon expand/inset (replaces Shapely buffer/make_valid)
    │   ├── running.rs            # Zhao-Saalfeld sleeve-fitting even_running_stitch & bean stitch
    │   └── simplify.rs           # Topology-preserving smoothing & collinearity cleanup
    ├── fill/
    │   ├── grating.rs            # Origin-aligned scanline grating & 4-row brick stagger
    │   ├── pull_comp.rs          # Directional pull compensation (adjust_shape_for_pull_compensation)
    │   ├── tatami.rs             # Eulerian graph + Hierholzer lawn-mowing + interior underpathing
    │   └── underlay.rs           # Inset Tatami underlay (multi-angle) + Edge-Run underlay
    ├── satin/
    │   ├── rails.rs              # Auto rail alignment + adaptive 2-pass plot_points_on_rails
    │   ├── rungs.rs              # Rung detection, synthetic rungs & flattened_sections splitting
    │   ├── compensation.rs       # Push comp (rail trim/extend) + directional pull comp + sawtooth inset
    │   ├── split_points.rs       # Long-stitch splitting (default, simple, staggered, random phase)
    │   ├── underlay.rs           # Center-walk, contour walk & zigzag ("German") underlay
    │   └── stitches.rs           # Satin, Zigzag, E-stitch & S-stitch top-layer generators
    ├── routing/
    │   ├── autoroute.rs          # Shortest-path + DFS underpathing + MST minimum jump augmentation
    │   └── lock_stitch.rs        # Tie-in / tie-off lock stitches (relative & absolute)
    └── export/
        ├── libembroidery_ffi.rs  # Safe Rust bindings to libembroidery (PES/DST/JEF/EXP/VP3)
        └── pes_validator.rs      # #PES0001 header, PEC offset, LA: label & Brother index checks
```

### 3.3 Exact Technical Requirements per Subsystem
1. **Tracing (`src/trace/vtracer_engine.rs`)**:
   - Run `vtracer` 1.0 directly on full-resolution RGBA pixels (no premature `200 px` downscale).
   - Default config for embroidery-ready flat art: `hierarchical = Cutout` (seam-free non-overlapping regions so dark outlines never emit stacked silhouettes behind fills), `mode = Spline`, selectable `clustering = Watershed | ColorCluster`, conservative `corner_threshold = 60`, `splice_threshold = 45`, `length_threshold = 4.0`, `filter_speckle = 2`.
   - Hybrid dark-detail rescue: preserve small high-contrast dark details (`>= 6 px`, e.g., noses/dots) without dilating thin separated strokes (e.g., toes).
   - Map traced region colors to the 64-color Brother PEC palette and emit independent editable `StudioObject`s (with outer rings + interior holes preserved).
2. **Tatami Fill, Pull Comp & Underlay (`src/fill/` — ported from `inkstitch-ref/lib/stitches/tatami_fill.py`, `fill.py`, `elements/fill_stitch.py`)**:
   - **Directional Pull Compensation** (`pull_comp.rs`): Extend grating segments along stitch direction (`offset_points` by `pull_comp_mm` and `pull_comp_percent`), buffer/union back into a valid compensated polygon, while skipping pull expansion on thin dark outline layers unless explicitly overridden.
   - **Origin-Aligned Grating & Stagger** (`grating.rs`): Align scanline rows to canvas origin so abutting regions at the same angle tile invisibly; default 4-row stagger (`adjust_stagger`).
   - **Eulerian Stitch Graph + Interior Underpathing** (`tatami.rs`):
     - Build multi-graph of grating segments + outline segments (doubling every other outline edge + eulerizing odd-degree nodes).
     - Build interior travel graph from `+45°`, `-45°`, and `90°` gratings, indexing fill segments in `rstar` R-tree and weighting interior edges inversely by distance to boundary so travel stitches stay buried inside the fill instead of walking visibly on the edge.
     - Traverse with Hierholzer's algorithm favoring most-recently-visited outline nodes (lawn-mowing order) and emit `gap_fill_rows` pairs where needed.
   - **Underlay** (`underlay.rs`): Inset shape via `geom::offset` (`fill_underlay_inset_mm`), stitch optional Edge-Run perimeter and/or coarse cross-angle Tatami underlay before top fill; for tiny regions (`area < 25 mm²`, e.g., eye sparkles), automatically use tighter `0.25 mm` spacing + fine perimeter running stitch and skip bulky underlay.
3. **Satin Column Engine (`src/satin/` — ported from `inkstitch-ref/lib/elements/satin_column/`)**:
   - **Rails & Rungs** (`rails.rs`, `rungs.rs`): Automatically detect/align reversed rails (`get_rails_to_reverse`), cut rails at cross-rungs into paired `flattened_sections`, and synthesize rungs for 2-rail columns.
   - **Adaptive Stitch Spacing** (`rails.rs`): Port `plot_points_on_rails` using perpendicular `_stitch_distance` with 2-pass convergence so converging V-tips and curved corners keep uniform visual density without bunching.
   - **Compensation & Short-Stitch Sawtooth** (`compensation.rs`): Support push compensation (`apply_push_comp` extending/trimming rail ends), pull compensation (expanding stitch width per side), and `inset_short_stitches_sawtooth` to prevent thread buildup on tight inner bends.
   - **Split Stitches & Underlay** (`split_points.rs`, `underlay.rs`): Automatically split stitches exceeding `max_stitch_length_mm` (default/staggered/simple) and generate Center-Walk, Contour-Walk, and Zigzag ("German") underlay before top-layer `Satin` / `Zigzag` / `E-stitch` / `S-stitch`.
4. **Routing & Lock Stitches (`src/routing/` — ported from `autoroute.py`, `lock_stitch.py`)**:
   - Minimize jumps across same-color objects using MST/nearest-neighbor component connection + start/end point handoff between sequential objects.
   - Travel-stitch gaps `< 2.0 mm`, jump `2.0–3.0 mm`, emit trim + tie-off/tie-in lock stitches (`RelativeLock` / `AbsoluteLock`) on jumps `> 3.0 mm` and color changes.
5. **Export via `libembroidery` (`src/export/`)**:
   - Wrap `libembroidery` C API (`embPattern_create`, `embPattern_addThread`, `embPattern_addStitchAbs`, `embPattern_write`) to write valid Brother `#PES0001` (with `LA:` label, Brother 1..64 palette indices, hoop centering, and PEC stitch block) plus future `.DST` / `.JEF` / `.VP3` formats.
   - Enforce active `MachinePreset` constraints (`maxStitchLengthMm`, hoop bounds warning, Brother 64 palette).

### 3.4 `flutter_rust_bridge` API Contract (`src/api/bridge_api.rs`)
Keep the FFI boundary **coarse-grained and immutable** (never call Rust per stitch or per paint frame):
- `trace_image_vtracer(bytes: Vec<u8>, config: TraceConfig) -> StudioDocumentDto`
- `import_svg(svg_text: String, target_width_mm: f64) -> StudioDocumentDto`
- `generate_stitches(doc: StudioDocumentDto, machine: MachineConfig) -> StitchPlanDto`
- `regenerate_object(object: StudioObjectDto, machine: MachineConfig, prev_end: Option<Point2D>, next_start: Option<Point2D>) -> ObjectStitchesDto`
- `autoroute_color_block(objects: Vec<StudioObjectDto>) -> Vec<String>` (returns optimized object ID order)
- `export_embroidery(plan: StitchPlanDto, format: ExportFormat, label: String, offset_x_mm: f64, offset_y_mm: f64) -> Vec<u8>`
- Packed stitch output (`Float32List` `[x0, y0, x1, y1, ...]` + `Uint8List` stitch command flags) so Flutter's `CustomPainter` renders tens of thousands of stitches with zero per-point object allocations.

---

## 4. Build Order (4-Phase Execution Checklist)

Each phase is scoped to execute cleanly in a single focused session with clear exit criteria and verification commands.

### Phase 1 — Rust Core Scaffold, `flutter_rust_bridge` & `vtracer` 1.0 Cutout Engine
- [ ] Create `rust/open_stitch_core/` Cargo crate and wire `flutter_rust_bridge` v2 (`lib/src/rust/`) for Desktop (Windows/macOS/Linux) and Web (WASM).
- [ ] Implement `model/` (`geometry.rs`, `element.rs`, `stitch_plan.rs`, `palette.rs` matching Brother 64-color PEC table).
- [ ] Implement `geom/offset.rs` (exact polygon expand/inset & repair) and `geom/running.rs` (Zhao-Saalfeld `even_running_stitch`).
- [ ] Implement `trace/vtracer_engine.rs` wrapping `vtracer` 1.0 (`cutout` seam-free + `watershed` / `color-cluster` + hybrid dark-detail rescue) and `trace/svg_import.rs`.
- [ ] **Exit Criteria**: `cargo test` passes on synthetic logos/circles/toes/noses; Flutter bridge smoke test traces a PNG through Rust cleanly; existing `flutter analyze` & `flutter test` remain 100% green.

### Phase 2 — Ink/Stitch-Grade Stitch Engine & `libembroidery` Exporter in Rust
- [ ] Port `fill/` (`grating.rs`, `pull_comp.rs`, `tatami.rs` Eulerian + Hierholzer + `rstar` interior underpathing, `underlay.rs` multi-angle inset underlay + `< 25 mm²` small-detail refinement).
- [ ] Port `satin/` (`rails.rs` adaptive 2-pass rail plotting, `rungs.rs`, `compensation.rs` push/pull + sawtooth short stitches, `split_points.rs`, `underlay.rs` center-walk/contour/zigzag, `stitches.rs`).
- [ ] Port `routing/` (`autoroute.rs` component ordering + entry/exit propagation, `lock_stitch.rs` tie-in/tie-off around trims and color changes).
- [ ] Integrate `libembroidery` via `build.rs` + `export/libembroidery_ffi.rs` and verify `#PES0001` binary invariants (magic header, PEC offset, `LA:` label, Brother palette indices, stitch decoding) against existing test vectors.
- [ ] **Exit Criteria**: `cargo test` covers Tatami Eulerian continuity, interior underpathing, Satin rail/rung math, small-circle density, lock stitches, and `.PES` binary validity; Rust core replaces all stitch math via `bridge_api.rs`.

### Phase 3 — Docked Wilcom/Inkscape Studio Shell in Flutter
- [ ] Extend `lib/l10n/app_strings.dart` with all docked studio menus, toolbar tooltips, Color-Object sequence labels, Satin/Tatami underlay params, and status bar copy (Español default + English).
- [ ] Build the new docked UI shell replacing `home_screen.dart` and `properties_panel.dart`:
  - `lib/ui/studio_screen.dart` (root docked layout + keyboard shortcut router + undo/redo controller).
  - `lib/ui/top_menu_bar.dart` (File/Edit/Trace/View/Machine actions, view toggles, theme toggle, Settings modal trigger).
  - `lib/ui/tool_rail.dart` (left 50 px vertical drawing & digitizing toolbar).
  - `lib/ui/sequence_panel.dart` (right-top Color-Object sequence list with drag-to-reorder, visibility/lock, Brother thread picker, `Restaurar eliminados` badge).
  - `lib/ui/inspector_panel.dart` (right-bottom context-sensitive Tatami / Satin / Running / Multi-Select / Document inspector).
  - `lib/ui/status_bar.dart` (bottom 30 px metrics, dimensions, overflow warning, cursor mm, zoom, machine preset switcher).
  - `lib/ui/trace_dialog.dart` (on-demand `vtracer` 1.0 auto-digitize dialog/popover).
- [ ] Wire `StudioScreen` to `open_stitch_core` via `flutter_rust_bridge`, keeping `AppSettingsController`, `MachinePreset` (Brother SE600 default), and Light/Dark themes intact.
- [ ] **Exit Criteria**: Docked studio runs smoothly on Desktop & Web with full image import → `vtracer` 1.0 trace → live Tatami/Satin/Running editing → `.PES` export; zero layout overflows at 1280×800 and 1400×900 in both Español and English.

### Phase 4 — Interactive Digitizing Tools, Simulator & Legacy Cleanup
- [ ] Upgrade `lib/ui/stitch_canvas.dart` with packed `Float32List` stitch rendering, millimeter rulers, Bezier node / Satin rail+rung / stitch-angle / entry-exit handle editing, manual draw tools (`R`, `S`, `F`), TrueView thread shading, and floating Stitch-Out Simulator scrubber.
- [ ] Add full Undo/Redo command history (`Ctrl+Z` / `Ctrl+Y`), multi-object alignment/batch editing, and Box Select + Eraser wired directly to Rust object state.
- [ ] Remove retired pure-Dart pipeline & wizard files (`lib/pipeline/*`, `web/vtracer/*`, legacy wizard files/tests) and update README/docs.
- [ ] **Exit Criteria**: `git diff LICENSE` empty; `cargo test --manifest-path rust/open_stitch_core/Cargo.toml` passes; `flutter analyze` has zero issues; `flutter test` passes all unit & docked-studio widget tests; Desktop & Web release builds succeed.
