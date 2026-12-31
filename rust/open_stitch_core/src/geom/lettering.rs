use std::f64::consts::PI;

use anyhow::{bail, Result};
use serde::{Deserialize, Serialize};

use crate::geom::boolean::{boolean_polygon_sets, BooleanOpKind};
use crate::geom::offset::{dedup_ring, ensure_ccw, ensure_cw};
use crate::model::geometry::{signed_area, Point2D, Polygon2D, Ring2D};

/// Geometric stroke-based embroidery font styles (100% offline & WASM-safe).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TextFontStyle {
    BlockSans,
    BlockBold,
    Serif,
}

/// Horizontal text alignment relative to the origin X coordinate.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TextAlignment {
    Left,
    Center,
    Right,
}

#[derive(Debug, Clone)]
struct GlyphSpec {
    advance: f64,
    strokes: Vec<Vec<(f64, f64)>>,
}

impl TextFontStyle {
    fn stroke_ratio(self) -> f64 {
        match self {
            TextFontStyle::BlockSans => 0.14,
            TextFontStyle::BlockBold => 0.21,
            TextFontStyle::Serif => 0.13,
        }
    }

    fn has_serifs(self) -> bool {
        matches!(self, TextFontStyle::Serif)
    }
}

/// Returns normalized glyph strokes in Y-down em space:
/// cap-top at `y = -1.0`, x-height at `y = -0.68`, baseline at `y = 0.0`,
/// descender at `y = +0.25`.
fn glyph_spec(ch: char, serifs: bool) -> GlyphSpec {
    let mut strokes: Vec<Vec<(f64, f64)>> = Vec::new();
    let advance: f64;

    match ch {
        ' ' => {
            return GlyphSpec {
                advance: 0.42,
                strokes,
            };
        }
        'A' => {
            advance = 0.72;
            strokes.push(vec![(0.06, 0.0), (0.36, -1.0), (0.66, 0.0)]);
            strokes.push(vec![(0.18, -0.34), (0.54, -0.34)]);
            if serifs {
                strokes.push(vec![(0.0, 0.0), (0.18, 0.0)]);
                strokes.push(vec![(0.54, 0.0), (0.72, 0.0)]);
            }
        }
        'B' => {
            advance = 0.68;
            strokes.push(vec![(0.10, -1.0), (0.10, 0.0)]);
            strokes.push(vec![
                (0.10, -1.0),
                (0.46, -1.0),
                (0.58, -0.90),
                (0.58, -0.62),
                (0.46, -0.52),
                (0.10, -0.52),
            ]);
            strokes.push(vec![
                (0.10, -0.52),
                (0.50, -0.52),
                (0.62, -0.40),
                (0.62, -0.12),
                (0.50, 0.0),
                (0.10, 0.0),
            ]);
            if serifs {
                strokes.push(vec![(0.02, -1.0), (0.16, -1.0)]);
                strokes.push(vec![(0.02, 0.0), (0.16, 0.0)]);
            }
        }
        'C' => {
            advance = 0.68;
            strokes.push(vec![
                (0.60, -0.82),
                (0.48, -1.0),
                (0.24, -1.0),
                (0.10, -0.82),
                (0.10, -0.18),
                (0.24, 0.0),
                (0.48, 0.0),
                (0.60, -0.18),
            ]);
        }
        'D' => {
            advance = 0.70;
            strokes.push(vec![
                (0.10, -1.0),
                (0.10, 0.0),
                (0.42, 0.0),
                (0.60, -0.18),
                (0.60, -0.82),
                (0.42, -1.0),
                (0.10, -1.0),
            ]);
            if serifs {
                strokes.push(vec![(0.02, -1.0), (0.16, -1.0)]);
                strokes.push(vec![(0.02, 0.0), (0.16, 0.0)]);
            }
        }
        'E' => {
            advance = 0.62;
            strokes.push(vec![(0.54, -1.0), (0.10, -1.0), (0.10, 0.0), (0.56, 0.0)]);
            strokes.push(vec![(0.10, -0.50), (0.48, -0.50)]);
            if serifs {
                strokes.push(vec![(0.02, -1.0), (0.16, -1.0)]);
                strokes.push(vec![(0.02, 0.0), (0.16, 0.0)]);
            }
        }
        'F' => {
            advance = 0.58;
            strokes.push(vec![(0.52, -1.0), (0.10, -1.0), (0.10, 0.0)]);
            strokes.push(vec![(0.10, -0.50), (0.46, -0.50)]);
            if serifs {
                strokes.push(vec![(0.02, 0.0), (0.22, 0.0)]);
            }
        }
        'G' => {
            advance = 0.72;
            strokes.push(vec![
                (0.62, -0.82),
                (0.48, -1.0),
                (0.24, -1.0),
                (0.10, -0.82),
                (0.10, -0.18),
                (0.24, 0.0),
                (0.50, 0.0),
                (0.62, -0.16),
                (0.62, -0.46),
                (0.38, -0.46),
            ]);
        }
        'H' => {
            advance = 0.68;
            strokes.push(vec![(0.10, -1.0), (0.10, 0.0)]);
            strokes.push(vec![(0.58, -1.0), (0.58, 0.0)]);
            strokes.push(vec![(0.10, -0.50), (0.58, -0.50)]);
            if serifs {
                for x in [0.10, 0.58] {
                    strokes.push(vec![(x - 0.08, -1.0), (x + 0.08, -1.0)]);
                    strokes.push(vec![(x - 0.08, 0.0), (x + 0.08, 0.0)]);
                }
            }
        }
        'I' => {
            advance = 0.34;
            strokes.push(vec![(0.17, -1.0), (0.17, 0.0)]);
            if serifs {
                strokes.push(vec![(0.04, -1.0), (0.30, -1.0)]);
                strokes.push(vec![(0.04, 0.0), (0.30, 0.0)]);
            }
        }
        'J' => {
            advance = 0.54;
            strokes.push(vec![
                (0.44, -1.0),
                (0.44, -0.18),
                (0.32, 0.0),
                (0.18, 0.0),
                (0.08, -0.16),
            ]);
            if serifs {
                strokes.push(vec![(0.32, -1.0), (0.52, -1.0)]);
            }
        }
        'K' => {
            advance = 0.68;
            strokes.push(vec![(0.10, -1.0), (0.10, 0.0)]);
            strokes.push(vec![(0.58, -1.0), (0.10, -0.46)]);
            strokes.push(vec![(0.24, -0.60), (0.60, 0.0)]);
            if serifs {
                strokes.push(vec![(0.02, -1.0), (0.18, -1.0)]);
                strokes.push(vec![(0.02, 0.0), (0.18, 0.0)]);
            }
        }
        'L' => {
            advance = 0.58;
            strokes.push(vec![(0.10, -1.0), (0.10, 0.0), (0.52, 0.0)]);
            if serifs {
                strokes.push(vec![(0.02, -1.0), (0.18, -1.0)]);
            }
        }
        'M' => {
            advance = 0.84;
            strokes.push(vec![
                (0.10, 0.0),
                (0.10, -1.0),
                (0.42, -0.36),
                (0.74, -1.0),
                (0.74, 0.0),
            ]);
            if serifs {
                strokes.push(vec![(0.02, 0.0), (0.18, 0.0)]);
                strokes.push(vec![(0.66, 0.0), (0.82, 0.0)]);
            }
        }
        'N' => {
            advance = 0.70;
            strokes.push(vec![
                (0.10, 0.0),
                (0.10, -1.0),
                (0.60, 0.0),
                (0.60, -1.0),
            ]);
            if serifs {
                strokes.push(vec![(0.02, 0.0), (0.18, 0.0)]);
                strokes.push(vec![(0.52, -1.0), (0.68, -1.0)]);
            }
        }
        'O' => {
            advance = 0.74;
            strokes.push(vec![
                (0.24, -1.0),
                (0.50, -1.0),
                (0.64, -0.82),
                (0.64, -0.18),
                (0.50, 0.0),
                (0.24, 0.0),
                (0.10, -0.18),
                (0.10, -0.82),
                (0.24, -1.0),
            ]);
        }
        'P' => {
            advance = 0.66;
            strokes.push(vec![(0.10, 0.0), (0.10, -1.0)]);
            strokes.push(vec![
                (0.10, -1.0),
                (0.46, -1.0),
                (0.58, -0.86),
                (0.58, -0.58),
                (0.46, -0.44),
                (0.10, -0.44),
            ]);
            if serifs {
                strokes.push(vec![(0.02, 0.0), (0.20, 0.0)]);
            }
        }
        'Q' => {
            advance = 0.74;
            strokes.push(vec![
                (0.24, -1.0),
                (0.50, -1.0),
                (0.64, -0.82),
                (0.64, -0.18),
                (0.50, 0.0),
                (0.24, 0.0),
                (0.10, -0.18),
                (0.10, -0.82),
                (0.24, -1.0),
            ]);
            strokes.push(vec![(0.40, -0.26), (0.68, 0.12)]);
        }
        'R' => {
            advance = 0.68;
            strokes.push(vec![(0.10, 0.0), (0.10, -1.0)]);
            strokes.push(vec![
                (0.10, -1.0),
                (0.46, -1.0),
                (0.58, -0.86),
                (0.58, -0.60),
                (0.46, -0.46),
                (0.10, -0.46),
            ]);
            strokes.push(vec![(0.32, -0.46), (0.60, 0.0)]);
            if serifs {
                strokes.push(vec![(0.02, 0.0), (0.20, 0.0)]);
            }
        }
        'S' => {
            advance = 0.66;
            strokes.push(vec![
                (0.56, -0.84),
                (0.44, -1.0),
                (0.22, -1.0),
                (0.10, -0.84),
                (0.10, -0.66),
                (0.22, -0.52),
                (0.44, -0.48),
                (0.58, -0.34),
                (0.58, -0.14),
                (0.44, 0.0),
                (0.20, 0.0),
                (0.08, -0.16),
            ]);
        }
        'T' => {
            advance = 0.66;
            strokes.push(vec![(0.04, -1.0), (0.62, -1.0)]);
            strokes.push(vec![(0.33, -1.0), (0.33, 0.0)]);
            if serifs {
                strokes.push(vec![(0.22, 0.0), (0.44, 0.0)]);
            }
        }
        'U' => {
            advance = 0.68;
            strokes.push(vec![
                (0.10, -1.0),
                (0.10, -0.18),
                (0.24, 0.0),
                (0.44, 0.0),
                (0.58, -0.18),
                (0.58, -1.0),
            ]);
        }
        'V' => {
            advance = 0.70;
            strokes.push(vec![(0.06, -1.0), (0.35, 0.0), (0.64, -1.0)]);
        }
        'W' => {
            advance = 0.88;
            strokes.push(vec![
                (0.06, -1.0),
                (0.24, 0.0),
                (0.44, -0.64),
                (0.64, 0.0),
                (0.82, -1.0),
            ]);
        }
        'X' => {
            advance = 0.66;
            strokes.push(vec![(0.08, -1.0), (0.58, 0.0)]);
            strokes.push(vec![(0.58, -1.0), (0.08, 0.0)]);
        }
        'Y' => {
            advance = 0.66;
            strokes.push(vec![(0.06, -1.0), (0.33, -0.50), (0.60, -1.0)]);
            strokes.push(vec![(0.33, -0.50), (0.33, 0.0)]);
            if serifs {
                strokes.push(vec![(0.22, 0.0), (0.44, 0.0)]);
            }
        }
        'Z' => {
            advance = 0.64;
            strokes.push(vec![
                (0.08, -1.0),
                (0.56, -1.0),
                (0.08, 0.0),
                (0.56, 0.0),
            ]);
        }
        // Lowercase letters (x-height at y = -0.68)
        'a' => {
            advance = 0.60;
            strokes.push(vec![
                (0.12, -0.56),
                (0.24, -0.68),
                (0.40, -0.68),
                (0.50, -0.54),
                (0.50, 0.0),
            ]);
            strokes.push(vec![
                (0.50, -0.36),
                (0.22, -0.36),
                (0.08, -0.24),
                (0.08, -0.10),
                (0.20, 0.0),
                (0.38, 0.0),
                (0.50, -0.12),
            ]);
        }
        'b' => {
            advance = 0.60;
            strokes.push(vec![(0.10, -1.0), (0.10, 0.0)]);
            strokes.push(vec![
                (0.10, -0.56),
                (0.24, -0.68),
                (0.40, -0.68),
                (0.52, -0.52),
                (0.52, -0.16),
                (0.40, 0.0),
                (0.24, 0.0),
                (0.10, -0.12),
            ]);
        }
        'c' => {
            advance = 0.54;
            strokes.push(vec![
                (0.48, -0.54),
                (0.36, -0.68),
                (0.20, -0.68),
                (0.08, -0.52),
                (0.08, -0.16),
                (0.20, 0.0),
                (0.36, 0.0),
                (0.48, -0.14),
            ]);
        }
        'd' => {
            advance = 0.60;
            strokes.push(vec![(0.50, -1.0), (0.50, 0.0)]);
            strokes.push(vec![
                (0.50, -0.56),
                (0.36, -0.68),
                (0.20, -0.68),
                (0.08, -0.52),
                (0.08, -0.16),
                (0.20, 0.0),
                (0.36, 0.0),
                (0.50, -0.12),
            ]);
        }
        'e' => {
            advance = 0.58;
            strokes.push(vec![
                (0.08, -0.36),
                (0.50, -0.36),
                (0.50, -0.52),
                (0.38, -0.68),
                (0.20, -0.68),
                (0.08, -0.52),
                (0.08, -0.16),
                (0.20, 0.0),
                (0.38, 0.0),
                (0.48, -0.12),
            ]);
        }
        'f' => {
            advance = 0.42;
            strokes.push(vec![
                (0.36, -0.94),
                (0.26, -1.0),
                (0.18, -0.92),
                (0.18, 0.0),
            ]);
            strokes.push(vec![(0.04, -0.64), (0.34, -0.64)]);
        }
        'g' => {
            advance = 0.60;
            strokes.push(vec![
                (0.50, -0.68),
                (0.50, 0.10),
                (0.38, 0.24),
                (0.20, 0.24),
                (0.10, 0.14),
            ]);
            strokes.push(vec![
                (0.50, -0.56),
                (0.36, -0.68),
                (0.20, -0.68),
                (0.08, -0.52),
                (0.08, -0.16),
                (0.20, 0.0),
                (0.36, 0.0),
                (0.50, -0.12),
            ]);
        }
        'h' => {
            advance = 0.58;
            strokes.push(vec![(0.10, -1.0), (0.10, 0.0)]);
            strokes.push(vec![
                (0.10, -0.52),
                (0.24, -0.68),
                (0.38, -0.68),
                (0.48, -0.52),
                (0.48, 0.0),
            ]);
        }
        'i' => {
            advance = 0.28;
            strokes.push(vec![(0.14, -0.68), (0.14, 0.0)]);
            strokes.push(vec![(0.14, -0.96), (0.14, -0.84)]);
        }
        'j' => {
            advance = 0.34;
            strokes.push(vec![(0.22, -0.68), (0.22, 0.10), (0.12, 0.24), (0.04, 0.20)]);
            strokes.push(vec![(0.22, -0.96), (0.22, -0.84)]);
        }
        'k' => {
            advance = 0.56;
            strokes.push(vec![(0.10, -1.0), (0.10, 0.0)]);
            strokes.push(vec![(0.46, -0.66), (0.10, -0.32)]);
            strokes.push(vec![(0.22, -0.44), (0.48, 0.0)]);
        }
        'l' => {
            advance = 0.28;
            strokes.push(vec![(0.14, -1.0), (0.14, 0.0)]);
            if serifs {
                strokes.push(vec![(0.06, 0.0), (0.22, 0.0)]);
            }
        }
        'm' => {
            advance = 0.80;
            strokes.push(vec![(0.08, -0.68), (0.08, 0.0)]);
            strokes.push(vec![
                (0.08, -0.54),
                (0.20, -0.68),
                (0.32, -0.68),
                (0.40, -0.54),
                (0.40, 0.0),
            ]);
            strokes.push(vec![
                (0.40, -0.54),
                (0.52, -0.68),
                (0.64, -0.68),
                (0.72, -0.54),
                (0.72, 0.0),
            ]);
        }
        'n' => {
            advance = 0.58;
            strokes.push(vec![(0.10, -0.68), (0.10, 0.0)]);
            strokes.push(vec![
                (0.10, -0.52),
                (0.24, -0.68),
                (0.38, -0.68),
                (0.48, -0.52),
                (0.48, 0.0),
            ]);
        }
        'o' => {
            advance = 0.60;
            strokes.push(vec![
                (0.22, -0.68),
                (0.38, -0.68),
                (0.52, -0.52),
                (0.52, -0.16),
                (0.38, 0.0),
                (0.22, 0.0),
                (0.08, -0.16),
                (0.08, -0.52),
                (0.22, -0.68),
            ]);
        }
        'p' => {
            advance = 0.60;
            strokes.push(vec![(0.10, -0.68), (0.10, 0.24)]);
            strokes.push(vec![
                (0.10, -0.56),
                (0.24, -0.68),
                (0.40, -0.68),
                (0.52, -0.52),
                (0.52, -0.16),
                (0.40, 0.0),
                (0.24, 0.0),
                (0.10, -0.12),
            ]);
        }
        'q' => {
            advance = 0.60;
            strokes.push(vec![(0.50, -0.68), (0.50, 0.24)]);
            strokes.push(vec![
                (0.50, -0.56),
                (0.36, -0.68),
                (0.20, -0.68),
                (0.08, -0.52),
                (0.08, -0.16),
                (0.20, 0.0),
                (0.36, 0.0),
                (0.50, -0.12),
            ]);
        }
        'r' => {
            advance = 0.42;
            strokes.push(vec![(0.10, -0.68), (0.10, 0.0)]);
            strokes.push(vec![(0.10, -0.50), (0.24, -0.68), (0.38, -0.64)]);
        }
        's' => {
            advance = 0.54;
            strokes.push(vec![
                (0.46, -0.56),
                (0.36, -0.68),
                (0.18, -0.68),
                (0.08, -0.56),
                (0.10, -0.42),
                (0.42, -0.28),
                (0.46, -0.14),
                (0.36, 0.0),
                (0.18, 0.0),
                (0.08, -0.12),
            ]);
        }
        't' => {
            advance = 0.40;
            strokes.push(vec![(0.18, -0.94), (0.18, -0.12), (0.28, 0.0), (0.36, 0.0)]);
            strokes.push(vec![(0.04, -0.64), (0.34, -0.64)]);
        }
        'u' => {
            advance = 0.58;
            strokes.push(vec![
                (0.10, -0.68),
                (0.10, -0.16),
                (0.22, 0.0),
                (0.36, 0.0),
                (0.48, -0.16),
            ]);
            strokes.push(vec![(0.48, -0.68), (0.48, 0.0)]);
        }
        'v' => {
            advance = 0.56;
            strokes.push(vec![(0.06, -0.68), (0.28, 0.0), (0.50, -0.68)]);
        }
        'w' => {
            advance = 0.74;
            strokes.push(vec![
                (0.06, -0.68),
                (0.20, 0.0),
                (0.37, -0.42),
                (0.54, 0.0),
                (0.68, -0.68),
            ]);
        }
        'x' => {
            advance = 0.54;
            strokes.push(vec![(0.08, -0.68), (0.46, 0.0)]);
            strokes.push(vec![(0.46, -0.68), (0.08, 0.0)]);
        }
        'y' => {
            advance = 0.56;
            strokes.push(vec![(0.06, -0.68), (0.28, -0.04)]);
            strokes.push(vec![(0.50, -0.68), (0.18, 0.24), (0.06, 0.24)]);
        }
        'z' => {
            advance = 0.54;
            strokes.push(vec![
                (0.08, -0.68),
                (0.46, -0.68),
                (0.08, 0.0),
                (0.46, 0.0),
            ]);
        }
        // Digits 0-9
        '0' => {
            advance = 0.64;
            strokes.push(vec![
                (0.22, -1.0),
                (0.42, -1.0),
                (0.54, -0.82),
                (0.54, -0.18),
                (0.42, 0.0),
                (0.22, 0.0),
                (0.10, -0.18),
                (0.10, -0.82),
                (0.22, -1.0),
            ]);
        }
        '1' => {
            advance = 0.44;
            strokes.push(vec![(0.10, -0.80), (0.26, -1.0), (0.26, 0.0)]);
            strokes.push(vec![(0.10, 0.0), (0.40, 0.0)]);
        }
        '2' => {
            advance = 0.62;
            strokes.push(vec![
                (0.10, -0.80),
                (0.22, -1.0),
                (0.42, -1.0),
                (0.54, -0.84),
                (0.54, -0.62),
                (0.08, 0.0),
                (0.56, 0.0),
            ]);
        }
        '3' => {
            advance = 0.62;
            strokes.push(vec![
                (0.10, -0.84),
                (0.22, -1.0),
                (0.42, -1.0),
                (0.54, -0.84),
                (0.54, -0.64),
                (0.40, -0.52),
                (0.26, -0.52),
            ]);
            strokes.push(vec![
                (0.40, -0.52),
                (0.56, -0.38),
                (0.56, -0.16),
                (0.42, 0.0),
                (0.22, 0.0),
                (0.08, -0.16),
            ]);
        }
        '4' => {
            advance = 0.64;
            strokes.push(vec![(0.44, 0.0), (0.44, -1.0), (0.06, -0.34), (0.58, -0.34)]);
        }
        '5' => {
            advance = 0.62;
            strokes.push(vec![
                (0.52, -1.0),
                (0.12, -1.0),
                (0.10, -0.54),
                (0.42, -0.54),
                (0.54, -0.40),
                (0.54, -0.16),
                (0.42, 0.0),
                (0.20, 0.0),
                (0.08, -0.14),
            ]);
        }
        '6' => {
            advance = 0.64;
            strokes.push(vec![
                (0.50, -0.88),
                (0.38, -1.0),
                (0.22, -1.0),
                (0.10, -0.80),
                (0.10, -0.18),
                (0.22, 0.0),
                (0.42, 0.0),
                (0.54, -0.16),
                (0.54, -0.38),
                (0.42, -0.52),
                (0.20, -0.52),
                (0.10, -0.38),
            ]);
        }
        '7' => {
            advance = 0.60;
            strokes.push(vec![(0.08, -1.0), (0.54, -1.0), (0.22, 0.0)]);
        }
        '8' => {
            advance = 0.64;
            strokes.push(vec![
                (0.22, -0.52),
                (0.42, -0.52),
                (0.52, -0.66),
                (0.52, -0.86),
                (0.40, -1.0),
                (0.24, -1.0),
                (0.12, -0.86),
                (0.12, -0.66),
                (0.22, -0.52),
                (0.10, -0.36),
                (0.10, -0.16),
                (0.22, 0.0),
                (0.42, 0.0),
                (0.54, -0.16),
                (0.54, -0.36),
                (0.42, -0.52),
            ]);
        }
        '9' => {
            advance = 0.64;
            strokes.push(vec![
                (0.14, -0.12),
                (0.26, 0.0),
                (0.42, 0.0),
                (0.54, -0.20),
                (0.54, -0.82),
                (0.42, -1.0),
                (0.22, -1.0),
                (0.10, -0.84),
                (0.10, -0.62),
                (0.22, -0.48),
                (0.44, -0.48),
                (0.54, -0.62),
            ]);
        }
        // Spanish accented & special glyphs
        'Á' | 'É' | 'Í' | 'Ó' | 'Ú' => {
            let base = match ch {
                'Á' => 'A',
                'É' => 'E',
                'Í' => 'I',
                'Ó' => 'O',
                _ => 'U',
            };
            let mut g = glyph_spec(base, serifs);
            let cx = g.advance * 0.5;
            g.strokes.push(vec![(cx - 0.06, -1.14), (cx + 0.12, -1.30)]);
            return g;
        }
        'Ü' => {
            let mut g = glyph_spec('U', serifs);
            let cx = g.advance * 0.5;
            g.strokes.push(vec![(cx - 0.14, -1.18), (cx - 0.14, -1.28)]);
            g.strokes.push(vec![(cx + 0.14, -1.18), (cx + 0.14, -1.28)]);
            return g;
        }
        'Ñ' => {
            let mut g = glyph_spec('N', serifs);
            g.strokes.push(vec![
                (0.14, -1.18),
                (0.26, -1.26),
                (0.44, -1.14),
                (0.56, -1.22),
            ]);
            return g;
        }
        'á' | 'é' | 'í' | 'ó' | 'ú' => {
            let base = match ch {
                'á' => 'a',
                'é' => 'e',
                'í' => 'i',
                'ó' => 'o',
                _ => 'u',
            };
            let mut g = glyph_spec(base, serifs);
            if ch == 'í' {
                g.strokes.truncate(1);
            }
            let cx = g.advance * 0.5;
            g.strokes.push(vec![(cx - 0.06, -0.84), (cx + 0.10, -1.0)]);
            return g;
        }
        'ü' => {
            let mut g = glyph_spec('u', serifs);
            let cx = g.advance * 0.5;
            g.strokes.push(vec![(cx - 0.12, -0.86), (cx - 0.12, -0.96)]);
            g.strokes.push(vec![(cx + 0.12, -0.86), (cx + 0.12, -0.96)]);
            return g;
        }
        'ñ' => {
            let mut g = glyph_spec('n', serifs);
            g.strokes.push(vec![
                (0.12, -0.88),
                (0.22, -0.96),
                (0.36, -0.84),
                (0.46, -0.92),
            ]);
            return g;
        }
        '¡' => {
            advance = 0.28;
            strokes.push(vec![(0.14, -0.96), (0.14, -0.84)]);
            strokes.push(vec![(0.14, -0.66), (0.14, 0.18)]);
        }
        '¿' => {
            advance = 0.56;
            strokes.push(vec![(0.28, -0.96), (0.28, -0.84)]);
            strokes.push(vec![
                (0.28, -0.66),
                (0.28, -0.44),
                (0.12, -0.28),
                (0.12, -0.06),
                (0.24, 0.08),
                (0.40, 0.08),
                (0.50, -0.04),
            ]);
        }
        // Common punctuation
        '.' => {
            advance = 0.24;
            strokes.push(vec![(0.12, -0.10), (0.12, 0.0)]);
        }
        ',' => {
            advance = 0.26;
            strokes.push(vec![(0.14, -0.10), (0.08, 0.14)]);
        }
        '!' => {
            advance = 0.28;
            strokes.push(vec![(0.14, -1.0), (0.14, -0.28)]);
            strokes.push(vec![(0.14, -0.10), (0.14, 0.0)]);
        }
        '?' => {
            advance = 0.58;
            strokes.push(vec![
                (0.10, -0.84),
                (0.22, -1.0),
                (0.40, -1.0),
                (0.50, -0.84),
                (0.50, -0.66),
                (0.30, -0.48),
                (0.30, -0.28),
            ]);
            strokes.push(vec![(0.30, -0.10), (0.30, 0.0)]);
        }
        '-' => {
            advance = 0.44;
            strokes.push(vec![(0.08, -0.42), (0.36, -0.42)]);
        }
        '_' => {
            advance = 0.54;
            strokes.push(vec![(0.04, 0.04), (0.50, 0.04)]);
        }
        '\'' => {
            advance = 0.22;
            strokes.push(vec![(0.11, -1.0), (0.11, -0.74)]);
        }
        '"' => {
            advance = 0.36;
            strokes.push(vec![(0.10, -1.0), (0.10, -0.74)]);
            strokes.push(vec![(0.26, -1.0), (0.26, -0.74)]);
        }
        ':' => {
            advance = 0.24;
            strokes.push(vec![(0.12, -0.62), (0.12, -0.52)]);
            strokes.push(vec![(0.12, -0.10), (0.12, 0.0)]);
        }
        ';' => {
            advance = 0.26;
            strokes.push(vec![(0.14, -0.62), (0.14, -0.52)]);
            strokes.push(vec![(0.14, -0.10), (0.08, 0.14)]);
        }
        '/' => {
            advance = 0.44;
            strokes.push(vec![(0.06, 0.04), (0.38, -1.02)]);
        }
        '(' => {
            advance = 0.34;
            strokes.push(vec![
                (0.26, -1.04),
                (0.12, -0.76),
                (0.12, -0.24),
                (0.26, 0.04),
            ]);
        }
        ')' => {
            advance = 0.34;
            strokes.push(vec![
                (0.08, -1.04),
                (0.22, -0.76),
                (0.22, -0.24),
                (0.08, 0.04),
            ]);
        }
        '+' => {
            advance = 0.56;
            strokes.push(vec![(0.08, -0.44), (0.48, -0.44)]);
            strokes.push(vec![(0.28, -0.72), (0.28, -0.16)]);
        }
        '&' => {
            advance = 0.68;
            strokes.push(vec![
                (0.60, 0.0),
                (0.14, -0.66),
                (0.14, -0.88),
                (0.28, -1.0),
                (0.44, -1.0),
                (0.52, -0.84),
                (0.44, -0.66),
                (0.10, -0.34),
                (0.10, -0.14),
                (0.24, 0.0),
                (0.42, 0.0),
                (0.60, -0.30),
            ]);
        }
        '#' => {
            advance = 0.64;
            strokes.push(vec![(0.22, -0.96), (0.14, -0.04)]);
            strokes.push(vec![(0.50, -0.96), (0.42, -0.04)]);
            strokes.push(vec![(0.06, -0.66), (0.58, -0.66)]);
            strokes.push(vec![(0.04, -0.34), (0.56, -0.34)]);
        }
        '@' => {
            advance = 0.78;
            strokes.push(vec![
                (0.50, -0.30),
                (0.38, -0.24),
                (0.26, -0.30),
                (0.26, -0.58),
                (0.38, -0.66),
                (0.50, -0.58),
                (0.50, -0.26),
                (0.62, -0.26),
                (0.68, -0.44),
                (0.68, -0.78),
                (0.52, -0.96),
                (0.24, -0.96),
                (0.08, -0.76),
                (0.08, -0.20),
                (0.24, 0.0),
                (0.56, 0.0),
            ]);
        }
        '*' => {
            advance = 0.50;
            strokes.push(vec![(0.25, -0.96), (0.25, -0.44)]);
            strokes.push(vec![(0.06, -0.82), (0.44, -0.58)]);
            strokes.push(vec![(0.44, -0.82), (0.06, -0.58)]);
        }
        _ => {
            // Unknown glyph: compact placeholder box matching em bounds.
            advance = 0.54;
            strokes.push(vec![
                (0.08, -0.92),
                (0.46, -0.92),
                (0.46, -0.04),
                (0.08, -0.04),
                (0.08, -0.92),
            ]);
        }
    }

    GlyphSpec { advance, strokes }
}

