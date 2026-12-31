use serde::{Deserialize, Serialize};

/// Entry in the canonical 64-color Brother PEC/PES thread palette.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BrotherColor {
    /// 1-based Brother PEC palette index (`1..=64`).
    pub index: u8,
    /// Official Brother/PEC thread description.
    pub name: &'static str,
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

/// Owned DTO returned across the `flutter_rust_bridge` boundary.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BrotherColorMatch {
    pub index: u8,
    pub name: String,
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

impl From<&BrotherColor> for BrotherColorMatch {
    fn from(c: &BrotherColor) -> Self {
        Self {
            index: c.index,
            name: c.name.to_string(),
            r: c.r,
            g: c.g,
            b: c.b,
        }
    }
}

/// Canonical 64 Brother PEC thread colors (indices 1..=64),
/// mirrored verbatim from `lib/exporters/brother_palette.dart`.
pub const BROTHER_PALETTE: [BrotherColor; 64] = [
    BrotherColor { index: 1, name: "Prussian Blue", r: 14, g: 31, b: 124 },
    BrotherColor { index: 2, name: "Blue", r: 10, g: 85, b: 163 },
    BrotherColor { index: 3, name: "Teal Green", r: 0, g: 135, b: 119 },
    BrotherColor { index: 4, name: "Corn Flower Blue", r: 75, g: 107, b: 175 },
    BrotherColor { index: 5, name: "Red", r: 237, g: 23, b: 31 },
    BrotherColor { index: 6, name: "Reddish Brown", r: 209, g: 92, b: 0 },
    BrotherColor { index: 7, name: "Magenta", r: 145, g: 54, b: 151 },
    BrotherColor { index: 8, name: "Light Lilac", r: 228, g: 154, b: 203 },
    BrotherColor { index: 9, name: "Lilac", r: 145, g: 95, b: 172 },
    BrotherColor { index: 10, name: "Mint Green", r: 158, g: 214, b: 125 },
    BrotherColor { index: 11, name: "Deep Gold", r: 232, g: 169, b: 0 },
    BrotherColor { index: 12, name: "Orange", r: 254, g: 186, b: 53 },
    BrotherColor { index: 13, name: "Yellow", r: 255, g: 255, b: 0 },
    BrotherColor { index: 14, name: "Lime Green", r: 112, g: 188, b: 31 },
    BrotherColor { index: 15, name: "Brass", r: 186, g: 152, b: 0 },
    BrotherColor { index: 16, name: "Silver", r: 168, g: 168, b: 168 },
    BrotherColor { index: 17, name: "Russet Brown", r: 125, g: 111, b: 0 },
    BrotherColor { index: 18, name: "Cream Brown", r: 255, g: 255, b: 179 },
    BrotherColor { index: 19, name: "Pewter", r: 79, g: 85, b: 86 },
    BrotherColor { index: 20, name: "Black", r: 0, g: 0, b: 0 },
    BrotherColor { index: 21, name: "Ultramarine", r: 11, g: 61, b: 145 },
    BrotherColor { index: 22, name: "Royal Purple", r: 119, g: 1, b: 118 },
    BrotherColor { index: 23, name: "Dark Gray", r: 41, g: 49, b: 51 },
    BrotherColor { index: 24, name: "Dark Brown", r: 42, g: 19, b: 1 },
    BrotherColor { index: 25, name: "Deep Rose", r: 246, g: 74, b: 138 },
    BrotherColor { index: 26, name: "Light Brown", r: 178, g: 118, b: 36 },
    BrotherColor { index: 27, name: "Salmon Pink", r: 252, g: 187, b: 197 },
    BrotherColor { index: 28, name: "Vermillion", r: 254, g: 55, b: 15 },
    BrotherColor { index: 29, name: "White", r: 240, g: 240, b: 240 },
    BrotherColor { index: 30, name: "Violet", r: 106, g: 28, b: 138 },
    BrotherColor { index: 31, name: "Seacrest", r: 168, g: 221, b: 196 },
    BrotherColor { index: 32, name: "Sky Blue", r: 37, g: 132, b: 187 },
    BrotherColor { index: 33, name: "Pumpkin", r: 254, g: 179, b: 67 },
    BrotherColor { index: 34, name: "Cream Yellow", r: 255, g: 243, b: 107 },
    BrotherColor { index: 35, name: "Khaki", r: 208, g: 166, b: 96 },
    BrotherColor { index: 36, name: "Clay Brown", r: 209, g: 84, b: 0 },
    BrotherColor { index: 37, name: "Leaf Green", r: 102, g: 186, b: 73 },
    BrotherColor { index: 38, name: "Peacock Blue", r: 19, g: 74, b: 70 },
    BrotherColor { index: 39, name: "Gray", r: 135, g: 135, b: 135 },
    BrotherColor { index: 40, name: "Warm Gray", r: 216, g: 204, b: 198 },
    BrotherColor { index: 41, name: "Dark Olive", r: 67, g: 86, b: 7 },
    BrotherColor { index: 42, name: "Linen", r: 253, g: 217, b: 222 },
    BrotherColor { index: 43, name: "Pink", r: 249, g: 147, b: 188 },
    BrotherColor { index: 44, name: "Deep Green", r: 0, g: 56, b: 34 },
    BrotherColor { index: 45, name: "Lavender", r: 178, g: 175, b: 212 },
    BrotherColor { index: 46, name: "Wisteria Violet", r: 104, g: 106, b: 176 },
    BrotherColor { index: 47, name: "Beige", r: 239, g: 227, b: 185 },
    BrotherColor { index: 48, name: "Carmine", r: 247, g: 56, b: 102 },
    BrotherColor { index: 49, name: "Amber Red", r: 181, g: 75, b: 100 },
    BrotherColor { index: 50, name: "Olive Green", r: 19, g: 43, b: 26 },
    BrotherColor { index: 51, name: "Dark Fuchsia", r: 199, g: 1, b: 86 },
    BrotherColor { index: 52, name: "Tangerine", r: 254, g: 158, b: 50 },
    BrotherColor { index: 53, name: "Light Blue", r: 168, g: 222, b: 235 },
    BrotherColor { index: 54, name: "Emerald Green", r: 0, g: 103, b: 62 },
    BrotherColor { index: 55, name: "Purple", r: 78, g: 41, b: 144 },
    BrotherColor { index: 56, name: "Moss Green", r: 47, g: 126, b: 32 },
    BrotherColor { index: 57, name: "Flesh Pink", r: 255, g: 204, b: 204 },
    BrotherColor { index: 58, name: "Harvest Gold", r: 255, g: 217, b: 17 },
    BrotherColor { index: 59, name: "Electric Blue", r: 9, g: 91, b: 166 },
    BrotherColor { index: 60, name: "Lemon Yellow", r: 240, g: 249, b: 112 },
    BrotherColor { index: 61, name: "Fresh Green", r: 227, g: 243, b: 91 },
    BrotherColor { index: 62, name: "Applique Material", r: 255, g: 153, b: 0 },
    BrotherColor { index: 63, name: "Applique Position", r: 255, g: 240, b: 141 },
    BrotherColor { index: 64, name: "Applique", r: 255, g: 200, b: 200 },
];

