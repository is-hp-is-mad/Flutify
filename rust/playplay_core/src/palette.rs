//! Pure-Rust RGBA cover color palette extractor for Flutify's RhythmPalette.
//! Matches `RhythmPalette.fromRgba` without Dart GC churn or isolate overhead.

const HUES: usize = 12;
const LIGHT_COUNT: usize = 3;
const NEUTRAL_ARGB: [u32; LIGHT_COUNT] = [0xFF907B5C, 0xFF65819D, 0xFF907687];
const NEUTRAL_STRENGTH: f64 = 0.8;

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct PaletteResult {
    pub argb: [u32; LIGHT_COUNT],
    pub strength: f64,
}

#[inline]
fn argb_to_rgb(argb: u32) -> (f64, f64, f64) {
    let r = ((argb >> 16) & 0xFF) as f64 / 255.0;
    let g = ((argb >> 8) & 0xFF) as f64 / 255.0;
    let b = (argb & 0xFF) as f64 / 255.0;
    (r, g, b)
}

#[inline]
fn rgb_to_argb(r: f64, g: f64, b: f64) -> u32 {
    let ri = (r.clamp(0.0, 1.0) * 255.0).round() as u32;
    let gi = (g.clamp(0.0, 1.0) * 255.0).round() as u32;
    let bi = (b.clamp(0.0, 1.0) * 255.0).round() as u32;
    0xFF00_0000 | (ri << 16) | (gi << 8) | bi
}

#[inline]
fn rgb_to_hsv(r: f64, g: f64, b: f64) -> (f64, f64, f64) {
    let max = r.max(g.max(b));
    let min = r.min(g.min(b));
    let d = max - min;
    let h = if d == 0.0 {
        0.0
    } else if max == r {
        60.0 * (((g - b) / d).rem_euclid(6.0))
    } else if max == g {
        60.0 * ((b - r) / d + 2.0)
    } else {
        60.0 * ((r - g) / d + 4.0)
    };
    let s = if max == 0.0 { 0.0 } else { d / max };
    (h, s, max)
}

#[inline]
fn hsv_to_rgb(h: f64, s: f64, v: f64) -> (f64, f64, f64) {
    let c = v * s;
    let h_prime = h.rem_euclid(360.0) / 60.0;
    let x = c * (1.0 - (h_prime.rem_euclid(2.0) - 1.0).abs());
    let (r1, g1, b1) = if h_prime < 1.0 {
        (c, x, 0.0)
    } else if h_prime < 2.0 {
        (x, c, 0.0)
    } else if h_prime < 3.0 {
        (0.0, c, x)
    } else if h_prime < 4.0 {
        (0.0, x, c)
    } else if h_prime < 5.0 {
        (x, 0.0, c)
    } else {
        (c, 0.0, x)
    };
    let m = v - c;
    (r1 + m, g1 + m, b1 + m)
}

#[inline]
fn vivid_hsv(r: f64, g: f64, b: f64) -> (f64, f64, f64) {
    let (h, s, _) = rgb_to_hsv(r, g, b);
    (h, (s * 1.3).clamp(0.48, 0.85), 1.0)
}

#[inline]
fn with_luma(r: f64, g: f64, b: f64, wanted: f64) -> u32 {
    let target = wanted.clamp(0.26, 0.52);
    let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    let (nr, ng, nb) = if luma > target {
        let t = target / luma;
        (r * t, g * t, b * t)
    } else {
        let denom = 1.0 - luma;
        let t = if denom > 0.0 { (target - luma) / denom } else { 0.0 };
        (r + (1.0 - r) * t, g + (1.0 - g) * t, b + (1.0 - b) * t)
    };
    rgb_to_argb(nr, ng, nb)
}