/// Expands a single open/closed polyline stroke into a clean closed polygon
/// ribbon of thickness `2 * half_w` with miter-clamped corners and flat/beveled caps.
fn expand_stroke_to_polygon(pts: &[Point2D], half_w: f64) -> Option<Polygon2D> {
    let hw = half_w.max(0.15);
    if pts.is_empty() {
        return None;
    }

    // Remove consecutive duplicate points except check degenerate dot case.
    let mut clean: Vec<Point2D> = Vec::with_capacity(pts.len());
    for &p in pts {
        if let Some(last) = clean.last() {
            if last.dist_sq(p) < 1e-8 {
                continue;
            }
        }
        clean.push(p);
    }

    if clean.len() == 1 {
        let p = clean[0];
        let mut ring = Vec::with_capacity(8);
        for i in 0..8 {
            let a = (i as f64) * (2.0 * PI / 8.0);
            ring.push(Point2D::new(p.x + hw * a.cos(), p.y + hw * a.sin()));
        }
        let ccw = ensure_ccw(&ring);
        let area = signed_area(&ccw).abs();
        return Some(Polygon2D {
            outer: ccw,
            holes: Vec::new(),
            area_mm2: area,
        });
    }

    let closed = clean.len() >= 3 && clean[0].dist_sq(*clean.last().unwrap()) < 1e-4;
    if closed {
        clean.pop();
    }
    if clean.len() < 2 {
        return None;
    }

    // For closed stroke loops, union each segment capsule so inner counters stay exact.
    if closed {
        let mut seg_polys = Vec::with_capacity(clean.len());
        for i in 0..clean.len() {
            let a = clean[i];
            let b = clean[(i + 1) % clean.len()];
            if let Some(sp) = capsule_segment_polygon(a, b, hw) {
                seg_polys.push(sp);
            }
        }
        if seg_polys.is_empty() {
            return None;
        }
        let mut acc = vec![seg_polys.remove(0)];
        for sp in seg_polys {
            let next = boolean_polygon_sets(&acc, &[sp], BooleanOpKind::Union);
            if !next.is_empty() {
                acc = next;
            }
        }
        return acc.into_iter().next();
    }

    // Open polyline: build miter-clamped left/right rails with rounded-bevel caps.
    let n = clean.len();
    let mut left: Vec<Point2D> = Vec::with_capacity(n + 2);
    let mut right: Vec<Point2D> = Vec::with_capacity(n + 2);

    let seg_normal = |a: Point2D, b: Point2D| -> (f64, f64) {
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let len = (dx * dx + dy * dy).sqrt().max(1e-9);
        (-dy / len, dx / len)
    };

    for i in 0..n {
        let p = clean[i];
        if i == 0 {
            let (nx, ny) = seg_normal(clean[0], clean[1]);
            let (tx, ty) = (ny, -nx); // unit tangent along clean[0] -> clean[1]
            let start = Point2D::new(p.x - tx * hw * 0.15, p.y - ty * hw * 0.15);
            left.push(Point2D::new(start.x + nx * hw, start.y + ny * hw));
            right.push(Point2D::new(start.x - nx * hw, start.y - ny * hw));
        } else if i + 1 == n {
            let (nx, ny) = seg_normal(clean[n - 2], clean[n - 1]);
            let (tx, ty) = (ny, -nx);
            let end = Point2D::new(p.x + tx * hw * 0.15, p.y + ty * hw * 0.15);
            left.push(Point2D::new(end.x + nx * hw, end.y + ny * hw));
            right.push(Point2D::new(end.x - nx * hw, end.y - ny * hw));
        } else {
            let (n1x, n1y) = seg_normal(clean[i - 1], p);
            let (n2x, n2y) = seg_normal(p, clean[i + 1]);
            let bx = n1x + n2x;
            let by = n1y + n2y;
            let blen = (bx * bx + by * by).sqrt();
            if blen < 1e-4 {
                left.push(Point2D::new(p.x + n1x * hw, p.y + n1y * hw));
                left.push(Point2D::new(p.x + n2x * hw, p.y + n2y * hw));
                right.push(Point2D::new(p.x - n1x * hw, p.y - n1y * hw));
                right.push(Point2D::new(p.x - n2x * hw, p.y - n2y * hw));
            } else {
                let ux = bx / blen;
                let uy = by / blen;
                let dot = (ux * n1x + uy * n1y).abs();
                if dot < 0.45 {
                    // Sharp corner: emit beveled pair to prevent miter spikes.
                    left.push(Point2D::new(p.x + n1x * hw, p.y + n1y * hw));
                    left.push(Point2D::new(p.x + n2x * hw, p.y + n2y * hw));
                    right.push(Point2D::new(p.x - n1x * hw, p.y - n1y * hw));
                    right.push(Point2D::new(p.x - n2x * hw, p.y - n2y * hw));
                } else {
                    let scale = (1.0 / dot).min(1.8);
                    left.push(Point2D::new(p.x + ux * hw * scale, p.y + uy * hw * scale));
                    right.push(Point2D::new(p.x - ux * hw * scale, p.y - uy * hw * scale));
                }
            }
        }
    }

    let mut ring = left;
    for p in right.into_iter().rev() {
        ring.push(p);
    }
    let ccw = ensure_ccw(&ring);
    if ccw.len() < 3 {
        return None;
    }
    let area = signed_area(&ccw).abs();
    if area < 1e-4 {
        return None;
    }
    Some(Polygon2D {
        outer: ccw,
        holes: Vec::new(),
        area_mm2: area,
    })
}

