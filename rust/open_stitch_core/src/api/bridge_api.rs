use anyhow::Result;

pub use crate::geom::boolean::{
    BooleanOpKind, PathfinderLayerInput, PathfinderOpKind, PathfinderPiece,
};
pub use crate::geom::lettering::{TextAlignment, TextFontStyle};
pub use crate::model::element::{
    MachineConfig, ReverseRailsMode, SatinMethod, SatinRails, SatinSplitMethod, StitchParams,
    StitchType, StudioObject,
};
pub use crate::model::geometry::{
    BezCmd, Bounds2D, Point2D, Polygon2D, Ring2D, VectorDocument, VectorShape, VectorSubPath,
};
pub use crate::model::palette::BrotherColorMatch;
pub use crate::model::stitch_plan::{StitchColorBlock, StitchKind, StitchPlan};
pub use crate::trace::vtracer_engine::{TraceClusteringMode, TraceConfig};

/// Returns the `open_stitch_core` crate version string.
#[flutter_rust_bridge::frb(sync)]
pub fn open_stitch_core_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

/// Traces encoded PNG/JPEG image bytes using `vtracer` 1.0 in seam-free cutout mode.
pub fn trace_image(image_bytes: Vec<u8>, config: TraceConfig) -> Result<VectorDocument> {
    crate::trace::vtracer_engine::trace_image(&image_bytes, &config)
}

/// Imports an SVG document into our millimeter `VectorDocument` IR.
pub fn import_svg(svg_text: String, target_width_mm: f64) -> Result<VectorDocument> {
    crate::trace::svg_import::import_svg(&svg_text, target_width_mm)
}

/// Matches an RGB color to the canonical 64-color Brother PEC thread palette.
#[flutter_rust_bridge::frb(sync)]
pub fn match_brother_color(r: u8, g: u8, b: u8) -> BrotherColorMatch {
    crate::model::palette::find_nearest(r, g, b).into()
}

/// Generates a routed, lock-stitched, machine-constrained `StitchPlan` from studio objects.
pub fn generate_stitches(
    objects: Vec<StudioObject>,
    machine: MachineConfig,
) -> Result<StitchPlan> {
    Ok(crate::routing::autoroute::generate_stitch_plan(
        &objects, &machine,
    ))
}

/// Converts a traced/imported `VectorDocument` into studio objects and generates stitches.
pub fn generate_stitches_from_document(
    doc: VectorDocument,
    defaults: StitchParams,
    machine: MachineConfig,
) -> Result<StitchPlan> {
    let objects = crate::routing::autoroute::objects_from_document(&doc, &defaults);
    Ok(crate::routing::autoroute::generate_stitch_plan(
        &objects, &machine,
    ))
}

/// Returns the MST + shortest-branch-first DFS sew-out order of object IDs.
#[flutter_rust_bridge::frb(sync)]
pub fn autoroute_object_order(objects: Vec<StudioObject>) -> Vec<String> {
    crate::routing::autoroute::autoroute_object_order(&objects)
}

/// Exports a `StitchPlan` to a valid binary Brother `#PES0001` buffer.
pub fn export_pes(
    plan: StitchPlan,
    label: String,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    crate::export::pes::export_pes(&plan, &label, offset_x_mm, offset_y_mm)
}

/// Exports a `StitchPlan` to a valid binary Tajima `.DST` buffer.
pub fn export_dst(
    plan: StitchPlan,
    label: String,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    crate::export::dst::export_dst(&plan, &label, offset_x_mm, offset_y_mm)
}

/// Exports a `StitchPlan` to a valid binary Janome `.JEF` buffer.
pub fn export_jef(
    plan: StitchPlan,
    label: String,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    crate::export::jef::export_jef(&plan, &label, offset_x_mm, offset_y_mm)
}

/// Exports a `StitchPlan` to a valid binary Melco/Bernina `.EXP` buffer.
pub fn export_exp(
    plan: StitchPlan,
    label: String,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    crate::export::exp::export_exp(&plan, &label, offset_x_mm, offset_y_mm)
}

/// Exports a `StitchPlan` to a valid binary Pfaff/Husqvarna `.VP3` buffer.
pub fn export_vp3(
    plan: StitchPlan,
    label: String,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    crate::export::vp3::export_vp3(&plan, &label, offset_x_mm, offset_y_mm)
}

/// Exports a `StitchPlan` to a valid binary Singer `.XXX` buffer.
pub fn export_xxx(
    plan: StitchPlan,
    label: String,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    crate::export::xxx::export_xxx(&plan, &label, offset_x_mm, offset_y_mm)
}

