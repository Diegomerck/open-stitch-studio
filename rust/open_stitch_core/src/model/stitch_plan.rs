use serde::{Deserialize, Serialize};

use crate::model::geometry::{Bounds2D, Point2D};

/// Low-level needle command kind encoded in packed buffers (`0=Stitch, 1=Jump, 2=Trim`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[repr(u8)]
pub enum StitchKind {
    Stitch = 0,
    Jump = 1,
    Trim = 2,
}

impl StitchKind {
    pub fn from_u8(v: u8) -> Self {
        match v {
            1 => StitchKind::Jump,
            2 => StitchKind::Trim,
            _ => StitchKind::Stitch,
        }
    }
}

/// Internal high-precision stitch point in millimeter coordinates.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct StitchCommand {
    pub x: f64,
    pub y: f64,
    pub kind: StitchKind,
    /// Internal flag marking underlay, travel/underpath, and lock stitches so
    /// TrueView can render them subtly underneath top stitches without changing
    /// the `.PES` stitch format (`3` in packed `commands` buffer; `0` = top stitch).
    pub is_underlay: bool,
}

impl StitchCommand {
    pub fn stitch(x: f64, y: f64) -> Self {
        Self {
            x,
            y,
            kind: StitchKind::Stitch,
            is_underlay: false,
        }
    }

    pub fn underlay(x: f64, y: f64) -> Self {
        Self {
            x,
            y,
            kind: StitchKind::Stitch,
            is_underlay: true,
        }
    }

    pub fn jump(x: f64, y: f64) -> Self {
        Self {
            x,
            y,
            kind: StitchKind::Jump,
            is_underlay: false,
        }
    }

    pub fn trim(x: f64, y: f64) -> Self {
        Self {
            x,
            y,
            kind: StitchKind::Trim,
            is_underlay: false,
        }
    }

    pub fn from_point(p: Point2D, kind: StitchKind) -> Self {
        Self {
            x: p.x,
            y: p.y,
            kind,
            is_underlay: false,
        }
    }

    pub fn point(&self) -> Point2D {
        Point2D::new(self.x, self.y)
    }
}

/// Packed stitch buffer for a single color block in sew-out order.
///
/// Uses flat `coords_mm` (`[x0, y0, x1, y1, ...]`) and `commands`
/// (`0=Stitch, 1=Jump, 2=Trim`) so Flutter paints at 60 fps and FRB stays
/// WASM-safe without nested vectors.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StitchColorBlock {
    pub brother_index: u8,
    pub brother_name: String,
    pub color_r: u8,
    pub color_g: u8,
    pub color_b: u8,
    pub object_ids: Vec<String>,
    pub coords_mm: Vec<f32>,
    pub commands: Vec<u8>,
    pub stitch_count: u32,
    pub jump_count: u32,
    pub trim_count: u32,
}

/// Complete generated stitch plan ready for canvas preview and `.PES` export.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StitchPlan {
    pub blocks: Vec<StitchColorBlock>,
    pub total_stitches: u32,
    pub total_jumps: u32,
    pub total_trims: u32,
    pub color_count: u32,
    pub bounds: Bounds2D,
    pub width_mm: f64,
    pub height_mm: f64,
    pub exceeds_hoop: bool,
}

impl StitchPlan {
    pub fn empty() -> Self {
        Self {
            blocks: Vec::new(),
            total_stitches: 0,
            total_jumps: 0,
            total_trims: 0,
            color_count: 0,
            bounds: Bounds2D::empty(),
            width_mm: 0.0,
            height_mm: 0.0,
            exceeds_hoop: false,
        }
    }
}