fn capsule_segment_polygon(a: Point2D, b: Point2D, hw: f64) -> Option<Polygon2D> {
    let dx = b.x - a.x;
    let dy = b.y - a.y;
    let len = (dx * dx + dy * dy).sqrt();
    if len < 1e-6 {
        return None;
    }
    let ux = dx / len;
    let uy = dy / len;
    let nx = -uy;
    let ny = ux;
    // Slight chamfered cap extends past segment end so adjacent segments overlap cleanly.
    let ext = hw * 0.65;
    let ring = vec![
        Point2D::new(a.x - ux * ext + nx * hw * 0.55, a.y - uy * ext + ny * hw * 0.55),
        Point2D::new(a.x + nx * hw, a.y + ny * hw),
        Point2D::new(b.x + nx * hw, b.y + ny * hw),
        Point2D::new(b.x + ux * ext + nx * hw * 0.55, b.y + uy * ext + ny * hw * 0.55),
        Point2D::new(b.x + ux * ext - nx * hw * 0.55, b.y + uy * ext - ny * hw * 0.55),
        Point2D::new(b.x - nx * hw, b.y - ny * hw),
        Point2D::new(a.x - nx * hw, a.y - ny * hw),
        Point2D::new(a.x - ux * ext - nx * hw * 0.55, a.y - uy * ext - ny * hw * 0.55),
    ];
    let ccw = ensure_ccw(&ring);
    let area = signed_area(&ccw).abs();
    if area < 1e-4 {
        return None;
    }
    Some(Polygon2D {
        outer: ccw,
        holes: Vec::new(),
        area_mm2: area,
    })
}

