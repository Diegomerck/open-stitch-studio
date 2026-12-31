use kurbo::{BezPath, PathEl};
use serde::{Deserialize, Serialize};

/// 2D point in millimeter space (or pixel space before scaling).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Point2D {
    pub x: f64,
    pub y: f64,
}

impl Point2D {
    pub fn new(x: f64, y: f64) -> Self {
        Self { x, y }
    }

    pub fn dist_sq(self, other: Self) -> f64 {
        let dx = self.x - other.x;
        let dy = self.y - other.y;
        dx * dx + dy * dy
    }
}

/// Vector Bezier path command stored in our shared IR.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub enum BezCmd {
    MoveTo { x: f64, y: f64 },
    LineTo { x: f64, y: f64 },
    QuadTo { x1: f64, y1: f64, x: f64, y: f64 },
    CubicTo {
        x1: f64,
        y1: f64,
        x2: f64,
        y2: f64,
        x: f64,
        y: f64,
    },
    Close,
}

/// One connected subpath (outer contour, hole, or open stroke).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VectorSubPath {
    pub commands: Vec<BezCmd>,
    pub closed: bool,
}

/// Closed polyline ring in millimeter coordinates.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Ring2D {
    pub points: Vec<Point2D>,
}

/// Flattened millimeter polygon with optional interior holes.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Polygon2D {
    pub outer: Vec<Point2D>,
    pub holes: Vec<Ring2D>,
    pub area_mm2: f64,
}

/// Axis-aligned bounding box in millimeters.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Bounds2D {
    pub min_x: f64,
    pub min_y: f64,
    pub max_x: f64,
    pub max_y: f64,
}

impl Bounds2D {
    pub fn empty() -> Self {
        Self {
            min_x: 0.0,
            min_y: 0.0,
            max_x: 0.0,
            max_y: 0.0,
        }
    }

    pub fn width(&self) -> f64 {
        (self.max_x - self.min_x).max(0.0)
    }

    pub fn height(&self) -> f64 {
        (self.max_y - self.min_y).max(0.0)
    }
}

/// Shared vector shape IR emitted by both `vtracer` and SVG import.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VectorShape {
    pub id: String,
    pub color_r: u8,
    pub color_g: u8,
    pub color_b: u8,
    pub color_a: u8,
    pub brother_index: u8,
    pub brother_name: String,
    pub brother_r: u8,
    pub brother_g: u8,
    pub brother_b: u8,
    pub is_dark_outline: bool,
    pub stroke_width_mm: Option<f64>,
    pub subpaths: Vec<VectorSubPath>,
    pub polygons: Vec<Polygon2D>,
    pub bounds: Bounds2D,
    pub total_area_mm2: f64,
}

/// Complete traced or imported vector document in millimeter coordinates.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VectorDocument {
    pub source_width_px: u32,
    pub source_height_px: u32,
    pub width_mm: f64,
    pub height_mm: f64,
    pub shapes: Vec<VectorShape>,
}

/// Signed shoelace area of a closed polygon ring (positive = CCW, negative = CW).
pub fn signed_area(ring: &[Point2D]) -> f64 {
    if ring.len() < 3 {
        return 0.0;
    }
    let mut sum = 0.0;
    let n = ring.len();
    for i in 0..n {
        let a = ring[i];
        let b = ring[(i + 1) % n];
        sum += a.x * b.y - b.x * a.y;
    }
    sum * 0.5
}

/// Ray-casting point-in-ring test.
pub fn point_in_ring(p: Point2D, ring: &[Point2D]) -> bool {
    if ring.len() < 3 {
        return false;
    }
    let mut inside = false;
    let n = ring.len();
    let mut j = n - 1;
    for i in 0..n {
        let pi = ring[i];
        let pj = ring[j];
        let intersects = ((pi.y > p.y) != (pj.y > p.y))
            && (p.x < (pj.x - pi.x) * (p.y - pi.y) / (pj.y - pi.y) + pi.x);
        if intersects {
            inside = !inside;
        }
        j = i;
    }
    inside
}

/// Returns true if `p` is inside `poly.outer` and not inside any of `poly.holes`.
pub fn point_in_polygon(p: Point2D, poly: &Polygon2D) -> bool {
    if !point_in_ring(p, &poly.outer) {
        return false;
    }
    for hole in &poly.holes {
        if point_in_ring(p, &hole.points) {
            return false;
        }
    }
    true
}

