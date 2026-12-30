//! Compact zero-dependency pure-Rust QR Code encoder (Byte mode, EC Level M,
//! Versions 1..=6, supporting up to 106 UTF-8 bytes).
//!
//! Used to render Spotify Desktop's `https://spotify.com/pair?code=XXXXXX`
//! pairing QR code directly from Rust with zero third-party Dart packages.

const GF_POLY: u16 = 0x11D;

fn gf_mul(mut a: u8, mut b: u8) -> u8 {
    let mut r = 0u8;
    for _ in 0..8 {
        if (b & 1) != 0 {
            r ^= a;
        }
        let hi = (a & 0x80) != 0;
        a <<= 1;
        if hi {
            a ^= (GF_POLY & 0xFF) as u8;
        }
        b >>= 1;
    }
    r
}

fn rs_generator(degree: usize) -> Vec<u8> {
    let mut poly = vec![1u8];
    let mut root = 1u8;
    for _ in 0..degree {
        let mut next = vec![0u8; poly.len() + 1];
        for (i, &c) in poly.iter().enumerate() {
            next[i] ^= c;
            next[i + 1] ^= gf_mul(c, root);
        }
        poly = next;
        root = gf_mul(root, 2);
    }
    poly
}

fn rs_remainder(data: &[u8], ec_len: usize) -> Vec<u8> {
    let gen = rs_generator(ec_len);
    let mut rem = vec![0u8; ec_len];
    for &b in data {
        let factor = b ^ rem[0];
        rem.copy_within(1.., 0);
        rem[ec_len - 1] = 0;
        for i in 0..ec_len {
            rem[i] ^= gf_mul(gen[i + 1], factor);
        }
    }
    rem
}

struct VersionSpec {
    version: usize,
    size: usize,
    total_data_bytes: usize,
    ec_per_block: usize,
    blocks: usize,
    align_pos: &'static [usize],
}

// EC Level M specifications for QR Versions 1..=6 (all have uniform blocks).
const SPECS_M: &[VersionSpec] = &[
    VersionSpec { version: 1, size: 21, total_data_bytes: 16, ec_per_block: 10, blocks: 1, align_pos: &[] },
    VersionSpec { version: 2, size: 25, total_data_bytes: 28, ec_per_block: 16, blocks: 1, align_pos: &[6, 18] },
    VersionSpec { version: 3, size: 29, total_data_bytes: 44, ec_per_block: 26, blocks: 1, align_pos: &[6, 22] },
    VersionSpec { version: 4, size: 33, total_data_bytes: 64, ec_per_block: 18, blocks: 2, align_pos: &[6, 26] },
    VersionSpec { version: 5, size: 37, total_data_bytes: 86, ec_per_block: 24, blocks: 2, align_pos: &[6, 30] },
    VersionSpec { version: 6, size: 41, total_data_bytes: 108, ec_per_block: 16, blocks: 4, align_pos: &[6, 34] },
];

fn encode_data_codewords(bytes: &[u8], spec: &VersionSpec) -> Vec<u8> {
    let mut bits = Vec::with_capacity(spec.total_data_bytes * 8);
    let push_bits = |bits: &mut Vec<u8>, val: u32, len: usize| {
        for i in (0..len).rev() {
            bits.push(((val >> i) & 1) as u8);
        }
    };
    // Byte mode indicator (0100) + 8-bit character count (valid for V1..=V9).
    push_bits(&mut bits, 0b0100, 4);
    push_bits(&mut bits, bytes.len() as u32, 8);
    for &b in bytes {
        push_bits(&mut bits, b as u32, 8);
    }
    let capacity_bits = spec.total_data_bytes * 8;
    let term = (capacity_bits - bits.len()).min(4);
    push_bits(&mut bits, 0, term);
    while bits.len() % 8 != 0 {
        bits.push(0);
    }
    let mut out = Vec::with_capacity(spec.total_data_bytes);
    for chunk in bits.chunks_exact(8) {
        let mut byte = 0u8;
        for &bit in chunk {
            byte = (byte << 1) | bit;
        }
        out.push(byte);
    }
    let mut pad_idx = 0usize;
    while out.len() < spec.total_data_bytes {
        out.push(if pad_idx % 2 == 0 { 0xEC } else { 0x11 });
        pad_idx += 1;
    }
    out
}