/// Subdivides long edges of a closed ring so circular arc warping bends smoothly.
fn subdivide_ring_for_arc(ring: &[Point2D], max_seg_mm: f64) -> Vec<Point2D> {
    if ring.len() < 3 || max_seg_mm <= 0.05 {
        return ring.to_vec();
    }
    let mut out = Vec::with_capacity(ring.len() * 2);
    let n = ring.len();
    for i in 0..n {
        let a = ring[i];
        let b = ring[(i + 1) % n];
        out.push(a);
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let d = (dx * dx + dy * dy).sqrt();
        if d > max_seg_mm {
            let steps = (d / max_seg_mm).ceil().min(24.0) as usize;
            for s in 1..steps {
                let t = (s as f64) / (steps as f64);
                out.push(Point2D::new(a.x + dx * t, a.y + dy * t));
            }
        }
    }
    dedup_ring(&out)
}

fn warp_point_arc(
    p: Point2D,
    origin_x: f64,
    origin_y: f64,
    arc_angle_deg: f64,
    arc_radius_mm: f64,
    font_size_mm: f64,
) -> Point2D {
    let kappa = (arc_angle_deg / 90.0) / arc_radius_mm.clamp(10.0, 200.0);
    if kappa.abs() < 1e-6 {
        return Point2D::new(origin_x + p.x, origin_y + p.y);
    }
    let r_curv = (1.0 / kappa.abs()).max(font_size_mm * 1.15).max(8.0);
    let theta = (p.x / r_curv).clamp(-PI * 0.98, PI * 0.98);
    if arc_angle_deg > 0.0 {
        // Positive angle: rainbow / arch up in Y-down coordinates.
        let r = (r_curv - p.y).max(1.0);
        Point2D::new(
            origin_x + r * theta.sin(),
            origin_y + r_curv - r * theta.cos(),
        )
    } else {
        // Negative angle: smile / arch down in Y-down coordinates.
        let r = (r_curv + p.y).max(1.0);
        Point2D::new(
            origin_x + r * theta.sin(),
            origin_y - r_curv + r * theta.cos(),
        )
    }
}

