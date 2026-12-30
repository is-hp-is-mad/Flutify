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

/// Extracts the dominant background color of an artist header photo using
/// 4-bit RGB buckets (4096 fixed slots, zero HashMap overhead) weighted toward
/// the bottom and side edges. Matches `ArtworkPalette.artistPhotoColor`.
pub fn extract_artist_photo_color(rgba: &[u8], width: u32, height: u32) -> Option<u32> {
    let total_pixels = rgba.len() / 4;
    if total_pixels == 0 {
        return None;
    }
    let eff_w = if width > 0 { width as usize } else { 112 };
    let eff_h = if height > 0 {
        height as usize
    } else {
        total_pixels.div_ceil(eff_w).clamp(1, 4096)
    };

    const BUCKETS: usize = 4096;
    let mut weights = vec![0.0f64; BUCKETS];
    let mut sum_r = vec![0.0f64; BUCKETS];
    let mut sum_g = vec![0.0f64; BUCKETS];
    let mut sum_b = vec![0.0f64; BUCKETS];
    let mut any = false;

    for p in 0..total_pixels {
        let i = p * 4;
        if rgba[i + 3] < 128 {
            continue;
        }
        any = true;
        let x = p % eff_w;
        let y = p / eff_w;
        let nx = x as f64 / eff_w as f64;
        let ny = y as f64 / eff_h as f64;
        let mut w = 1.0f64;
        if ny >= 0.65 {
            w += 1.8;
        }
        if nx <= 0.18 || nx >= 0.82 || ny <= 0.12 {
            w += 0.9;
        }
        let r = rgba[i] as usize;
        let g = rgba[i + 1] as usize;
        let b = rgba[i + 2] as usize;
        let key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
        weights[key] += w;
        sum_r[key] += (r as f64) * w;
        sum_g[key] += (g as f64) * w;
        sum_b[key] += (b as f64) * w;
    }

    if !any {
        return None;
    }

    let mut best_key = 0usize;
    let mut best_score = -1.0f64;
    for key in 0..BUCKETS {
        let w = weights[key];
        if w <= 0.0 {
            continue;
        }
        let r = sum_r[key] / w;
        let g = sum_g[key] / w;
        let b = sum_b[key] / w;
        let max_ch = r.max(g.max(b));
        let min_ch = r.min(g.min(b));
        let chroma_boost = 1.0 + ((max_ch - min_ch) / 255.0) * 0.55;
        let score = w * chroma_boost;
        if score > best_score {
            best_score = score;
            best_key = key;
        }
    }

    let br = ((best_key >> 8) & 15) as isize;
    let bg = ((best_key >> 4) & 15) as isize;
    let bb = (best_key & 15) as isize;
    let mut acc_w = 0.0f64;
    let mut acc_r = 0.0f64;
    let mut acc_g = 0.0f64;
    let mut acc_b = 0.0f64;

    let r_lo = (br - 2).max(0);
    let r_hi = (br + 2).min(15);
    for kr in r_lo..=r_hi {
        let dr = (kr - br).abs();
        let rem_g = 2 - dr;
        let g_lo = (bg - rem_g).max(0);
        let g_hi = (bg + rem_g).min(15);
        for kg in g_lo..=g_hi {
            let dg = (kg - bg).abs();
            let rem_b = rem_g - dg;
            let b_lo = (bb - rem_b).max(0);
            let b_hi = (bb + rem_b).min(15);
            for kb in b_lo..=b_hi {
                let key = ((kr as usize) << 8) | ((kg as usize) << 4) | (kb as usize);
                let w = weights[key];
                if w > 0.0 {
                    acc_w += w;
                    acc_r += sum_r[key];
                    acc_g += sum_g[key];
                    acc_b += sum_b[key];
                }
            }
        }
    }

    if acc_w <= 0.0 {
        return None;
    }
    let ri = (acc_r / acc_w).round().clamp(0.0, 255.0) as u32;
    let gi = (acc_g / acc_w).round().clamp(0.0, 255.0) as u32;
    let bi = (acc_b / acc_w).round().clamp(0.0, 255.0) as u32;
    Some(0xFF00_0000 | (ri << 16) | (gi << 8) | bi)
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

    #[test]
    fn artist_photo_color_picks_edge_background() {
        let mut rgba = vec![0u8; 10 * 10 * 4];
        for y in 0..10 {
            for x in 0..10 {
                let idx = (y * 10 + x) * 4;
                if y >= 6 {
                    rgba[idx..idx + 4].copy_from_slice(&[30, 80, 140, 255]);
                } else {
                    rgba[idx..idx + 4].copy_from_slice(&[200, 200, 200, 255]);
                }
            }
        }
        let argb = extract_artist_photo_color(&rgba, 10, 10).unwrap();
        assert_eq!(argb, 0xFF1E508C);
    }
}
