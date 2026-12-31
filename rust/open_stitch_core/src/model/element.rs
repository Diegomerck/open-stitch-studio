use serde::{Deserialize, Serialize};

use crate::model::geometry::{Point2D, Polygon2D, Ring2D};

/// Primary stitch generation mode for a `StudioObject`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum StitchType {
    TatamiFill,
    SatinColumn,
    RunningStitch,
    TatamiWithOutline,
}

/// Top-layer stitch pattern for a Satin column.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SatinMethod {
    Satin,
    Zigzag,
    EStitch,
    SStitch,
}

/// Long-stitch splitting strategy for Satin columns.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SatinSplitMethod {
    Default,
    Simple,
    Staggered,
}

/// Rail direction alignment mode for two-rail Satin columns.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ReverseRailsMode {
    Automatic,
    None,
    First,
    Second,
    Both,
}

/// Explicit two-rail + cross-rung Satin column definition.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SatinRails {
    pub rail_a: Vec<Point2D>,
    pub rail_b: Vec<Point2D>,
    /// Each rung is a polyline (typically 2 points) crossing both rails.
    pub rungs: Vec<Ring2D>,
    pub reverse_mode: ReverseRailsMode,
}

/// Complete Ink/Stitch-grade stitch parameters for a `StudioObject`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StitchParams {
    // Tatami / Fill
    pub angle_deg: f64,
    pub row_spacing_mm: f64,
    pub max_stitch_length_mm: f64,
    pub staggers: u32,
    pub pull_comp_mm: f64,
    pub pull_comp_percent: f64,
    pub expand_mm: f64,
    pub underpath: bool,
    pub gap_fill_rows: u32,
    pub edge_run_underlay: bool,
    pub tatami_underlay: bool,
    pub tatami_underlay_inset_mm: f64,
    pub tatami_underlay_spacing_mm: f64,
    pub tatami_underlay_angle_offset_deg: f64,
    pub running_stitch_length_mm: f64,
    pub running_stitch_tolerance_mm: f64,

    // Satin
    pub satin_method: SatinMethod,
    pub satin_width_mm: f64,
    pub satin_spacing_mm: f64,
    pub satin_push_comp_mm: f64,
    pub satin_pull_comp_mm: f64,
    pub satin_pull_comp_percent: f64,
    pub satin_max_stitch_length_mm: f64,
    pub satin_split_method: SatinSplitMethod,
    pub satin_short_stitch_distance_mm: f64,
    pub satin_short_stitch_inset_percent: f64,
    pub satin_center_walk_underlay: bool,
    pub satin_contour_underlay: bool,
    pub satin_zigzag_underlay: bool,
    pub satin_contour_inset_mm: f64,
    pub satin_zigzag_spacing_mm: f64,

    // Routing & lock stitches
    pub lock_stitches: bool,
    pub bean_repeats: u32,
}

impl Default for StitchParams {
    fn default() -> Self {
        Self {
            angle_deg: 45.0,
            row_spacing_mm: 0.40,
            max_stitch_length_mm: 3.0,
            staggers: 4,
            pull_comp_mm: 0.20,
            pull_comp_percent: 0.0,
            expand_mm: 0.0,
            underpath: true,
            gap_fill_rows: 0,
            edge_run_underlay: true,
            tatami_underlay: false,
            tatami_underlay_inset_mm: 0.6,
            tatami_underlay_spacing_mm: 1.2,
            tatami_underlay_angle_offset_deg: 90.0,
            running_stitch_length_mm: 2.5,
            running_stitch_tolerance_mm: 0.15,

            satin_method: SatinMethod::Satin,
            satin_width_mm: 1.6,
            satin_spacing_mm: 0.40,
            satin_push_comp_mm: 0.0,
            satin_pull_comp_mm: 0.15,
            satin_pull_comp_percent: 0.0,
            satin_max_stitch_length_mm: 7.0,
            satin_split_method: SatinSplitMethod::Default,
            satin_short_stitch_distance_mm: 0.25,
            satin_short_stitch_inset_percent: 15.0,
            satin_center_walk_underlay: true,
            satin_contour_underlay: false,
            satin_zigzag_underlay: false,
            satin_contour_inset_mm: 0.4,
            satin_zigzag_spacing_mm: 1.8,

            lock_stitches: true,
            bean_repeats: 1,
        }
    }
}

fn default_true() -> bool {
    true
}

/// Editable digitizing object consumed by the Rust stitch engine.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StudioObject {
    pub id: String,
    pub brother_index: u8,
    pub brother_name: String,
    pub color_r: u8,
    pub color_g: u8,
    pub color_b: u8,
    pub visible: bool,
    pub is_dark_outline: bool,
    pub stitch_type: StitchType,
    pub polygons: Vec<Polygon2D>,
    pub satin_rails: Option<SatinRails>,
    pub params: StitchParams,
    /// Independent Vector-mode fill toggle (defaults to `true` for v1 compat).
    #[serde(default = "default_true")]
    pub has_fill: bool,
    /// Independent Vector-mode Brother palette stroke color index (`None` = no stroke).
    #[serde(default)]
    pub stroke_color_index: Option<u8>,
    /// Independent Vector-mode stroke width in millimeters (`0.0` = no stroke).
    #[serde(default)]
    pub stroke_width_mm: f64,
}

/// Machine hoop & stitch-length constraints (defaults to Brother SE600).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct MachineConfig {
    pub hoop_width_mm: f64,
    pub hoop_height_mm: f64,
    pub max_stitch_length_mm: f64,
}

impl Default for MachineConfig {
    fn default() -> Self {
        Self {
            hoop_width_mm: 100.0,
            hoop_height_mm: 100.0,
            max_stitch_length_mm: 7.0,
        }
    }
}
