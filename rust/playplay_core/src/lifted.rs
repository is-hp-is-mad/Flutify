//! 100% pure-Rust static lifted execution engine (zero DLL, zero Unicorn, zero C compiler, zero external files).
//! Embeds a compressed instruction/data snapshot (PPL1) targeting Windows/Linux/macOS/HarmonyOS/Android/iOS/WASM.

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};

use crate::{PlayPlayError, Result};

static EMBEDDED_PPL1_Z: &[u8] = include_bytes!("../../assets/playplay_lifted.bin.z");

const IMG_BASE: u64 = 0x180000000;
const IMG_LIMIT: u64 = 0x182900000;
const PE_NPAGES: usize = 0x2900;

const STACK_BASE: u64 = 0x10000000;
const STACK_SIZE: usize = 0x200000;
const RET_ADDR: u64 = 0x20000000;
const BUF_BASE: u64 = 0x30000000;
const BUF_SIZE: usize = 0x10000;
const TEB_BASE: u64 = 0x40000000;
const TEB_SIZE: usize = 0x10000;
const HEAP_BASE: u64 = 0x50000000;
const HEAP_SIZE: usize = 0x400000;
const STUBS_BASE: u64 = 0x60000000;
const AUDIO_OUT: u64 = 0x71000000;
const AUDIO_SIZE: usize = 0x1000;

const R_RAX: usize = 0;
const R_RCX: usize = 1;
const R_RDX: usize = 2;
const R_RSP: usize = 4;
const R_RSI: usize = 6;
const R_RDI: usize = 7;

const FL_CF: u64 = 1 << 0;
const FL_PF: u64 = 1 << 2;
const FL_ZF: u64 = 1 << 6;
const FL_SF: u64 = 1 << 7;
const FL_OF: u64 = 1 << 11;

#[derive(Clone, Copy)]
struct LiftedOp {
    otype: u8,
    reg: u8,
    rkind: u8,
    base: u8,
    idx: u8,
    scale_seg: u8,
    imm: i64,
}

#[derive(Clone, Copy)]
struct LiftedInsn {
    rva: u32,
    op: u8,
    size: u8,
    len: u8,
    tgt_idx: i32,
    next_idx: i32,
    o0: LiftedOp,
    o1: LiftedOp,
    o2: LiftedOp,
}

// Op IDs matching lift_to_c.py verbatim
const OP_NOP: u8 = 0;
const OP_MOV: u8 = 1;
const OP_MOVZX: u8 = 2;
const OP_MOVSX: u8 = 3;
const OP_MOVSXD: u8 = 4;
const OP_CDQE: u8 = 5;
const OP_LEA: u8 = 6;
const OP_XCHG: u8 = 7;
const OP_PUSH: u8 = 8;
const OP_POP: u8 = 9;
const OP_PUSHFQ: u8 = 10;
const OP_POPFQ: u8 = 11;
const OP_ADD: u8 = 12;
const OP_SUB: u8 = 13;
const OP_ADC: u8 = 14;
const OP_SBB: u8 = 15;
const OP_INC: u8 = 16;
const OP_DEC: u8 = 17;
const OP_NEG: u8 = 18;
const OP_NOT: u8 = 19;
const OP_IMUL: u8 = 20;
const OP_XOR: u8 = 21;
const OP_AND: u8 = 22;
const OP_OR: u8 = 23;
const OP_SHL: u8 = 24;
const OP_SHR: u8 = 25;
const OP_SAR: u8 = 26;
const OP_ROL: u8 = 27;
const OP_ROR: u8 = 28;
const OP_BT: u8 = 29;
const OP_CMP: u8 = 30;
const OP_TEST: u8 = 31;
const OP_CMPXCHG: u8 = 32;
const OP_JMP: u8 = 33;
const OP_CALL: u8 = 34;
const OP_RET: u8 = 35;
const OP_JE: u8 = 36;
const OP_JNE: u8 = 37;
const OP_JA: u8 = 38;
const OP_JAE: u8 = 39;
const OP_JB: u8 = 40;
const OP_JBE: u8 = 41;
const OP_JG: u8 = 42;
const OP_JGE: u8 = 43;
const OP_JL: u8 = 44;
const OP_JLE: u8 = 45;
const OP_JS: u8 = 46;
const OP_JNS: u8 = 47;
const OP_JP: u8 = 48;
const OP_JNP: u8 = 49;
const OP_CMOVE: u8 = 50;
const OP_CMOVNE: u8 = 51;
const OP_CMOVB: u8 = 52;
const OP_CMOVBE: u8 = 53;
const OP_CMOVA: u8 = 54;
const OP_CMOVAE: u8 = 55;
const OP_CMOVS: u8 = 56;
const OP_CMOVNS: u8 = 57;
const OP_CMOVL: u8 = 58;
const OP_CMOVLE: u8 = 59;
const OP_CMOVG: u8 = 60;
const OP_CMOVGE: u8 = 61;
const OP_SETE: u8 = 62;
const OP_SETNE: u8 = 63;
const OP_SETB: u8 = 64;
const OP_SETBE: u8 = 65;
const OP_SETA: u8 = 66;
const OP_SETAE: u8 = 67;
const OP_SETS: u8 = 68;
const OP_SETNS: u8 = 69;
const OP_MOVDQU: u8 = 70;
const OP_MOVQ: u8 = 71;
const OP_MOVD: u8 = 72;
const OP_PSRLDQ: u8 = 73;
const OP_XORPS: u8 = 74;

struct LiftedVm {
    gpr: [u64; 16],
    xmm: [[u64; 2]; 16],
    rflags: u64,
    gs_base: u64,
    heap_ptr: u64,
    rsp0: u64,
    frame_rsp: u64,
    rng_state: u64,

    insns: Vec<LiftedInsn>,
    ht_mask: usize,
    ht_keys: Vec<u32>,
    ht_vals: Vec<i32>,

    pe_page_off: Vec<u32>, // u32::MAX = unmapped, else byte offset in pe_backing
    pe_backing: Vec<u8>,
    stack_mem: Vec<u8>,
    buf_mem: Vec<u8>,
    teb_mem: Vec<u8>,
    heap_mem: Vec<u8>,
    audio_mem: Vec<u8>,

    wasm_init_400: [u8; 0xF0],
    wasm_init_4f0: [u8; 0x74],
    wasm_mem2_init: [u8; 0x400],
}

#[inline]
fn r_u32(b: &[u8], p: usize) -> u32 {
    u32::from_le_bytes(b[p..p + 4].try_into().unwrap())
}
#[inline]
fn r_i32(b: &[u8], p: usize) -> i32 {
    i32::from_le_bytes(b[p..p + 4].try_into().unwrap())
}
#[inline]
fn r_i64(b: &[u8], p: usize) -> i64 {
    i64::from_le_bytes(b[p..p + 8].try_into().unwrap())
}

#[inline]
fn mask_sz(v: u64, sz: u8) -> u64 {
    match sz {
        1 => v & 0xFF,
        2 => v & 0xFFFF,
        4 => v & 0xFFFF_FFFF,
        _ => v,
    }
}

#[inline]
fn sign_bit(sz: u8) -> u64 {
    1u64 << (sz as u32 * 8 - 1)
}