/// Extracts three balanced light colors and blend strength from raw RGBA bytes.
pub fn extract_rhythm_palette(rgba: &[u8]) -> PaletteResult {
    let mut weight = [0.0f64; HUES];
    let mut sums = [[0.0f64; 3]; HUES];
    let mut luma = 0.0f64;
    let mut colorfulness = 0.0f64;
    let mut count = 0usize;

    let mut i = 0usize;
    while i + 3 < rgba.len() {
        let r = rgba[i] as f64 / 255.0;
        let g = rgba[i + 1] as f64 / 255.0;
        let b = rgba[i + 2] as f64 / 255.0;
        let high = r.max(g.max(b));
        let low = r.min(g.min(b));
        let chroma = high - low;
        luma += 0.2126 * r + 0.7152 * g + 0.0722 * b;
        count += 1;
        i += 20;
        if chroma < 0.02 {
            continue;
        }
        let hue = if high == r {
            ((g - b) / chroma).rem_euclid(6.0)
        } else if high == g {
            (b - r) / chroma + 2.0
        } else {
            (r - g) / chroma + 4.0
        };
        let bin = ((hue / 6.0 * HUES as f64).floor() as isize).rem_euclid(HUES as isize) as usize;
        let w = chroma * high;
        colorfulness += w;
        weight[bin] += w;
        sums[bin][0] += r * w;
        sums[bin][1] += g * w;
        sums[bin][2] += b * w;
    }

    if count == 0 {
        return PaletteResult {
            argb: NEUTRAL_ARGB,
            strength: NEUTRAL_STRENGTH,
        };
    }

    let behind = 0.5 * luma / (count as f64) + 0.05;
    if colorfulness / (count as f64) < 0.02 {
        let tint = behind + if behind > 0.35 { -0.10 } else { 0.28 };
        let mut out = [0u32; LIGHT_COUNT];
        for (idx, &c) in NEUTRAL_ARGB.iter().enumerate() {
            let (r, g, b) = argb_to_rgb(c);
            out[idx] = with_luma(r, g, b, tint);
        }
        return PaletteResult {
            argb: out,
            strength: NEUTRAL_STRENGTH,
        };
    }

    let glow = behind + if behind > 0.35 { 0.05 } else { 0.17 };
    let mut order: [usize; HUES] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
    order.sort_by(|&a, &b| weight[b].total_cmp(&weight[a]));

    let mut picked: Vec<usize> = Vec::with_capacity(LIGHT_COUNT);
    for bin in order {
        if weight[bin] < 0.06 * colorfulness {
            break;
        }
        let distinct = picked.iter().all(|&other| {
            let apart = bin.abs_diff(other);
            apart.min(HUES - apart) >= 2
        });
        if distinct {
            picked.push(bin);
        }
        if picked.len() == LIGHT_COUNT {
            break;
        }
    }

    if picked.is_empty() {
        return PaletteResult {
            argb: NEUTRAL_ARGB,
            strength: NEUTRAL_STRENGTH,
        };
    }

    let mut vivid: Vec<(f64, f64, f64)> = Vec::with_capacity(LIGHT_COUNT);
    for &bin in &picked {
        let w = weight[bin];
        vivid.push(vivid_hsv(sums[bin][0] / w, sums[bin][1] / w, sums[bin][2] / w));
    }
    let first = vivid[0];
    if vivid.len() < LIGHT_COUNT {
        vivid.push(((first.0 + 35.0).rem_euclid(360.0), first.1, first.2));
    }
    if vivid.len() < LIGHT_COUNT {
        vivid.push(((first.0 - 35.0).rem_euclid(360.0), first.1, first.2));
    }

    let mut out = [0u32; LIGHT_COUNT];
    for (idx, &(h, s, v)) in vivid.iter().take(LIGHT_COUNT).enumerate() {
        let (r, g, b) = hsv_to_rgb(h, s, v);
        out[idx] = with_luma(r, g, b, glow);
    }
    PaletteResult {
        argb: out,
        strength: 0.65,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_returns_neutral() {
        let res = extract_rhythm_palette(&[]);
        assert_eq!(res.argb, NEUTRAL_ARGB);
        assert_eq!(res.strength, NEUTRAL_STRENGTH);
    }

    #[test]
    fn solid_red_extracts_three_distinct_lights() {
        let mut rgba = Vec::with_capacity(4 * 100);
        for _ in 0..100 {
            rgba.extend_from_slice(&[220, 40, 40, 255]);
        }
        let res = extract_rhythm_palette(&rgba);
        assert_eq!(res.strength, 0.65);
        assert_ne!(res.argb[0], res.argb[1]);
        assert_ne!(res.argb[1], res.argb[2]);
    }
}