fn interleave_blocks(data: &[u8], spec: &VersionSpec) -> Vec<u8> {
    let block_data_len = spec.total_data_bytes / spec.blocks;
    let mut data_blocks = Vec::with_capacity(spec.blocks);
    let mut ec_blocks = Vec::with_capacity(spec.blocks);
    for i in 0..spec.blocks {
        let slice = &data[i * block_data_len..(i + 1) * block_data_len];
        data_blocks.push(slice);
        ec_blocks.push(rs_remainder(slice, spec.ec_per_block));
    }
    let mut out = Vec::with_capacity(spec.total_data_bytes + spec.blocks * spec.ec_per_block);
    for col in 0..block_data_len {
        for blk in &data_blocks {
            out.push(blk[col]);
        }
    }
    for col in 0..spec.ec_per_block {
        for blk in &ec_blocks {
            out.push(blk[col]);
        }
    }
    out
}

fn format_bits_m(mask: u8) -> u16 {
    // EC Level M = 00
    let data = ((0b00u16) << 3) | (mask as u16 & 7);
    let mut rem = data << 10;
    for i in (0..5).rev() {
        if (rem & (1 << (i + 10))) != 0 {
            rem ^= 0x537 << i;
        }
    }
    ((data << 10) | rem) ^ 0x5412
}

fn place_finder(grid: &mut [u8], func: &mut [bool], size: usize, top: usize, left: usize) {
    for dy in -1i32..=7 {
        for dx in -1i32..=7 {
            let r = top as i32 + dy;
            let c = left as i32 + dx;
            if r < 0 || c < 0 || r >= size as i32 || c >= size as i32 {
                continue;
            }
            let dark = dy >= 0
                && dy <= 6
                && dx >= 0
                && dx <= 6
                && (dy == 0 || dy == 6 || dx == 0 || dx == 6 || (dy >= 2 && dy <= 4 && dx >= 2 && dx <= 4));
            let idx = (r as usize) * size + (c as usize);
            grid[idx] = if dark { 1 } else { 0 };
            func[idx] = true;
        }
    }
}

fn place_alignment(grid: &mut [u8], func: &mut [bool], size: usize, cr: usize, cc: usize) {
    for dy in -2i32..=2 {
        for dx in -2i32..=2 {
            let r = (cr as i32 + dy) as usize;
            let c = (cc as i32 + dx) as usize;
            let idx = r * size + c;
            let dist = dy.abs().max(dx.abs());
            grid[idx] = if dist == 2 || dist == 0 { 1 } else { 0 };
            func[idx] = true;
        }
    }
}

fn apply_format_bits(grid: &mut [u8], func: &mut [bool], size: usize, mask: u8) {
    let bits = format_bits_m(mask);
    for i in 0..15 {
        let dark = ((bits >> i) & 1) as u8;
        // First copy (around top-left finder)
        let (r1, c1) = match i {
            0..=5 => (8, i),
            6 => (8, 7),
            7 => (8, 8),
            8 => (7, 8),
            _ => (14 - i, 8),
        };
        grid[r1 * size + c1] = dark;
        func[r1 * size + c1] = true;

        // Second copy (bottom-left and top-right)
        let (r2, c2) = if i < 8 {
            (size - 1 - i, 8)
        } else {
            (8, size - 15 + i)
        };
        grid[r2 * size + c2] = dark;
        func[r2 * size + c2] = true;
    }
}

#[inline]
fn mask_bit(mask: u8, r: usize, c: usize) -> bool {
    match mask {
        0 => (r + c) % 2 == 0,
        1 => r % 2 == 0,
        2 => c % 3 == 0,
        3 => (r + c) % 3 == 0,
        4 => ((r / 2) + (c / 3)) % 2 == 0,
        5 => ((r * c) % 2) + ((r * c) % 3) == 0,
        6 => (((r * c) % 2) + ((r * c) % 3)) % 2 == 0,
        _ => (((r + c) % 2) + ((r * c) % 3)) % 2 == 0,
    }
}

fn penalty_score(grid: &[u8], size: usize) -> u32 {
    let mut score = 0u32;
    // Rule 1: adjacent modules in row/column
    for r in 0..size {
        let mut run = 1u32;
        for c in 1..size {
            if grid[r * size + c] == grid[r * size + c - 1] {
                run += 1;
                if run == 5 {
                    score += 3;
                } else if run > 5 {
                    score += 1;
                }
            } else {
                run = 1;
            }
        }
    }
    for c in 0..size {
        let mut run = 1u32;
        for r in 1..size {
            if grid[r * size + c] == grid[(r - 1) * size + c] {
                run += 1;
                if run == 5 {
                    score += 3;
                } else if run > 5 {
                    score += 1;
                }
            } else {
                run = 1;
            }
        }
    }
    // Rule 2: 2x2 blocks
    for r in 0..size - 1 {
        for c in 0..size - 1 {
            let v = grid[r * size + c];
            if v == grid[r * size + c + 1]
                && v == grid[(r + 1) * size + c]
                && v == grid[(r + 1) * size + c + 1]
            {
                score += 3;
            }
        }
    }
    score
}