#[inline]
fn sext_sz(v: u64, sz: u8) -> i64 {
    match sz {
        1 => (v as u8 as i8) as i64,
        2 => (v as u16 as i16) as i64,
        4 => (v as u32 as i32) as i64,
        _ => v as i64,
    }
}

#[inline]
fn parity_flag(mut b: u8) -> u64 {
    b ^= b >> 4;
    b ^= b >> 2;
    b ^= b >> 1;
    if (b & 1) == 0 { FL_PF } else { 0 }
}

impl LiftedVm {
    fn new() -> Result<Self> {
        let raw = miniz_oxide::inflate::decompress_to_vec_zlib(EMBEDDED_PPL1_Z)
            .map_err(|e| PlayPlayError::Vm(format!("zlib inflate failed: {e:?}")))?;
        if raw.len() < 16 || &raw[0..4] != b"PPL1" {
            return Err(PlayPlayError::Vm("invalid PPL1 header".into()));
        }
        let icnt = r_u32(&raw, 4) as usize;
        let pcnt = r_u32(&raw, 8) as usize;
        let iat_cnt = r_u32(&raw, 12) as usize;

        let mut pos = 16usize;
        let mut insns = Vec::with_capacity(icnt);
        for _ in 0..icnt {
            let rva = r_u32(&raw, pos);
            let op = raw[pos + 4];
            let size = raw[pos + 5];
            let len = raw[pos + 6];
            let tgt_idx = r_i32(&raw, pos + 8);
            let next_idx = r_i32(&raw, pos + 12);
            pos += 16;
            let mut ops = [LiftedOp { otype: 0, reg: 0, rkind: 0, base: 0, idx: 0, scale_seg: 0, imm: 0 }; 3];
            for o in &mut ops {
                o.otype = raw[pos];
                o.reg = raw[pos + 1];
                o.rkind = raw[pos + 2];
                o.base = raw[pos + 3];
                o.idx = raw[pos + 4];
                o.scale_seg = raw[pos + 5];
                o.imm = r_i64(&raw, pos + 8);
                pos += 16;
            }
            insns.push(LiftedInsn { rva, op, size, len, tgt_idx, next_idx, o0: ops[0], o1: ops[1], o2: ops[2] });
        }

        let mut pe_page_off = vec![u32::MAX; PE_NPAGES];
        for i in 0..pcnt {
            let rva = r_u32(&raw, pos) as usize;
            pos += 4;
            let pg = rva >> 12;
            if pg < PE_NPAGES {
                pe_page_off[pg] = (i * 0x1000) as u32;
            }
        }
        let pe_backing = raw[pos..pos + pcnt * 0x1000].to_vec();
        pos += pcnt * 0x1000;

        let mut iats = Vec::with_capacity(iat_cnt);
        for _ in 0..iat_cnt {
            iats.push((r_u32(&raw, pos), r_u32(&raw, pos + 4)));
            pos += 8;
        }

        // Open-addressed hash table: rva -> insn index
        let mut cap = 16384usize;
        while cap < icnt * 2 {
            cap <<= 1;
        }
        let ht_mask = cap - 1;
        let mut ht_keys = vec![0u32; cap];
        let mut ht_vals = vec![-1i32; cap];
        for (i, ins) in insns.iter().enumerate() {
            let mut h = (ins.rva.wrapping_mul(2654435761) as usize) & ht_mask;
            while ht_vals[h] != -1 {
                h = (h + 1) & ht_mask;
            }
            ht_keys[h] = ins.rva;
            ht_vals[h] = i as i32;
        }

        let rsp0 = STACK_BASE + 0x180000;
        let mut vm = Self {
            gpr: [0; 16],
            xmm: [[0; 2]; 16],
            rflags: 0,
            gs_base: TEB_BASE,
            heap_ptr: HEAP_BASE + 0x40000,
            rsp0,
            frame_rsp: rsp0 - 0x1F8,
            rng_state: 0x9E37_79B9_7F4A_7C15,
            insns,
            ht_mask,
            ht_keys,
            ht_vals,
            pe_page_off,
            pe_backing,
            stack_mem: vec![0; STACK_SIZE],
            buf_mem: vec![0; BUF_SIZE],
            teb_mem: vec![0; TEB_SIZE],
            heap_mem: vec![0; HEAP_SIZE],
            audio_mem: vec![0; AUDIO_SIZE],
            wasm_init_400: [0; 0xF0],
            wasm_init_4f0: [0; 0x74],
            wasm_mem2_init: [0; 0x400],
        };

        // TEB / PEB / TLS
        vm.write_u(TEB_BASE + 0x30, TEB_BASE, 8);
        vm.write_u(TEB_BASE + 0x58, TEB_BASE + 0x8000, 8);
        vm.write_u(TEB_BASE + 0x60, TEB_BASE + 0x4000, 8);
        vm.write_u(TEB_BASE + 0x08, STACK_BASE + STACK_SIZE as u64, 8);
        vm.write_u(TEB_BASE + 0x10, STACK_BASE, 8);
        vm.write_u(TEB_BASE + 0x8000, TEB_BASE + 0x9000, 8);

        for (rva, sid) in iats {
            vm.write_u(IMG_BASE + rva as u64, STUBS_BASE + (sid as u64) * 4, 8);
        }
        vm.write_u(IMG_BASE + 0x2662000, 0x2B992DDFA232, 8);

        let mut w400 = [0u8; 0xF0];
        let mut w4f0 = [0u8; 0x74];
        let mut wm2 = [0u8; 0x400];
        vm.read_bytes(IMG_BASE + 0x19687D0, &mut w400);
        vm.read_bytes(IMG_BASE + 0x19688C0, &mut w4f0);
        vm.read_bytes(IMG_BASE + 0x1AA2060, &mut wm2);
        vm.wasm_init_400 = w400;
        vm.wasm_init_4f0 = w4f0;
        vm.wasm_mem2_init = wm2;
        vm.write_u(IMG_BASE + 0x273ACA0, HEAP_BASE + 0x10000, 8);
        vm.write_u(IMG_BASE + 0x274A7F0, HEAP_BASE + 0x28000, 8);

        // Init 0x41afe4 (ctx)
        const TBL: [(u64, u64); 10] = [
            (0x00, 0x1968C88), (0x08, 0x1957A40), (0x18, 0x1968938), (0x28, 0x19589C0),
            (0x38, 0x1968A50), (0x48, 0x1968B68), (0x58, 0x1958D10), (0x68, 0x1958E28),
            (0x78, 0x1958F40), (0x88, 0x1959058),
        ];
        for (off, rva) in TBL {
            vm.write_u(BUF_BASE + 0x200 + off, IMG_BASE + rva, 8);
        }
        vm.write_u(rsp0, RET_ADDR, 8);
        vm.gpr[R_RSP] = rsp0;
        vm.gpr[R_RCX] = BUF_BASE;
        vm.gpr[R_RDX] = BUF_BASE + 0x200;
        vm.gpr[8] = 1;
        vm.run(IMG_BASE + 0x41AFE4, 5_000_000)?;
        Ok(vm)
    }

    #[inline]
    fn ht_lookup(&self, rva: u32) -> i32 {
        let mut h = (rva.wrapping_mul(2654435761) as usize) & self.ht_mask;
        while self.ht_vals[h] != -1 {
            if self.ht_keys[h] == rva {
                return self.ht_vals[h];
            }
            h = (h + 1) & self.ht_mask;
        }
        -1
    }