fn warp_polygon_arc(
    poly: Polygon2D,
    origin_x: f64,
    origin_y: f64,
    arc_angle_deg: f64,
    arc_radius_mm: f64,
    font_size_mm: f64,
) -> Option<Polygon2D> {
    let use_arc = arc_angle_deg.abs() >= 0.5;
    let max_seg = (font_size_mm * 0.08).max(0.45);

    let outer_src = if use_arc {
        subdivide_ring_for_arc(&poly.outer, max_seg)
    } else {
        poly.outer
    };
    let outer_mapped: Vec<Point2D> = outer_src
        .into_iter()
        .map(|p| {
            if use_arc {
                warp_point_arc(p, origin_x, origin_y, arc_angle_deg, arc_radius_mm, font_size_mm)
            } else {
                Point2D::new(origin_x + p.x, origin_y + p.y)
            }
        })
        .collect();
    let outer = ensure_ccw(&outer_mapped);
    if outer.len() < 3 {
        return None;
    }
    let outer_area = signed_area(&outer).abs();
    if outer_area < 1e-4 {
        return None;
    }

    let mut holes = Vec::with_capacity(poly.holes.len());
    let mut holes_area = 0.0;
    for h in poly.holes {
        let h_src = if use_arc {
            subdivide_ring_for_arc(&h.points, max_seg)
        } else {
            h.points
        };
        let h_mapped: Vec<Point2D> = h_src
            .into_iter()
            .map(|p| {
                if use_arc {
                    warp_point_arc(p, origin_x, origin_y, arc_angle_deg, arc_radius_mm, font_size_mm)
                } else {
                    Point2D::new(origin_x + p.x, origin_y + p.y)
                }
            })
            .collect();
        let hw = ensure_cw(&h_mapped);
        if hw.len() >= 3 {
            let ha = signed_area(&hw).abs();
            if ha > 1e-4 {
                holes_area += ha;
                holes.push(Ring2D { points: hw });
            }
        }
    }

    Some(Polygon2D {
        outer,
        holes,
        area_mm2: (outer_area - holes_area).max(0.0),
    })
}