/// Encodes UTF-8 [text] into a QR Code matrix `(size, modules)` where each
/// entry in `modules` is `1` (dark) or `0` (light), row-major (`size * size`).
pub fn encode_qr(text: &str) -> Result<(usize, Vec<u8>), String> {
    let bytes = text.as_bytes();
    // 4-bit mode + 8-bit count = 12 bits -> 2 bytes overhead
    let spec = SPECS_M
        .iter()
        .find(|s| bytes.len() + 2 <= s.total_data_bytes)
        .ok_or_else(|| format!("QR payload too long ({} bytes)", bytes.len()))?;

    let size = spec.size;
    let mut base_grid = vec![0u8; size * size];
    let mut func = vec![false; size * size];

    place_finder(&mut base_grid, &mut func, size, 0, 0);
    place_finder(&mut base_grid, &mut func, size, 0, size - 7);
    place_finder(&mut base_grid, &mut func, size, size - 7, 0);

    // Timing patterns
    for i in 8..size - 8 {
        let dark = if i % 2 == 0 { 1 } else { 0 };
        base_grid[6 * size + i] = dark;
        func[6 * size + i] = true;
        base_grid[i * size + 6] = dark;
        func[i * size + 6] = true;
    }

    // Alignment patterns
    for &r in spec.align_pos {
        for &c in spec.align_pos {
            if !func[r * size + c] {
                place_alignment(&mut base_grid, &mut func, size, r, c);
            }
        }
    }

    // Dark module
    let dark_r = 4 * spec.version + 9;
    base_grid[dark_r * size + 8] = 1;
    func[dark_r * size + 8] = true;

    // Reserve format info cells before placing data
    apply_format_bits(&mut base_grid, &mut func, size, 0);

    let data = encode_data_codewords(bytes, spec);
    let codewords = interleave_blocks(&data, spec);

    // Place data bits in zigzag columns right-to-left
    let mut bit_idx = 0usize;
    let total_bits = codewords.len() * 8;
    let mut right = (size as i32) - 1;
    while right >= 1 {
        if right == 6 {
            right -= 1;
        }
        let upward = ((size as i32 - 1 - right) / 2) % 2 == 0;
        for step in 0..size {
            let r = if upward { size - 1 - step } else { step };
            for dx in 0..2 {
                let c = (right - dx) as usize;
                let idx = r * size + c;
                if func[idx] {
                    continue;
                }
                let bit = if bit_idx < total_bits {
                    (codewords[bit_idx / 8] >> (7 - (bit_idx % 8))) & 1
                } else {
                    0
                };
                base_grid[idx] = bit;
                bit_idx += 1;
            }
        }
        right -= 2;
    }

    // Select lowest-penalty mask
    let mut best_mask = 0u8;
    let mut best_score = u32::MAX;
    let mut best_grid = Vec::new();
    for mask in 0..8u8 {
        let mut candidate = base_grid.clone();
        for r in 0..size {
            for c in 0..size {
                let idx = r * size + c;
                if !func[idx] && mask_bit(mask, r, c) {
                    candidate[idx] ^= 1;
                }
            }
        }
        apply_format_bits(&mut candidate, &mut func, size, mask);
        let score = penalty_score(&candidate, size);
        if score < best_score {
            best_score = score;
            best_mask = mask;
            best_grid = candidate;
        }
    }
    let _ = best_mask;
    Ok((size, best_grid))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_spotify_pair_url() {
        let (size, modules) = encode_qr("https://spotify.com/pair?code=3DNEW4").unwrap();
        assert_eq!(size, 29); // Version 3 (36 bytes + 2 <= 44)
        assert_eq!(modules.len(), size * size);
        // Top-left finder corners are dark
        assert_eq!(modules[0], 1);
        assert_eq!(modules[6], 1);
        assert_eq!(modules[6 * size], 1);
        assert_eq!(modules[3 * size + 3], 1);
    }
}