    #[inline]
    fn mem_slice(&self, addr: u64, sz: usize) -> Option<&[u8]> {
        if addr >= STACK_BASE && addr + sz as u64 <= STACK_BASE + STACK_SIZE as u64 {
            let o = (addr - STACK_BASE) as usize;
            return Some(&self.stack_mem[o..o + sz]);
        }
        if addr >= HEAP_BASE && addr + sz as u64 <= HEAP_BASE + HEAP_SIZE as u64 {
            let o = (addr - HEAP_BASE) as usize;
            return Some(&self.heap_mem[o..o + sz]);
        }
        if addr >= IMG_BASE && addr < IMG_LIMIT {
            let pg = ((addr - IMG_BASE) >> 12) as usize;
            let off = (addr & 0xFFF) as usize;
            if off + sz <= 0x1000 && pg < PE_NPAGES {
                let base = self.pe_page_off[pg];
                if base != u32::MAX {
                    let s = base as usize + off;
                    return Some(&self.pe_backing[s..s + sz]);
                }
            }
            return None;
        }
        if addr >= BUF_BASE && addr + sz as u64 <= BUF_BASE + BUF_SIZE as u64 {
            let o = (addr - BUF_BASE) as usize;
            return Some(&self.buf_mem[o..o + sz]);
        }
        if addr >= TEB_BASE && addr + sz as u64 <= TEB_BASE + TEB_SIZE as u64 {
            let o = (addr - TEB_BASE) as usize;
            return Some(&self.teb_mem[o..o + sz]);
        }
        if addr >= AUDIO_OUT && addr + sz as u64 <= AUDIO_OUT + AUDIO_SIZE as u64 {
            let o = (addr - AUDIO_OUT) as usize;
            return Some(&self.audio_mem[o..o + sz]);
        }
        None
    }

    #[inline]
    fn mem_slice_mut(&mut self, addr: u64, sz: usize) -> Option<&mut [u8]> {
        if addr >= STACK_BASE && addr + sz as u64 <= STACK_BASE + STACK_SIZE as u64 {
            let o = (addr - STACK_BASE) as usize;
            return Some(&mut self.stack_mem[o..o + sz]);
        }
        if addr >= HEAP_BASE && addr + sz as u64 <= HEAP_BASE + HEAP_SIZE as u64 {
            let o = (addr - HEAP_BASE) as usize;
            return Some(&mut self.heap_mem[o..o + sz]);
        }
        if addr >= IMG_BASE && addr < IMG_LIMIT {
            let pg = ((addr - IMG_BASE) >> 12) as usize;
            let off = (addr & 0xFFF) as usize;
            if off + sz <= 0x1000 && pg < PE_NPAGES {
                let base = self.pe_page_off[pg];
                if base != u32::MAX {
                    let s = base as usize + off;
                    return Some(&mut self.pe_backing[s..s + sz]);
                }
            }
            return None;
        }
        if addr >= BUF_BASE && addr + sz as u64 <= BUF_BASE + BUF_SIZE as u64 {
            let o = (addr - BUF_BASE) as usize;
            return Some(&mut self.buf_mem[o..o + sz]);
        }
        if addr >= TEB_BASE && addr + sz as u64 <= TEB_BASE + TEB_SIZE as u64 {
            let o = (addr - TEB_BASE) as usize;
            return Some(&mut self.teb_mem[o..o + sz]);
        }
        if addr >= AUDIO_OUT && addr + sz as u64 <= AUDIO_OUT + AUDIO_SIZE as u64 {
            let o = (addr - AUDIO_OUT) as usize;
            return Some(&mut self.audio_mem[o..o + sz]);
        }
        None
    }

    fn read_bytes(&self, addr: u64, dst: &mut [u8]) {
        if let Some(s) = self.mem_slice(addr, dst.len()) {
            dst.copy_from_slice(s);
            return;
        }
        for (i, b) in dst.iter_mut().enumerate() {
            *b = self.mem_slice(addr + i as u64, 1).map(|s| s[0]).unwrap_or(0);
        }
    }

    fn write_bytes(&mut self, addr: u64, src: &[u8]) {
        if let Some(s) = self.mem_slice_mut(addr, src.len()) {
            s.copy_from_slice(src);
            return;
        }
        for (i, &b) in src.iter().enumerate() {
            if let Some(s) = self.mem_slice_mut(addr + i as u64, 1) {
                s[0] = b;
            }
        }
    }

    #[inline]
    fn read_u(&self, addr: u64, sz: u8) -> u64 {
        let mut buf = [0u8; 8];
        self.read_bytes(addr, &mut buf[..sz as usize]);
        u64::from_le_bytes(buf)
    }

    #[inline]
    fn write_u(&mut self, addr: u64, v: u64, sz: u8) {
        let buf = v.to_le_bytes();
        self.write_bytes(addr, &buf[..sz as usize]);
    }

    #[inline]
    fn reg_read(&self, reg: u8, rkind: u8) -> u64 {
        let v = self.gpr[reg as usize];
        match rkind {
            0 => v,
            1 => v as u32 as u64,
            2 => v as u16 as u64,
            3 => v as u8 as u64,
            4 => (v >> 8) & 0xFF,
            _ => v,
        }
    }

    #[inline]
    fn reg_write(&mut self, reg: u8, rkind: u8, v: u64) {
        let g = &mut self.gpr[reg as usize];
        match rkind {
            0 => *g = v,
            1 => *g = v as u32 as u64,
            2 => *g = (*g & !0xFFFF) | (v & 0xFFFF),
            3 => *g = (*g & !0xFF) | (v & 0xFF),
            4 => *g = (*g & !0xFF00) | ((v & 0xFF) << 8),
            _ => {}
        }
    }

    #[inline]
    fn calc_ea(&self, o: &LiftedOp, next_rip: u64) -> u64 {
        let mut a = o.imm as u64;
        if o.base == 254 {
            a = a.wrapping_add(next_rip);
        } else if o.base != 255 {
            a = a.wrapping_add(self.gpr[o.base as usize]);
        }
        if o.idx != 255 {
            a = a.wrapping_add(self.gpr[o.idx as usize].wrapping_mul((o.scale_seg & 0xF) as u64));
        }
        if (o.scale_seg & 0x10) != 0 {
            a = a.wrapping_add(self.gs_base);
        }
        a
    }

    #[inline]
    fn op_read(&self, o: &LiftedOp, next_rip: u64) -> u64 {
        match o.otype {
            1 => self.reg_read(o.reg, o.rkind),
            2 => o.imm as u64,
            3 => self.read_u(self.calc_ea(o, next_rip), o.reg),
            _ => 0,
        }
    }

    #[inline]
    fn op_write(&mut self, o: &LiftedOp, next_rip: u64, v: u64) {
        match o.otype {
            1 => self.reg_write(o.reg, o.rkind, v),
            3 => {
                let ea = self.calc_ea(o, next_rip);
                self.write_u(ea, v, o.reg);
            }
            _ => {}
        }
    }

    #[inline]
    fn set_szp(&mut self, r: u64, sz: u8) {
        let r = mask_sz(r, sz);
        let mut f = self.rflags & !(FL_ZF | FL_SF | FL_PF);
        if r == 0 { f |= FL_ZF; }
        if (r & sign_bit(sz)) != 0 { f |= FL_SF; }
        f |= parity_flag(r as u8);
        self.rflags = f;
    }