/// Generates clean closed vector polygons (with preserved interior counter holes)
/// for straight or curved-arc embroidery lettering.
#[allow(clippy::too_many_arguments)]
pub fn generate_text_polygons(
    text: &str,
    font_style: TextFontStyle,
    font_size_mm: f64,
    letter_spacing_mm: f64,
    alignment: TextAlignment,
    arc_angle_deg: f64,
    arc_radius_mm: f64,
    origin_x: f64,
    origin_y: f64,
) -> Result<Vec<Polygon2D>> {
    if text.trim().is_empty() {
        bail!("Text must not be empty");
    }

    let size = font_size_mm.clamp(4.0, 80.0);
    let spacing = letter_spacing_mm.clamp(-2.0, 15.0);
    let arc_angle = arc_angle_deg.clamp(-180.0, 180.0);
    let arc_radius = arc_radius_mm.clamp(10.0, 200.0);
    let half_w = (size * font_style.stroke_ratio() * 0.5).max(0.25);
    let serifs = font_style.has_serifs();
    let line_height = size * 1.35;

    let lines: Vec<&str> = text.split('\n').collect();
    let mut out_polys: Vec<Polygon2D> = Vec::new();

    for (line_idx, line) in lines.iter().enumerate() {
        let chars: Vec<char> = line.chars().collect();
        if chars.is_empty() {
            continue;
        }
        let specs: Vec<GlyphSpec> = chars.iter().map(|&c| glyph_spec(c, serifs)).collect();
        let line_width: f64 = specs
            .iter()
            .enumerate()
            .map(|(i, g)| g.advance * size + if i + 1 < specs.len() { spacing } else { 0.0 })
            .sum();

        let mut cursor_x = match alignment {
            TextAlignment::Left => 0.0,
            TextAlignment::Center => -line_width * 0.5,
            TextAlignment::Right => -line_width,
        };
        let baseline_y = (line_idx as f64) * line_height;

        for spec in specs {
            if !spec.strokes.is_empty() {
                let mut glyph_union: Vec<Polygon2D> = Vec::new();
                for stroke in &spec.strokes {
                    let pts: Vec<Point2D> = stroke
                        .iter()
                        .map(|&(gx, gy)| {
                            Point2D::new(cursor_x + gx * size, baseline_y + gy * size)
                        })
                        .collect();
                    if let Some(poly) = expand_stroke_to_polygon(&pts, half_w) {
                        if glyph_union.is_empty() {
                            glyph_union.push(poly);
                        } else {
                            let merged =
                                boolean_polygon_sets(&glyph_union, &[poly], BooleanOpKind::Union);
                            if !merged.is_empty() {
                                glyph_union = merged;
                            }
                        }
                    }
                }
                for poly in glyph_union {
                    if let Some(warped) =
                        warp_polygon_arc(poly, origin_x, origin_y, arc_angle, arc_radius, size)
                    {
                        out_polys.push(warped);
                    }
                }
            }
            cursor_x += spec.advance * size + spacing;
        }
    }

    if out_polys.is_empty() {
        bail!("Text produced no drawable glyph polygons");
    }

    Ok(out_polys)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::element::{MachineConfig, StitchParams, StitchType, StudioObject};
    use crate::routing::autoroute::generate_stitch_plan;

    fn bounds_of(polys: &[Polygon2D]) -> (f64, f64, f64, f64) {
        let mut min_x = f64::INFINITY;
        let mut min_y = f64::INFINITY;
        let mut max_x = f64::NEG_INFINITY;
        let mut max_y = f64::NEG_INFINITY;
        for p in polys {
            for pt in &p.outer {
                assert!(pt.x.is_finite() && pt.y.is_finite());
                min_x = min_x.min(pt.x);
                min_y = min_y.min(pt.y);
                max_x = max_x.max(pt.x);
                max_y = max_y.max(pt.y);
            }
        }
        (min_x, min_y, max_x, max_y)
    }

    #[test]
    fn generates_straight_text_with_spanish_chars() {
        let polys = generate_text_polygons(
            "ÑOÑO ÁÉÍÓÚ abc 123",
            TextFontStyle::BlockSans,
            12.0,
            0.8,
            TextAlignment::Center,
            0.0,
            40.0,
            0.0,
            0.0,
        )
        .expect("should generate Spanish text polygons");
        assert!(polys.len() >= 10);
        let (min_x, min_y, max_x, max_y) = bounds_of(&polys);
        assert!(max_x - min_x > 40.0);
        assert!(max_y - min_y > 10.0);
    }

    #[test]
    fn alignment_shifts_bounds_correctly() {
        let left = generate_text_polygons(
            "HI",
            TextFontStyle::BlockBold,
            10.0,
            0.5,
            TextAlignment::Left,
            0.0,
            40.0,
            0.0,
            0.0,
        )
        .unwrap();
        let center = generate_text_polygons(
            "HI",
            TextFontStyle::BlockBold,
            10.0,
            0.5,
            TextAlignment::Center,
            0.0,
            40.0,
            0.0,
            0.0,
        )
        .unwrap();
        let right = generate_text_polygons(
            "HI",
            TextFontStyle::BlockBold,
            10.0,
            0.5,
            TextAlignment::Right,
            0.0,
            40.0,
            0.0,
            0.0,
        )
        .unwrap();

        let (lx0, _, lx1, _) = bounds_of(&left);
        let (cx0, _, cx1, _) = bounds_of(&center);
        let (rx0, _, rx1, _) = bounds_of(&right);

        assert!(lx0 >= -1.5 && lx1 > 8.0);
        assert!(((cx0 + cx1) * 0.5).abs() < 1.5);
        assert!(rx0 < -8.0 && rx1 <= 1.5);
    }

    #[test]
    fn preserves_counter_holes_in_o_and_a() {
        let o_polys = generate_text_polygons(
            "O",
            TextFontStyle::BlockSans,
            14.0,
            0.0,
            TextAlignment::Center,
            0.0,
            40.0,
            0.0,
            0.0,
        )
        .unwrap();
        assert!(
            o_polys.iter().any(|p| !p.holes.is_empty()),
            "O should preserve its interior counter hole"
        );

        let a_polys = generate_text_polygons(
            "A",
            TextFontStyle::Serif,
            16.0,
            0.0,
            TextAlignment::Center,
            0.0,
            40.0,
            0.0,
            0.0,
        )
        .unwrap();
        assert!(
            a_polys.iter().any(|p| !p.holes.is_empty()),
            "A should preserve its triangular counter hole"
        );
    }

    #[test]
    fn curved_arc_warps_text_smoothly_both_directions() {
        let flat = generate_text_polygons(
            "STUDIO",
            TextFontStyle::BlockSans,
            10.0,
            0.8,
            TextAlignment::Center,
            0.0,
            35.0,
            0.0,
            0.0,
        )
        .unwrap();
        let arch_up = generate_text_polygons(
            "STUDIO",
            TextFontStyle::BlockSans,
            10.0,
            0.8,
            TextAlignment::Center,
            90.0,
            35.0,
            0.0,
            0.0,
        )
        .unwrap();
        let arch_down = generate_text_polygons(
            "STUDIO",
            TextFontStyle::BlockSans,
            10.0,
            0.8,
            TextAlignment::Center,
            -90.0,
            35.0,
            0.0,
            0.0,
        )
        .unwrap();

        let (_, fy0, _, fy1) = bounds_of(&flat);
        let (_, uy0, _, uy1) = bounds_of(&arch_up);
        let (_, dy0, _, dy1) = bounds_of(&arch_down);

        assert!(uy1 - uy0 > fy1 - fy0 + 2.0, "positive arc should curve upward/increase vertical span");
        assert!(dy1 - dy0 > fy1 - fy0 + 2.0, "negative arc should curve downward/increase vertical span");
    }

    #[test]
    fn lettering_polygons_generate_stitches() {
        let polys = generate_text_polygons(
            "OK",
            TextFontStyle::BlockBold,
            12.0,
            1.0,
            TextAlignment::Center,
            25.0,
            40.0,
            0.0,
            0.0,
        )
        .unwrap();

        let obj = StudioObject {
            id: "txt_1".to_string(),
            brother_index: 20,
            brother_name: "Black".to_string(),
            color_r: 0,
            color_g: 0,
            color_b: 0,
            visible: true,
            is_dark_outline: false,
            stitch_type: StitchType::TatamiFill,
            polygons: polys,
            satin_rails: None,
            params: StitchParams::default(),
            has_fill: true,
            stroke_color_index: None,
            stroke_width_mm: 0.0,
        };
        let plan = generate_stitch_plan(&[obj], &MachineConfig::default());
        assert!(plan.total_stitches > 50);
    }
}
