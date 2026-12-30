//! Pure-Rust Spotify Audio Analysis JSON parser for `TrackRhythm`.
//!
//! Spotify's audio-analysis payload is typically 0.5-2 MB of JSON containing
//! large `pitches`, `timbre`, `tatums`, and `sections` arrays that `TrackRhythm`
//! does not use. Serde skips those fields with zero allocation and outputs a
//! compact little-endian binary blob directly readable as Dart typed lists.

use serde::Deserialize;

const FAST_GAP: f64 = 0.325;
const SLOW_GAP: f64 = 0.34;
const SAME_BEAT: f64 = 0.2;

#[derive(Deserialize)]
struct AudioAnalysis {
    #[serde(default)]
    segments: Vec<Segment>,
    #[serde(default)]
    bars: Vec<Bar>,
    #[serde(default)]
    beats: Vec<BeatItem>,
}

#[derive(Deserialize)]
struct Segment {
    #[serde(default)]
    start: f64,
    #[serde(default)]
    loudness_max: f64,
}

#[derive(Deserialize)]
struct Bar {
    #[serde(default)]
    start: f64,
}

#[derive(Deserialize)]
struct BeatItem {
    #[serde(default)]
    start: f64,
    #[serde(default)]
    confidence: f64,
}

#[derive(Clone, Copy)]
struct Beat {
    start: f64,
    strength: f64,
    downbeat: bool,
}

fn thinned(beats: &[Beat]) -> Vec<Beat> {
    if beats.len() < 3 {
        return beats.to_vec();
    }
    let mut gaps = Vec::with_capacity(beats.len() - 1);
    for i in 1..beats.len() {
        gaps.push(beats[i].start - beats[i - 1].start);
    }
    let mut kept = Vec::with_capacity(beats.len());
    let mut fast = false;
    let mut in_bar = 0usize;
    let mut window = [0.0f64; 16];

    for i in 0..beats.len() {
        let from = (i as isize - 8).min(gaps.len() as isize - 16).max(0) as usize;
        let end = (from + 16).min(gaps.len());
        let len = end - from;
        window[..len].copy_from_slice(&gaps[from..end]);
        window[..len].sort_by(|a, b| a.total_cmp(b));
        let gap = window[len / 2];
        fast = gap < if fast { SLOW_GAP } else { FAST_GAP };
        if beats[i].downbeat {
            in_bar = 0;
        }
        let every_second = in_bar % 2 == 0;
        in_bar += 1;
        if fast {
            let before_downbeat = i + 1 < beats.len() && beats[i + 1].downbeat;
            if !every_second || (before_downbeat && !beats[i].downbeat) {
                continue;
            }
        }
        kept.push(beats[i]);
    }
    kept
}

/// Parses raw Spotify Audio Analysis JSON bytes into a compact little-endian
/// binary buffer:
/// `[u32 beat_count][u32 seg_count][f64; beat_count][f32; beat_count][f64; seg_count][f32; seg_count]`
///
/// Returns `Ok(None)` when the analysis contains no beats.
pub fn parse_track_rhythm_binary(json_bytes: &[u8]) -> Result<Option<Vec<u8>>, String> {
    let analysis: AudioAnalysis =
        serde_json::from_slice(json_bytes).map_err(|e| format!("invalid audio analysis JSON: {e}"))?;

    if analysis.beats.is_empty() {
        return Ok(None);
    }

    let seg_count = analysis.segments.len();
    let mut seg_times = Vec::with_capacity(seg_count);
    let mut loudest = -60.0f64;
    for s in &analysis.segments {
        seg_times.push(s.start);
        if s.loudness_max > loudest {
            loudest = s.loudness_max;
        }
    }
    let mut seg_energies = Vec::with_capacity(seg_count);
    for s in &analysis.segments {
        let e = ((s.loudness_max - loudest + 30.0) / 30.0).clamp(0.0, 1.0) as f32;
        seg_energies.push(e);
    }

    let mut all: Vec<Beat> = Vec::with_capacity(analysis.beats.len());
    let mut bar = 0usize;
    for b in &analysis.beats {
        let start = b.start;
        let confidence = b.confidence.clamp(0.0, 1.0);
        while bar < analysis.bars.len() && analysis.bars[bar].start < start - 0.05 {
            bar += 1;
        }
        let downbeat =
            bar < analysis.bars.len() && (analysis.bars[bar].start - start).abs() <= 0.05;
        let strength = (0.45 + 0.35 * confidence + if downbeat { 0.2 } else { 0.0 }).clamp(0.45, 1.0);
        let beat = Beat {
            start,
            strength,
            downbeat,
        };
        if let Some(last) = all.last_mut() {
            if start - last.start >= SAME_BEAT {
                all.push(beat);
            } else if beat.strength > last.strength {
                *last = beat;
            }
        } else {
            all.push(beat);
        }
    }

    let kept = thinned(&all);
    let beat_count = kept.len();
    let total_bytes = 8 + beat_count * (8 + 4) + seg_count * (8 + 4);
    let mut out = Vec::with_capacity(total_bytes);
    out.extend_from_slice(&(beat_count as u32).to_le_bytes());
    out.extend_from_slice(&(seg_count as u32).to_le_bytes());
    for b in &kept {
        out.extend_from_slice(&b.start.to_le_bytes());
    }
    for b in &kept {
        out.extend_from_slice(&(b.strength as f32).to_le_bytes());
    }
    for t in &seg_times {
        out.extend_from_slice(&t.to_le_bytes());
    }
    for e in &seg_energies {
        out.extend_from_slice(&e.to_le_bytes());
    }
    Ok(Some(out))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_analysis_and_skips_unused_fields() {
        let sample = br#"{
            "meta": {"analyzer_version": "4.0.0"},
            "bars": [{"start": 0.5, "duration": 2.0, "confidence": 0.9}],
            "beats": [
                {"start": 0.5, "confidence": 1.0},
                {"start": 1.0, "confidence": 0.5},
                {"start": 1.5, "confidence": 0.8}
            ],
            "segments": [
                {"start": 0.0, "loudness_max": -10.0, "pitches": [0.1, 0.2], "timbre": [1.0, 2.0]},
                {"start": 1.0, "loudness_max": -25.0, "pitches": [0.3], "timbre": [4.0]}
            ]
        }"#;
        let bin = parse_track_rhythm_binary(sample).unwrap().unwrap();
        let beat_count = u32::from_le_bytes(bin[0..4].try_into().unwrap());
        let seg_count = u32::from_le_bytes(bin[4..8].try_into().unwrap());
        assert_eq!(beat_count, 3);
        assert_eq!(seg_count, 2);
        assert_eq!(bin.len(), 8 + 3 * 12 + 2 * 12);
    }
}