    #[inline]
    fn set_flags_logic(&mut self, r: u64, sz: u8) {
        self.rflags &= !(FL_CF | FL_OF);
        self.set_szp(r, sz);
    }

    #[inline]
    fn do_add(&mut self, a: u64, b: u64, cin: u64, sz: u8, upd_cf: bool) -> u64 {
        let a = mask_sz(a, sz);
        let b = mask_sz(b, sz);
        let r = mask_sz(a.wrapping_add(b).wrapping_add(cin), sz);
        let sb = sign_bit(sz);
        let cf = if r < a || (cin != 0 && r == a) { FL_CF } else { 0 };
        let of = if ((!(a ^ b)) & (a ^ r) & sb) != 0 { FL_OF } else { 0 };
        if upd_cf {
            self.rflags = (self.rflags & !(FL_CF | FL_OF)) | cf | of;
        } else {
            self.rflags = (self.rflags & !FL_OF) | of;
        }
        self.set_szp(r, sz);
        r
    }

    #[inline]
    fn do_sub(&mut self, a: u64, b: u64, bin: u64, sz: u8, upd_cf: bool) -> u64 {
        let a = mask_sz(a, sz);
        let b = mask_sz(b, sz);
        let r = mask_sz(a.wrapping_sub(b).wrapping_sub(bin), sz);
        let sb = sign_bit(sz);
        let cf = if a < b || (bin != 0 && a == b) { FL_CF } else { 0 };
        let of = if ((a ^ b) & (a ^ r) & sb) != 0 { FL_OF } else { 0 };
        if upd_cf {
            self.rflags = (self.rflags & !(FL_CF | FL_OF)) | cf | of;
        } else {
            self.rflags = (self.rflags & !FL_OF) | of;
        }
        self.set_szp(r, sz);
        r
    }

    fn handle_api_stub(&mut self, sid: u32) {
        let rax = match sid {
            1 => {
                let rdx = self.gpr[R_RDX];
                let r8 = self.gpr[8];
                let res = self.heap_ptr;
                self.heap_ptr = (res + r8 + 0x1F) & !0x1F;
                if (rdx & 8) != 0 {
                    if let Some(s) = self.mem_slice_mut(res, r8 as usize) {
                        s.fill(0);
                    }
                }
                res
            }
            2 => 1,
            3 => self.gpr[R_RCX],
            4 => 0x7000_0000,
            5 => STUBS_BASE + 6 * 4,
            6 => {
                let p = self.gpr[R_RCX];
                let n = self.gpr[R_RDX];
                for i in 0..n {
                    self.rng_state ^= self.rng_state << 13;
                    self.rng_state ^= self.rng_state >> 7;
                    self.rng_state ^= self.rng_state << 17;
                    let b = (self.rng_state & 0xFF) as u8;
                    self.write_bytes(p + i, &[b]);
                }
                1
            }
            _ => 0,
        };
        self.gpr[R_RAX] = rax;
    }