/// Flattens a `kurbo::BezPath` into cleaned polyline rings using `tolerance` (mm).
pub fn flatten_bez_path_to_rings(path: &BezPath, tolerance: f64) -> Vec<Vec<Point2D>> {
    let mut rings: Vec<Vec<Point2D>> = Vec::new();
    let mut current: Vec<Point2D> = Vec::new();
    let tol = tolerance.max(0.005);
    let eps_sq = 1e-8;

    let push_pt = |ring: &mut Vec<Point2D>, pt: kurbo::Point| {
        let p = Point2D::new(pt.x, pt.y);
        if let Some(last) = ring.last() {
            if last.dist_sq(p) <= eps_sq {
                return;
            }
        }
        ring.push(p);
    };

    let finish_ring = |rings: &mut Vec<Vec<Point2D>>, current: &mut Vec<Point2D>| {
        if current.len() >= 2 {
            if let (Some(first), Some(last)) = (current.first(), current.last()) {
                if first.dist_sq(*last) <= eps_sq {
                    current.pop();
                }
            }
        }
        if current.len() >= 3 {
            rings.push(std::mem::take(current));
        } else {
            current.clear();
        }
    };

    kurbo::flatten(path.iter(), tol, |el| match el {
        PathEl::MoveTo(pt) => {
            finish_ring(&mut rings, &mut current);
            push_pt(&mut current, pt);
        }
        PathEl::LineTo(pt) => {
            push_pt(&mut current, pt);
        }
        PathEl::QuadTo(..) | PathEl::CurveTo(..) => {
            // `kurbo::flatten` emits only MoveTo, LineTo, and ClosePath.
        }
        PathEl::ClosePath => {
            finish_ring(&mut rings, &mut current);
        }
    });
    finish_ring(&mut rings, &mut current);

    rings
}

/// Classifies flat rings into outer polygons and their direct interior holes.
///
/// Sorts rings by descending absolute area, computes nesting depth against
/// strictly larger enclosing rings, and assigns each odd-depth hole to the
/// smallest enclosing even-depth outer ring.
pub fn classify_rings_into_polygons(rings: Vec<Vec<Point2D>>) -> Vec<Polygon2D> {
    let mut items: Vec<(f64, Vec<Point2D>)> = rings
        .into_iter()
        .filter_map(|ring| {
            let area = signed_area(&ring).abs();
            if ring.len() >= 3 && area > 1e-6 {
                Some((area, ring))
            } else {
                None
            }
        })
        .collect();

    if items.is_empty() {
        return Vec::new();
    }

    // Largest area first so every potential enclosing ring precedes inner rings.
    items.sort_by(|a, b| b.0.total_cmp(&a.0));

    let n = items.len();
    let mut depths = vec![0usize; n];
    let mut parent_outer: Vec<Option<usize>> = vec![None; n];

    for i in 0..n {
        let sample = items[i].1[0];
        let mut depth = 0usize;
        let mut nearest_even_parent: Option<usize> = None;

        for j in 0..i {
            if items[j].0 <= items[i].0 {
                continue;
            }
            if point_in_ring(sample, &items[j].1) {
                if depths[j] % 2 == 0 {
                    nearest_even_parent = Some(j);
                }
                depth += 1;
            }
        }
        depths[i] = depth;
        if depth % 2 == 1 {
            parent_outer[i] = nearest_even_parent;
        }
    }

    let mut poly_indices = vec![None; n];
    let mut polygons: Vec<Polygon2D> = Vec::new();

    for i in 0..n {
        if depths[i] % 2 == 0 {
            let outer_area = items[i].0;
            poly_indices[i] = Some(polygons.len());
            polygons.push(Polygon2D {
                outer: items[i].1.clone(),
                holes: Vec::new(),
                area_mm2: outer_area,
            });
        }
    }

    for i in 0..n {
        if depths[i] % 2 == 1 {
            if let Some(parent_idx) = parent_outer[i] {
                if let Some(poly_idx) = poly_indices[parent_idx] {
                    let hole_area = items[i].0;
                    polygons[poly_idx].holes.push(Ring2D {
                        points: items[i].1.clone(),
                    });
                    polygons[poly_idx].area_mm2 = (polygons[poly_idx].area_mm2 - hole_area).max(0.0);
                }
            }
        }
    }

    polygons
}

/// Computes the tight axis-aligned bounding box across polygons and subpaths.
pub fn compute_bounds(polygons: &[Polygon2D], subpaths: &[VectorSubPath]) -> Bounds2D {
    let mut min_x = f64::INFINITY;
    let mut min_y = f64::INFINITY;
    let mut max_x = f64::NEG_INFINITY;
    let mut max_y = f64::NEG_INFINITY;

    let mut include = |x: f64, y: f64| {
        if x < min_x {
            min_x = x;
        }
        if y < min_y {
            min_y = y;
        }
        if x > max_x {
            max_x = x;
        }
        if y > max_y {
            max_y = y;
        }
    };

    let mut has_poly_points = false;
    for poly in polygons {
        for p in &poly.outer {
            include(p.x, p.y);
            has_poly_points = true;
        }
        for hole in &poly.holes {
            for p in &hole.points {
                include(p.x, p.y);
                has_poly_points = true;
            }
        }
    }

    if !has_poly_points {
        for sp in subpaths {
            for cmd in &sp.commands {
                match *cmd {
                    BezCmd::MoveTo { x, y } | BezCmd::LineTo { x, y } => include(x, y),
                    BezCmd::QuadTo { x1, y1, x, y } => {
                        include(x1, y1);
                        include(x, y);
                    }
                    BezCmd::CubicTo {
                        x1,
                        y1,
                        x2,
                        y2,
                        x,
                        y,
                    } => {
                        include(x1, y1);
                        include(x2, y2);
                        include(x, y);
                    }
                    BezCmd::Close => {}
                }
            }
        }
    }

    if min_x.is_finite() {
        Bounds2D {
            min_x,
            min_y,
            max_x,
            max_y,
        }
    } else {
        Bounds2D::empty()
    }
}