/// Looks up a Brother palette entry by 1-based `index` (`1..=64`).
pub fn by_index(index: u8) -> &'static BrotherColor {
    let clamped = index.clamp(1, BROTHER_PALETTE.len() as u8);
    &BROTHER_PALETTE[(clamped - 1) as usize]
}

/// Finds the nearest Brother thread color to RGB (`r`, `g`, `b`) using
/// perceptual redmean weighted distance with low-luminance warm/dark guards
/// so warm dark brown shading never snaps to olive/green threads.
pub fn find_nearest(r: u8, g: u8, b: u8) -> &'static BrotherColor {
    if let Some(exact) = BROTHER_PALETTE
        .iter()
        .find(|e| e.r == r && e.g == g && e.b == b)
    {
        return exact;
    }

    let cr = r as f64;
    let cg = g as f64;
    let cb = b as f64;
    let lum = 0.2126 * cr + 0.7152 * cg + 0.0722 * cb;
    let max_c = r.max(g).max(b);
    let min_c = r.min(g).min(b);
    let chroma = max_c - min_c;

    let mut best = &BROTHER_PALETTE[0];
    let mut best_dist = f64::INFINITY;

    for entry in &BROTHER_PALETTE {
        let er = entry.r as f64;
        let eg = entry.g as f64;
        let eb = entry.b as f64;

        let r_mean = (cr + er) * 0.5;
        let dr = cr - er;
        let dg = cg - eg;
        let db = cb - eb;
        let mut dist = (2.0 + r_mean / 256.0) * dr * dr
            + 4.0 * dg * dg
            + (2.0 + (255.0 - r_mean) / 256.0) * db * db;

        // Prevent warm/neutral/anti-aliased dark colors (e.g., dark brown or
        // slightly greenish eye shading) from snapping to green-dominant olive/green threads.
        if lum < 115.0 && g <= r.saturating_add(14) && entry.g > entry.r.saturating_add(4) {
            dist += 45_000.0;
        }

        // Preserve darkness on low-luminance colors so eye shading never jumps
        // up to bright Deep Gold (#11), Brass (#15), Clay Brown (#36), or olive-mustard (#17).
        if lum < 95.0 {
            let entry_lum = 0.2126 * er + 0.7152 * eg + 0.0722 * eb;
            dist += 6.0 * (lum - entry_lum).powi(2);

            if g <= r.saturating_add(14) && entry.index == 17 {
                dist += 18_000.0;
            }

            if lum < 42.0 && max_c < 65 {
                if chroma <= 18 && !matches!(entry.index, 20 | 23 | 24) {
                    dist += 25_000.0;
                } else if r >= g.saturating_add(8)
                    && r > b.saturating_add(12)
                    && !matches!(entry.index, 20 | 24)
                {
                    dist += 25_000.0;
                }
            }
        }

        if dist < best_dist {
            best_dist = dist;
            best = entry;
        }
    }

    best
}