    fn run(&mut self, start_rip: u64, max_steps: u64) -> Result<()> {
        let mut rip = start_rip;
        let mut idx = if (IMG_BASE..IMG_LIMIT).contains(&rip) {
            self.ht_lookup((rip - IMG_BASE) as u32)
        } else {
            -1
        };

        for _ in 0..max_steps {
            if rip == RET_ADDR {
                return Ok(());
            }
            if (STUBS_BASE..STUBS_BASE + 28).contains(&rip) {
                self.handle_api_stub(((rip - STUBS_BASE) / 4) as u32);
                rip = self.read_u(self.gpr[R_RSP], 8);
                self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_add(8);
                idx = if (IMG_BASE..IMG_LIMIT).contains(&rip) {
                    self.ht_lookup((rip - IMG_BASE) as u32)
                } else {
                    -1
                };
                continue;
            }
            if rip == IMG_BASE + 0x18138D8 {
                let mut exc = [0u8; 16];
                self.read_bytes(self.gpr[R_RCX], &mut exc);
                let mut ret_rva = 0u32;
                let mut off = 0u64;
                while off <= self.frame_rsp.saturating_sub(self.gpr[R_RSP]) {
                    let val = self.read_u(self.gpr[R_RSP] + off, 8);
                    if val >= IMG_BASE + 0x41CF18 && val < IMG_BASE + 0x41DCC8 {
                        ret_rva = (val - IMG_BASE) as u32;
                        break;
                    }
                    off += 8;
                }
                let ns: u32 = match ret_rva {
                    0x41D60E => 1,
                    0x41DC82 => 2,
                    0x41DC2C => 3,
                    0x41DBD6 => 4,
                    0x41D670 => 5,
                    0x41D6C8 => 6,
                    _ => u32::MAX,
                };
                self.write_bytes(self.frame_rsp + 0x50, &exc);
                self.write_u(self.frame_rsp + 0x60, ns as u64, 4);
                self.gpr[R_RSP] = self.frame_rsp;
                rip = IMG_BASE + 0x41DCA6;
                idx = self.ht_lookup(0x41DCA6);
                continue;
            }
            if rip == IMG_BASE + 0x42892E {
                self.gpr[R_RDI] = self.gpr[R_RSI] & 0xFFFF_FFFF;
            }
            if idx < 0 {
                return Err(PlayPlayError::Vm(format!(
                    "missing lifted instruction at RIP=0x{rip:x}"
                )));
            }

            let ins = self.insns[idx as usize];
            let next_rip = rip.wrapping_add(ins.len as u64);
            let next_idx = ins.next_idx;
            let sz = ins.size;
            let f = self.rflags;

            match ins.op {
                OP_NOP => {}
                OP_MOV | OP_MOVZX => {
                    let v = self.op_read(&ins.o1, next_rip);
                    self.op_write(&ins.o0, next_rip, v);
                }
                OP_MOVSX | OP_MOVSXD => {
                    let s1 = if ins.o1.otype == 3 {
                        ins.o1.reg
                    } else {
                        match ins.o1.rkind {
                            3 | 4 => 1,
                            2 => 2,
                            1 => 4,
                            _ => 8,
                        }
                    };
                    let v = sext_sz(self.op_read(&ins.o1, next_rip), s1) as u64;
                    self.op_write(&ins.o0, next_rip, v);
                }
                OP_CDQE => {
                    self.gpr[R_RAX] = (self.gpr[R_RAX] as u32 as i32 as i64) as u64;
                }
                OP_LEA => {
                    let ea = self.calc_ea(&ins.o1, next_rip);
                    self.op_write(&ins.o0, next_rip, ea);
                }
                OP_XCHG => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let b = self.op_read(&ins.o1, next_rip);
                    self.op_write(&ins.o0, next_rip, b);
                    self.op_write(&ins.o1, next_rip, a);
                }
                OP_PUSH => {
                    let psz = if sz == 2 { 2 } else { 8 };
                    let v = if ins.o0.otype == 2 {
                        ins.o0.imm as u64
                    } else {
                        self.op_read(&ins.o0, next_rip)
                    };
                    self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_sub(psz as u64);
                    self.write_u(self.gpr[R_RSP], v, psz);
                }
                OP_POP => {
                    let psz = if sz == 2 { 2 } else { 8 };
                    let v = self.read_u(self.gpr[R_RSP], psz);
                    self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_add(psz as u64);
                    self.op_write(&ins.o0, next_rip, v);
                }
                OP_PUSHFQ => {
                    self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_sub(8);
                    self.write_u(self.gpr[R_RSP], self.rflags | 0x202, 8);
                }
                OP_POPFQ => {
                    self.rflags = self.read_u(self.gpr[R_RSP], 8) & (FL_CF | FL_PF | FL_ZF | FL_SF | FL_OF);
                    self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_add(8);
                }
                OP_ADD => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let b = self.op_read(&ins.o1, next_rip);
                    let r = self.do_add(a, b, 0, sz, true);
                    self.op_write(&ins.o0, next_rip, r);
                }
                OP_ADC => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let b = self.op_read(&ins.o1, next_rip);
                    let r = self.do_add(a, b, u64::from((f & FL_CF) != 0), sz, true);
                    self.op_write(&ins.o0, next_rip, r);
                }
                OP_SUB => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let b = self.op_read(&ins.o1, next_rip);
                    let r = self.do_sub(a, b, 0, sz, true);
                    self.op_write(&ins.o0, next_rip, r);
                }
                OP_SBB => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let b = self.op_read(&ins.o1, next_rip);
                    let r = self.do_sub(a, b, u64::from((f & FL_CF) != 0), sz, true);
                    self.op_write(&ins.o0, next_rip, r);
                }
                OP_INC => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let r = self.do_add(a, 1, 0, sz, false);
                    self.op_write(&ins.o0, next_rip, r);
                }
                OP_DEC => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let r = self.do_sub(a, 1, 0, sz, false);
                    self.op_write(&ins.o0, next_rip, r);
                }
                OP_NEG => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let r = self.do_sub(0, a, 0, sz, true);
                    self.rflags = (self.rflags & !FL_CF) | if mask_sz(a, sz) != 0 { FL_CF } else { 0 };
                    self.op_write(&ins.o0, next_rip, r);
                }
                OP_NOT => {
                    let a = self.op_read(&ins.o0, next_rip);
                    self.op_write(&ins.o0, next_rip, !a);
                }
                OP_IMUL => {
                    if ins.o2.otype != 0 {
                        let a = sext_sz(self.op_read(&ins.o1, next_rip), sz);
                        let r = a.wrapping_mul(ins.o2.imm);
                        self.op_write(&ins.o0, next_rip, r as u64);
                    } else if ins.o1.otype != 0 {
                        let a = sext_sz(self.op_read(&ins.o0, next_rip), sz);
                        let b = sext_sz(self.op_read(&ins.o1, next_rip), sz);
                        self.op_write(&ins.o0, next_rip, a.wrapping_mul(b) as u64);
                    } else {
                        let rk = if sz == 8 { 0 } else if sz == 4 { 1 } else { 2 };
                        let a = sext_sz(self.reg_read(R_RAX as u8, rk), sz) as i128;
                        let b = sext_sz(self.op_read(&ins.o0, next_rip), sz) as i128;
                        let r = a.wrapping_mul(b);
                        if sz == 8 {
                            self.gpr[R_RAX] = r as u64;
                            self.gpr[R_RDX] = ((r as u128) >> 64) as u64;
                        } else if sz == 4 {
                            self.gpr[R_RAX] = r as u32 as u64;
                            self.gpr[R_RDX] = ((r as u64) >> 32) as u32 as u64;
                        }
                    }
                }
                OP_XOR => {
                    let r = self.op_read(&ins.o0, next_rip) ^ self.op_read(&ins.o1, next_rip);
                    self.op_write(&ins.o0, next_rip, r);
                    self.set_flags_logic(r, sz);
                }
                OP_AND => {
                    let r = self.op_read(&ins.o0, next_rip) & self.op_read(&ins.o1, next_rip);
                    self.op_write(&ins.o0, next_rip, r);
                    self.set_flags_logic(r, sz);
                }
                OP_OR => {
                    let r = self.op_read(&ins.o0, next_rip) | self.op_read(&ins.o1, next_rip);
                    self.op_write(&ins.o0, next_rip, r);
                    self.set_flags_logic(r, sz);
                }
                OP_SHL => {
                    let a = mask_sz(self.op_read(&ins.o0, next_rip), sz);
                    let c = (self.op_read(&ins.o1, next_rip) as u32) & if sz == 8 { 63 } else { 31 };
                    if c != 0 {
                        let bits = sz as u32 * 8;
                        let cf = if c <= bits && ((a >> (bits - c)) & 1) != 0 { FL_CF } else { 0 };
                        let r = if c < 64 { mask_sz(a << c, sz) } else { 0 };
                        let of = if ((r & sign_bit(sz)) != 0) ^ (cf != 0) { FL_OF } else { 0 };
                        self.rflags = (self.rflags & !(FL_CF | FL_OF)) | cf | of;
                        self.op_write(&ins.o0, next_rip, r);
                        self.set_szp(r, sz);
                    }
                }
                OP_SHR => {
                    let a = mask_sz(self.op_read(&ins.o0, next_rip), sz);
                    let c = (self.op_read(&ins.o1, next_rip) as u32) & if sz == 8 { 63 } else { 31 };
                    if c != 0 {
                        let cf = if ((a >> (c - 1)) & 1) != 0 { FL_CF } else { 0 };
                        let r = a >> c;
                        let of = if (a & sign_bit(sz)) != 0 { FL_OF } else { 0 };
                        self.rflags = (self.rflags & !(FL_CF | FL_OF)) | cf | of;
                        self.op_write(&ins.o0, next_rip, r);
                        self.set_szp(r, sz);
                    }
                }
                OP_SAR => {
                    let a = sext_sz(self.op_read(&ins.o0, next_rip), sz);
                    let c = (self.op_read(&ins.o1, next_rip) as u32) & if sz == 8 { 63 } else { 31 };
                    if c != 0 {
                        let cf = if (((a as u64) >> (c - 1)) & 1) != 0 { FL_CF } else { 0 };
                        let r = mask_sz((a >> c) as u64, sz);
                        self.rflags = (self.rflags & !(FL_CF | FL_OF)) | cf;
                        self.op_write(&ins.o0, next_rip, r);
                        self.set_szp(r, sz);
                    }
                }
                OP_ROL => {
                    let bits = sz as u32 * 8;
                    let a = mask_sz(self.op_read(&ins.o0, next_rip), sz);
                    let c = ((self.op_read(&ins.o1, next_rip) as u32) & if sz == 8 { 63 } else { 31 }) % bits;
                    if c != 0 {
                        let r = mask_sz((a << c) | (a >> (bits - c)), sz);
                        let cf = if (r & 1) != 0 { FL_CF } else { 0 };
                        let of = if ((r & sign_bit(sz)) != 0) ^ (cf != 0) { FL_OF } else { 0 };
                        self.rflags = (self.rflags & !(FL_CF | FL_OF)) | cf | of;
                        self.op_write(&ins.o0, next_rip, r);
                    }
                }
                OP_ROR => {
                    let bits = sz as u32 * 8;
                    let a = mask_sz(self.op_read(&ins.o0, next_rip), sz);
                    let c = ((self.op_read(&ins.o1, next_rip) as u32) & if sz == 8 { 63 } else { 31 }) % bits;
                    if c != 0 {
                        let r = mask_sz((a >> c) | (a << (bits - c)), sz);
                        let cf = if (r & sign_bit(sz)) != 0 { FL_CF } else { 0 };
                        let msb2 = ((r >> (bits - 2)) & 1) != 0;
                        let of = if (cf != 0) ^ msb2 { FL_OF } else { 0 };
                        self.rflags = (self.rflags & !(FL_CF | FL_OF)) | cf | of;
                        self.op_write(&ins.o0, next_rip, r);
                    }
                }
                OP_BT => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let b = self.op_read(&ins.o1, next_rip) & (sz as u64 * 8 - 1);
                    self.rflags = (self.rflags & !FL_CF) | if ((a >> b) & 1) != 0 { FL_CF } else { 0 };
                }
                OP_CMP => {
                    let a = self.op_read(&ins.o0, next_rip);
                    let b = self.op_read(&ins.o1, next_rip);
                    self.do_sub(a, b, 0, sz, true);
                }
                OP_TEST => {
                    let r = self.op_read(&ins.o0, next_rip) & self.op_read(&ins.o1, next_rip);
                    self.set_flags_logic(r, sz);
                }
                OP_CMPXCHG => {
                    let dst = self.op_read(&ins.o0, next_rip);
                    let src = self.op_read(&ins.o1, next_rip);
                    let acc = mask_sz(self.gpr[R_RAX], sz);
                    self.do_sub(acc, dst, 0, sz, true);
                    if acc == mask_sz(dst, sz) {
                        self.op_write(&ins.o0, next_rip, src);
                    } else {
                        let rk = match sz { 8 => 0, 4 => 1, 2 => 2, _ => 3 };
                        self.reg_write(R_RAX as u8, rk, dst);
                    }
                }
                OP_JMP => {
                    if ins.tgt_idx >= 0 {
                        rip = ins.o0.imm as u64;
                        idx = ins.tgt_idx;
                    } else {
                        rip = self.op_read(&ins.o0, next_rip);
                        idx = if (IMG_BASE..IMG_LIMIT).contains(&rip) { self.ht_lookup((rip - IMG_BASE) as u32) } else { -1 };
                    }
                    continue;
                }
                OP_CALL => {
                    self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_sub(8);
                    self.write_u(self.gpr[R_RSP], next_rip, 8);
                    if ins.tgt_idx >= 0 {
                        rip = ins.o0.imm as u64;
                        idx = ins.tgt_idx;
                    } else {
                        rip = self.op_read(&ins.o0, next_rip);
                        idx = if (IMG_BASE..IMG_LIMIT).contains(&rip) { self.ht_lookup((rip - IMG_BASE) as u32) } else { -1 };
                    }
                    continue;
                }
                OP_RET => {
                    rip = self.read_u(self.gpr[R_RSP], 8);
                    self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_add(8);
                    if ins.o0.otype == 2 {
                        self.gpr[R_RSP] = self.gpr[R_RSP].wrapping_add(ins.o0.imm as u64);
                    }
                    idx = if (IMG_BASE..IMG_LIMIT).contains(&rip) { self.ht_lookup((rip - IMG_BASE) as u32) } else { -1 };
                    continue;
                }
                OP_JE..=OP_JNP => {
                    let (zf, cf, sf, of, pf) = ((f & FL_ZF) != 0, (f & FL_CF) != 0, (f & FL_SF) != 0, (f & FL_OF) != 0, (f & FL_PF) != 0);
                    let taken = match ins.op {
                        OP_JE => zf, OP_JNE => !zf, OP_JA => !cf && !zf, OP_JAE => !cf,
                        OP_JB => cf, OP_JBE => cf || zf, OP_JG => !zf && (sf == of),
                        OP_JGE => sf == of, OP_JL => sf != of, OP_JLE => zf || (sf != of),
                        OP_JS => sf, OP_JNS => !sf, OP_JP => pf, OP_JNP => !pf,
                        _ => false,
                    };
                    if taken {
                        rip = ins.o0.imm as u64;
                        idx = if ins.tgt_idx >= 0 { ins.tgt_idx } else { self.ht_lookup((rip - IMG_BASE) as u32) };
                        continue;
                    }
                }
                OP_CMOVE..=OP_CMOVGE => {
                    let (zf, cf, sf, of) = ((f & FL_ZF) != 0, (f & FL_CF) != 0, (f & FL_SF) != 0, (f & FL_OF) != 0);
                    let cond = match ins.op {
                        OP_CMOVE => zf, OP_CMOVNE => !zf, OP_CMOVB => cf, OP_CMOVBE => cf || zf,
                        OP_CMOVA => !cf && !zf, OP_CMOVAE => !cf, OP_CMOVS => sf, OP_CMOVNS => !sf,
                        OP_CMOVL => sf != of, OP_CMOVLE => zf || (sf != of), OP_CMOVG => !zf && (sf == of),
                        OP_CMOVGE => sf == of,
                        _ => false,
                    };
                    if cond {
                        let v = self.op_read(&ins.o1, next_rip);
                        self.op_write(&ins.o0, next_rip, v);
                    } else if sz == 4 && ins.o0.otype == 1 {
                        self.gpr[ins.o0.reg as usize] &= 0xFFFF_FFFF;
                    }
                }
                OP_SETE..=OP_SETNS => {
                    let (zf, cf, sf) = ((f & FL_ZF) != 0, (f & FL_CF) != 0, (f & FL_SF) != 0);
                    let cond = match ins.op {
                        OP_SETE => zf, OP_SETNE => !zf, OP_SETB => cf, OP_SETBE => cf || zf,
                        OP_SETA => !cf && !zf, OP_SETAE => !cf, OP_SETS => sf, OP_SETNS => !sf,
                        _ => false,
                    };
                    self.op_write(&ins.o0, next_rip, u64::from(cond));
                }
                OP_MOVDQU => {
                    let mut v = [0u64; 2];
                    if ins.o1.otype == 1 {
                        v = self.xmm[ins.o1.reg as usize];
                    } else if ins.o1.otype == 3 {
                        let mut b = [0u8; 16];
                        self.read_bytes(self.calc_ea(&ins.o1, next_rip), &mut b);
                        v[0] = u64::from_le_bytes(b[0..8].try_into().unwrap());
                        v[1] = u64::from_le_bytes(b[8..16].try_into().unwrap());
                    }
                    if ins.o0.otype == 1 {
                        self.xmm[ins.o0.reg as usize] = v;
                    } else if ins.o0.otype == 3 {
                        let mut b = [0u8; 16];
                        b[0..8].copy_from_slice(&v[0].to_le_bytes());
                        b[8..16].copy_from_slice(&v[1].to_le_bytes());
                        let ea = self.calc_ea(&ins.o0, next_rip);
                        self.write_bytes(ea, &b);
                    }
                }
                OP_MOVQ => {
                    let v = if ins.o1.otype == 1 && ins.o1.rkind == 5 {
                        self.xmm[ins.o1.reg as usize][0]
                    } else {
                        self.op_read(&ins.o1, next_rip)
                    };
                    if ins.o0.otype == 1 && ins.o0.rkind == 5 {
                        self.xmm[ins.o0.reg as usize] = [v, 0];
                    } else {
                        self.op_write(&ins.o0, next_rip, v);
                    }
                }
                OP_MOVD => {
                    let v = if ins.o1.otype == 1 && ins.o1.rkind == 5 {
                        self.xmm[ins.o1.reg as usize][0] as u32 as u64
                    } else {
                        self.op_read(&ins.o1, next_rip) as u32 as u64
                    };
                    if ins.o0.otype == 1 && ins.o0.rkind == 5 {
                        self.xmm[ins.o0.reg as usize] = [v, 0];
                    } else {
                        self.op_write(&ins.o0, next_rip, v);
                    }
                }
                OP_PSRLDQ => {
                    let mut b = [0u8; 16];
                    b[0..8].copy_from_slice(&self.xmm[ins.o0.reg as usize][0].to_le_bytes());
                    b[8..16].copy_from_slice(&self.xmm[ins.o0.reg as usize][1].to_le_bytes());
                    let mut out = [0u8; 16];
                    let sh = ins.o1.imm as usize;
                    if sh < 16 {
                        out[..16 - sh].copy_from_slice(&b[sh..]);
                    }
                    self.xmm[ins.o0.reg as usize][0] = u64::from_le_bytes(out[0..8].try_into().unwrap());
                    self.xmm[ins.o0.reg as usize][1] = u64::from_le_bytes(out[8..16].try_into().unwrap());
                }
                OP_XORPS => {
                    let mut v = [0u64; 2];
                    if ins.o1.otype == 1 {
                        v = self.xmm[ins.o1.reg as usize];
                    } else if ins.o1.otype == 3 {
                        let mut b = [0u8; 16];
                        self.read_bytes(self.calc_ea(&ins.o1, next_rip), &mut b);
                        v[0] = u64::from_le_bytes(b[0..8].try_into().unwrap());
                        v[1] = u64::from_le_bytes(b[8..16].try_into().unwrap());
                    }
                    self.xmm[ins.o0.reg as usize][0] ^= v[0];
                    self.xmm[ins.o0.reg as usize][1] ^= v[1];
                }
                _ => return Err(PlayPlayError::Vm(format!("unhandled op {}", ins.op))),
            }
            rip = next_rip;
            idx = next_idx;
        }
        Err(PlayPlayError::Vm("step limit exceeded".into()))
    }

    fn run_aes_block(&mut self, ctx: &[u8; 0x2E8]) -> Result<[u8; 16]> {
        self.write_bytes(BUF_BASE + 0x1010, ctx);
        self.write_u(self.rsp0, RET_ADDR, 8);
        self.gpr[R_RSP] = self.rsp0;
        self.gpr[R_RCX] = BUF_BASE + 0x1010;
        self.gpr[R_RDX] = AUDIO_OUT;
        self.run(IMG_BASE + 0xE5EED4, 1_000_000)?;
        let mut out = [0u8; 16];
        self.read_bytes(AUDIO_OUT, &mut out);
        Ok(out)
    }

    fn extract_audio_key(&mut self, obf_key: &[u8; 16]) -> Result<[u8; 16]> {
        const SECRET: [u8; 16] = [
            0x5D,0xA4,0x65,0xB8,0x83,0x9E,0xE9,0x44,0x8A,0x03,0x2E,0xB4,0x88,0x92,0x61,0x22,
        ];
        self.heap_mem[0x10000..0x20750].fill(0);
        self.heap_mem[0x10400..0x104F0].copy_from_slice(&self.wasm_init_400);
        self.heap_mem[0x104F0..0x10564].copy_from_slice(&self.wasm_init_4f0);
        self.write_bytes(BUF_BASE + 0x400, obf_key);
        self.write_bytes(BUF_BASE + 0x600, &SECRET);
        self.buf_mem[0x500..0x520].fill(0);
        self.write_u(self.rsp0, RET_ADDR, 8);
        self.gpr[R_RSP] = self.rsp0;
        self.gpr[R_RCX] = BUF_BASE;
        self.gpr[R_RDX] = BUF_BASE + 0x400;
        self.gpr[8] = BUF_BASE + 0x500;
        self.gpr[9] = BUF_BASE + 0x600;
        self.run(IMG_BASE + 0x41CF18, 5_000_000)?;

        self.heap_mem[0x28000..0x38800].fill(0);
        self.heap_mem[0x28400..0x28800].copy_from_slice(&self.wasm_mem2_init);
        self.buf_mem[0x1000..0x1400].fill(0);
        self.buf_mem[0x1000] = 1;
        self.write_u(self.rsp0, RET_ADDR, 8);
        self.gpr[R_RSP] = self.rsp0;
        self.gpr[R_RCX] = BUF_BASE + 0x1000;
        self.gpr[R_RDX] = BUF_BASE + 0x500;
        self.run(IMG_BASE + 0xE5EE30, 5_000_000)?;

        // Piret-Quisquater AES-128 DFA on 0xe5eed4
        let mut clean_ctx = [0u8; 0x2E8];
        self.read_bytes(BUF_BASE + 0x1010, &mut clean_ctx);
        let base_blk = self.run_aes_block(&clean_ctx)?;

        const SBOX: [u8; 256] = [
            0x63,0x7C,0x77,0x7B,0xF2,0x6B,0x6F,0xC5,0x30,0x01,0x67,0x2B,0xFE,0xD7,0xAB,0x76,
            0xCA,0x82,0xC9,0x7D,0xFA,0x59,0x47,0xF0,0xAD,0xD4,0xA2,0xAF,0x9C,0xA4,0x72,0xC0,
            0xB7,0xFD,0x93,0x26,0x36,0x3F,0xF7,0xCC,0x34,0xA5,0xE5,0xF1,0x71,0xD8,0x31,0x15,
            0x04,0xC7,0x23,0xC3,0x18,0x96,0x05,0x9A,0x07,0x12,0x80,0xE2,0xEB,0x27,0xB2,0x75,
            0x09,0x83,0x2C,0x1A,0x1B,0x6E,0x5A,0xA0,0x52,0x3B,0xD6,0xB3,0x29,0xE3,0x2F,0x84,
            0x53,0xD1,0x00,0xED,0x20,0xFC,0xB1,0x5B,0x6A,0xCB,0xBE,0x39,0x4A,0x4C,0x58,0xCF,
            0xD0,0xEF,0xAA,0xFB,0x43,0x4D,0x33,0x85,0x45,0xF9,0x02,0x7F,0x50,0x3C,0x9F,0xA8,
            0x51,0xA3,0x40,0x8F,0x92,0x9D,0x38,0xF5,0xBC,0xB6,0xDA,0x21,0x10,0xFF,0xF3,0xD2,
            0xCD,0x0C,0x13,0xEC,0x5F,0x97,0x44,0x17,0xC4,0xA7,0x7E,0x3D,0x64,0x5D,0x19,0x73,
            0x60,0x81,0x4F,0xDC,0x22,0x2A,0x90,0x88,0x46,0xEE,0xB8,0x14,0xDE,0x5E,0x0B,0xDB,
            0xE0,0x32,0x3A,0x0A,0x49,0x06,0x24,0x5C,0xC2,0xD3,0xAC,0x62,0x91,0x95,0xE4,0x79,
            0xE7,0xC8,0x37,0x6D,0x8D,0xD5,0x4E,0xA9,0x6C,0x56,0xF4,0xEA,0x65,0x7A,0xAE,0x08,
            0xBA,0x78,0x25,0x2E,0x1C,0xA6,0xB4,0xC6,0xE8,0xDD,0x74,0x1F,0x4B,0xBD,0x8B,0x8A,
            0x70,0x3E,0xB5,0x66,0x48,0x03,0xF6,0x0E,0x61,0x35,0x57,0xB9,0x86,0xC1,0x1D,0x9E,
            0xE1,0xF8,0x98,0x11,0x69,0xD9,0x8E,0x94,0x9B,0x1E,0x87,0xE9,0xCE,0x55,0x28,0xDF,
            0x8C,0xA1,0x89,0x0D,0xBF,0xE6,0x42,0x68,0x41,0x99,0x2D,0x0F,0xB0,0x54,0xBB,0x16,
        ];
        let mut inv_sbox = [0u8; 256];
        for (i, &v) in SBOX.iter().enumerate() {
            inv_sbox[v as usize] = i as u8;
        }
        fn gf_mul(mut a: u8, mut b: u8) -> u8 {
            let mut r = 0u8;
            for _ in 0..8 {
                if (b & 1) != 0 { r ^= a; }
                a = if (a & 0x80) != 0 { (a << 1) ^ 0x1B } else { a << 1 };
                b >>= 1;
            }
            r
        }

        const MC_COLS: [[u8; 4]; 4] = [[2,1,1,3],[3,2,1,1],[1,3,2,1],[1,1,3,2]];
        const COL_IDX: [[usize; 4]; 4] = [[0,13,10,7],[4,1,14,11],[8,5,2,15],[12,9,6,3]];
        let mut col_faults: [Vec<[u8; 16]>; 4] = Default::default();

        for off in 0xA0..0xB0 {
            for delta in [1u8, 2] {
                let mut m = clean_ctx;
                m[off] ^= delta;
                let fb = self.run_aes_block(&m)?;
                let mut mask = 0u32;
                let mut cnt = 0;
                for i in 0..16 {
                    if fb[i] != base_blk[i] { mask |= 1 << i; cnt += 1; }
                }
                if cnt != 4 { continue; }
                for c in 0..4 {
                    let cm = (1u32 << COL_IDX[c][0]) | (1u32 << COL_IDX[c][1]) | (1u32 << COL_IDX[c][2]) | (1u32 << COL_IDX[c][3]);
                    if mask == cm {
                        col_faults[c].push(fb);
                        break;
                    }
                }
            }
        }

        let mut k10 = [0u8; 16];
        for c in 0..4 {
            let mut cands: Option<std::collections::HashSet<u32>> = None;
            for fb in col_faults[c].iter().take(5) {
                let mut pm: [Vec<Vec<u8>>; 4] = std::array::from_fn(|_| vec![Vec::new(); 256]);
                for r in 0..4 {
                    let p = COL_IDX[c][r];
                    let (bp, fp) = (base_blk[p], fb[p]);
                    for k in 0..=255u8 {
                        let d = inv_sbox[(bp ^ k) as usize] ^ inv_sbox[(fp ^ k) as usize];
                        pm[r][d as usize].push(k);
                    }
                }
                let mut step = std::collections::HashSet::new();
                for mc in &MC_COLS {
                    for e in 1..=255u8 {
                        let d = [gf_mul(e, mc[0]), gf_mul(e, mc[1]), gf_mul(e, mc[2]), gf_mul(e, mc[3])];
                        if pm[0][d[0] as usize].is_empty() || pm[1][d[1] as usize].is_empty()
                            || pm[2][d[2] as usize].is_empty() || pm[3][d[3] as usize].is_empty()
                        {
                            continue;
                        }
                        for &k0 in &pm[0][d[0] as usize] {
                            for &k1 in &pm[1][d[1] as usize] {
                                for &k2 in &pm[2][d[2] as usize] {
                                    for &k3 in &pm[3][d[3] as usize] {
                                        step.insert(u32::from_le_bytes([k0, k1, k2, k3]));
                                    }
                                }
                            }
                        }
                    }
                }
                cands = Some(match cands {
                    None => step,
                    Some(prev) => prev.intersection(&step).copied().collect(),
                });
                if cands.as_ref().is_some_and(|s| s.len() == 1) {
                    break;
                }
            }
            let set = cands.ok_or_else(|| PlayPlayError::Vm(format!("DFA failed on col {c}")))?;
            if set.len() != 1 {
                return Err(PlayPlayError::Vm(format!("DFA did not converge on col {c}: {}", set.len())));
            }
            let sol = set.into_iter().next().unwrap().to_le_bytes();
            for r in 0..4 {
                k10[COL_IDX[c][r]] = sol[r];
            }
        }

        // Invert AES-128 key schedule: K10 -> K0
        const RCON: [u8; 10] = [0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1B,0x36];
        let mut w = [[0u8; 4]; 4];
        for i in 0..4 { w[i].copy_from_slice(&k10[i*4..i*4+4]); }
        for r in (0..10).rev() {
            let mut nw = [[0u8; 4]; 4];
            for i in 0..4 {
                nw[3][i] = w[3][i] ^ w[2][i];
                nw[2][i] = w[2][i] ^ w[1][i];
                nw[1][i] = w[1][i] ^ w[0][i];
            }
            let mut t = [0u8; 4];
            for i in 0..4 { t[i] = SBOX[nw[3][(i + 1) & 3] as usize]; }
            t[0] ^= RCON[r];
            for i in 0..4 { nw[0][i] = w[0][i] ^ t[i]; }
            w = nw;
        }
        let mut k0 = [0u8; 16];
        for i in 0..4 { k0[i*4..i*4+4].copy_from_slice(&w[i]); }
        Ok(k0)
    }
}