/// Exports a `StitchPlan` to a valid binary Husqvarna Viking `.HUS` buffer.
pub fn export_hus(
    plan: StitchPlan,
    label: String,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    crate::export::hus::export_hus(&plan, &label, offset_x_mm, offset_y_mm)
}

/// Applies a 2D boolean operation (`Union`, `Difference`, `Intersect`, or `Exclude`) to
/// two closed polygon sets using `cavalier_contours`.
pub fn boolean_polygons(
    subject: Vec<Polygon2D>,
    clip: Vec<Polygon2D>,
    op: BooleanOpKind,
) -> Result<Vec<Polygon2D>> {
    Ok(crate::geom::boolean::boolean_polygon_sets(
        &subject, &clip, op,
    ))
}

/// Applies a multi-layer Pathfinder operation (`Divide`, `Trim`, or `Merge`)
/// across closed-polygon layers ordered bottom-to-top.
pub fn pathfinder_polygons(
    layers: Vec<PathfinderLayerInput>,
    op: PathfinderOpKind,
) -> Result<Vec<PathfinderPiece>> {
    Ok(crate::geom::boolean::pathfinder_polygon_layers(&layers, op))
}

/// Simplifies a list of polygons using Ramer–Douglas–Peucker in millimeters.
#[flutter_rust_bridge::frb(sync)]
pub fn simplify_polygons(polygons: Vec<Polygon2D>, tolerance_mm: f64) -> Vec<Polygon2D> {
    crate::geom::simplify::simplify_polygons(&polygons, tolerance_mm)
}

/// Offsets closed polygons outward (`delta_mm > 0`) or inward (`delta_mm < 0`)
/// using `cavalier_contours`. Open paths with `delta_mm > 0` expand into a
/// closed capsule polygon of half-width `delta_mm`.
pub fn offset_polygons(polygons: Vec<Polygon2D>, delta_mm: f64) -> Result<Vec<Polygon2D>> {
    Ok(crate::geom::offset::offset_polygons(&polygons, delta_mm))
}

/// Expands open polylines and closed polygon boundaries into closed filled
/// stroke outline polygons of total width `stroke_width_mm`.
pub fn expand_stroke_polygons(
    polygons: Vec<Polygon2D>,
    stroke_width_mm: f64,
) -> Result<Vec<Polygon2D>> {
    Ok(crate::geom::offset::expand_stroke_polygons(
        &polygons,
        stroke_width_mm,
    ))
}

/// Cuts open polylines and closed polygons along the segment `cut_start -> cut_end`,
/// returning separated polygon groups when at least one path is cut.
pub fn knife_cut_polygons(
    polygons: Vec<Polygon2D>,
    cut_start: Point2D,
    cut_end: Point2D,
) -> Result<Vec<Vec<Polygon2D>>> {
    Ok(crate::geom::knife::knife_cut_polygons(
        &polygons, cut_start, cut_end,
    ))
}

/// Exports visible vector layers from `objects` as a standalone millimeter SVG.
pub fn export_svg(objects: Vec<StudioObject>, label: String) -> Result<String> {
    crate::export::svg::export_svg(&objects, &label)
}

/// Generates clean closed vector polygons (with preserved interior counter holes)
/// for straight or curved-arc embroidery lettering.
#[allow(clippy::too_many_arguments)]
pub fn generate_text_polygons(
    text: String,
    font_style: TextFontStyle,
    font_size_mm: f64,
    letter_spacing_mm: f64,
    alignment: TextAlignment,
    arc_angle_deg: f64,
    arc_radius_mm: f64,
    origin_x: f64,
    origin_y: f64,
) -> Result<Vec<Polygon2D>> {
    crate::geom::lettering::generate_text_polygons(
        &text,
        font_style,
        font_size_mm,
        letter_spacing_mm,
        alignment,
        arc_angle_deg,
        arc_radius_mm,
        origin_x,
        origin_y,
    )
}

/// Automatically converts thin closed vector outlines, annular rings, elongated
/// ink ribbons, or open polylines into two-rail Satin Columns with corner rungs.
#[flutter_rust_bridge::frb(sync)]
pub fn auto_convert_to_satin(polygons: Vec<Polygon2D>, satin_width_mm: f64) -> Option<SatinRails> {
    crate::satin::auto_convert::auto_convert_to_satin(&polygons, satin_width_mm)
}