/// Returns true when the color luminance (Rec.709) indicates dark ink linework.
pub fn is_dark_ink(r: u8, g: u8, b: u8) -> bool {
    let lum = 0.2126 * r as f64 + 0.7152 * g as f64 + 0.0722 * b as f64;
    lum < 65.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn brother_palette_matches_canonical_entries() {
        assert_eq!(BROTHER_PALETTE.len(), 64);
        for (i, entry) in BROTHER_PALETTE.iter().enumerate() {
            assert_eq!(entry.index, (i + 1) as u8);
        }
        assert_eq!(by_index(20).name, "Black");
        assert_eq!((by_index(20).r, by_index(20).g, by_index(20).b), (0, 0, 0));
        assert_eq!(by_index(29).name, "White");
        assert_eq!(
            (by_index(29).r, by_index(29).g, by_index(29).b),
            (240, 240, 240)
        );
        assert_eq!(by_index(58).name, "Harvest Gold");
        assert_eq!(
            (by_index(58).r, by_index(58).g, by_index(58).b),
            (255, 217, 17)
        );
        assert_eq!(by_index(28).name, "Vermillion");
        assert_eq!(
            (by_index(28).r, by_index(28).g, by_index(28).b),
            (254, 55, 15)
        );

        assert_eq!(find_nearest(2, 2, 3).index, 20);
        assert_eq!(find_nearest(255, 255, 255).index, 29);
        assert_eq!(find_nearest(255, 217, 17).index, 58);
        assert_eq!(find_nearest(250, 50, 12).index, 28);
        assert!(is_dark_ink(20, 20, 20));
        assert!(!is_dark_ink(255, 217, 17));

        // All 64 exact palette colors still map to themselves.
        for entry in &BROTHER_PALETTE {
            assert_eq!(find_nearest(entry.r, entry.g, entry.b).index, entry.index);
        }

        // Warm dark brown / eye shading (including slight greenish anti-aliasing)
        // must map to Dark Brown (#24), Black (#20), or Dark Gray (#23),
        // never olive/green/gold (#41, #50, #44, #17, #11, #36).
        for (r, g, b) in [
            (75, 55, 20),
            (60, 42, 15),
            (90, 72, 18),
            (48, 30, 10),
            (68, 76, 10),
            (72, 74, 15),
            (70, 75, 15),
        ] {
            let m = find_nearest(r, g, b);
            assert!(
                matches!(m.index, 20 | 23 | 24),
                "dark/anti-aliased eye color ({r},{g},{b}) snapped to #{} {} instead of #20/#23/#24",
                m.index,
                m.name
            );
            assert_ne!(m.index, 41, "must not snap ({r},{g},{b}) to #41 Dark Olive");
        }
        // Brighter olive-mustard AA tint (lum ~85) must still avoid #41 Dark Olive.
        assert_ne!(find_nearest(85, 92, 12).index, 41);

        // True dark greens still snap to green threads.
        assert!(matches!(find_nearest(20, 60, 30).index, 44 | 50 | 54));
        assert!(matches!(find_nearest(55, 78, 12).index, 41 | 50 | 56));
    }
}