struct GlobalEngine {
    vm: LiftedVm,
    cache: HashMap<[u8; 16], [u8; 16]>,
}

static ENGINE: OnceLock<Mutex<GlobalEngine>> = OnceLock::new();

/// Thread-safe, memory-cached pure-Rust 16B -> 16B audio key extraction entry point.
pub fn extract_audio_key_cached(obf_key: &[u8; 16]) -> Result<[u8; 16]> {
    let mtx = ENGINE.get_or_init(|| {
        let vm = LiftedVm::new().expect("failed to initialize embedded PPL1 VM");
        Mutex::new(GlobalEngine { vm, cache: HashMap::new() })
    });
    let mut guard = mtx.lock().map_err(|_| PlayPlayError::Vm("engine mutex poisoned".into()))?;
    if let Some(&k0) = guard.cache.get(obf_key) {
        return Ok(k0);
    }
    if guard.vm.heap_ptr >= HEAP_BASE + (HEAP_SIZE as u64 - 0x40000) {
        guard.vm = LiftedVm::new()?;
    }
    // A run that fails part-way can leave VM TLS/slot state dirty so later keys
    // fail too; reset to a freshly initialised VM on error.
    let k0 = match guard.vm.extract_audio_key(obf_key) {
        Ok(k0) => k0,
        Err(e) => {
            guard.vm = LiftedVm::new()?;
            return Err(e);
        }
    };
    if guard.cache.len() < 4096 {
        guard.cache.insert(*obf_key, k0);
    }
    Ok(k0)
}
