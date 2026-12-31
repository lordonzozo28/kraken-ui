//! LZX as cabinets use it, unpacking only: what the newer installer set's cabinets are packed with.
//!
//! A folder is one LZX stream cut into frames of 32 KB, one a data block, each starting on a 16-bit
//! word of its own. LZX blocks (each with its own Huffman codes, or stored) run across frames, and
//! matches reach back up to the window's size. x86 call targets may have been made absolute before
//! packing: they are made relative again in what comes out, not in the window.

const FRAME: usize = 32768;
const LITERALS: usize = 256;
const LENGTHS: usize = 249;
/// the codes that give the other codes' lengths
const PRE_SYMBOLS: usize = 20;
const ALIGNED_SYMBOLS: usize = 8;
const MAX_CODE_LEN: usize = 16;
/// codes up to this long are looked up at once
const QUICK: usize = 11;
/// frames after this many are never translated
const X86_FRAMES: u64 = 32768;

const DAMAGED: &str = "a damaged LZX block";

struct Bits<'a> {
    input: &'a [u8],
    at: usize,
    hold: u64,
    have: u32,
}

impl Bits<'_> {
    /// Makes at least 48 bits ready (zeros past the end).
    #[inline]
    fn fill(&mut self) {
        while self.have <= 48 {
            let w = self.input.get(self.at..self.at + 2).map_or(0, |b| u16::from_le_bytes([b[0], b[1]]));
            self.at += 2;
            self.hold |= (w as u64) << (48 - self.have);
            self.have += 16;
        }
    }

    #[inline]
    fn drop(&mut self, n: u32) {
        self.hold <<= n;
        self.have -= n;
    }

    #[inline]
    fn take(&mut self, n: u32) -> u32 {
        if n == 0 {
            return 0;
        }
        self.fill();
        let v = (self.hold >> (64 - n)) as u32;
        self.drop(n);
        v
    }

    /// Leaves the rest of the current word, or a whole one when none is begun, to read bytes from
    /// there. Words are not always at even places: stored bytes of an odd number may come before.
    fn to_bytes(&mut self) {
        self.at -= self.have as usize / 16 * 2;
        if self.have % 16 == 0 {
            self.at += 2;
        }
        (self.hold, self.have) = (0, 0);
    }

    fn bytes(&mut self, n: usize) -> Result<&[u8], String> {
        let b = self.input.get(self.at..self.at + n).ok_or(DAMAGED)?;
        self.at += n;
        Ok(b)
    }
}

/// A canonical Huffman code. `quick` has symbol << 4 | length for codes of up to QUICK bits, 0 for
/// longer ones, which are found by counting through the lengths.
struct Code {
    quick: Vec<u16>,
    per_len: [u32; MAX_CODE_LEN + 1],
    sorted: Vec<u16>,
}

impl Code {
    fn new(lengths: &[u8]) -> Result<Code, String> {
        let mut per_len = [0u32; MAX_CODE_LEN + 1];
        for &l in lengths {
            per_len[l as usize] += 1;
        }
        per_len[0] = 0;
        let used: u32 = (1..=MAX_CODE_LEN).map(|l| per_len[l] << (MAX_CODE_LEN - l)).sum();
        if used > 1 << MAX_CODE_LEN {
            return Err(DAMAGED.into());
        }
        let mut at = [0usize; MAX_CODE_LEN + 2];
        for l in 1..=MAX_CODE_LEN {
            at[l + 1] = at[l] + per_len[l] as usize;
        }
        let mut sorted = vec![0u16; at[MAX_CODE_LEN + 1]];
        for (s, &l) in lengths.iter().enumerate() {
            if l > 0 {
                sorted[at[l as usize]] = s as u16;
                at[l as usize] += 1;
            }
        }
        let mut quick = vec![0u16; 1 << QUICK];
        let (mut slot, mut i) = (0, 0);
        for l in 1..=QUICK {
            for _ in 0..per_len[l] {
                let n = 1 << (QUICK - l);
                quick[slot..slot + n].fill(sorted[i] << 4 | l as u16);
                slot += n;
                i += 1;
            }
        }
        Ok(Code { quick, per_len, sorted })
    }

    #[inline]
    fn symbol(&self, bits: &mut Bits) -> Result<usize, String> {
        bits.fill();
        let q = self.quick[(bits.hold >> (64 - QUICK)) as usize];
        if q != 0 {
            bits.drop((q & 15) as u32);
            return Ok((q >> 4) as usize);
        }
        let (mut first, mut index) = (0u32, 0u32);
        for len in 1..=MAX_CODE_LEN {
            let code = (bits.hold >> (64 - len)) as u32;
            let n = self.per_len[len];
            if code < first + n {
                bits.drop(len as u32);
                return Ok(self.sorted[(index + code - first) as usize] as usize);
            }
            index += n;
            first = (first + n) << 1;
        }
        Err(DAMAGED.into())
    }
}

/// Reads code lengths, given as changes to the ones before.
fn read_lengths(bits: &mut Bits, lengths: &mut [u8]) -> Result<(), String> {
    let mut pre = [0u8; PRE_SYMBOLS];
    pre.iter_mut().for_each(|l| *l = bits.take(4) as u8);
    let pre = Code::new(&pre)?;
    let changed = |old: u8, by: usize| (old + 17 - by as u8) % 17;
    let mut i = 0;
    while i < lengths.len() {
        let (n, len) = match pre.symbol(bits)? {
            17 => (4 + bits.take(4) as usize, 0),
            18 => (20 + bits.take(5) as usize, 0),
            19 => {
                let n = 4 + bits.take(1) as usize;
                let by = pre.symbol(bits)?;
                if by > 16 {
                    return Err(DAMAGED.into());
                }
                (n, changed(lengths[i], by))
            }
            by => (1, changed(lengths[i], by)),
        };
        lengths.get_mut(i..i + n).ok_or(DAMAGED)?.fill(len);
        i += n;
    }
    Ok(())
}

enum Block {
    Stored,
    Coded { main: Code, lengths: Code, aligned: Option<Code> },
}

/// One folder's stream.
pub struct Lzx {
    window: usize,
    /// what has come out, at least the last `window` bytes of it, up to `at`
    out: Vec<u8>,
    at: usize,
    frames: u64,
    /// the size the x86 step wraps targets at; None: it was not used
    x86: Option<i32>,
    /// each position slot's first offset and how many plain bits follow
    slots: Vec<(u32, u32)>,
    recent: [u32; 3],
    main_lengths: Vec<u8>,
    length_lengths: Vec<u8>,
    block: Block,
    /// bytes left in the block, and whether a pad byte follows it
    left: usize,
    pad: bool,
}

impl Lzx {
    /// For a window of 1 << `bits` bytes (the folder's type says).
    pub fn new(bits: u32) -> Result<Lzx, String> {
        if !(15..=21).contains(&bits) {
            return Err(format!("an LZX window of {bits} bits"));
        }
        let window = 1usize << bits;
        let mut slots = Vec::new();
        let mut base = 0u32;
        while (base as usize) < window {
            let extra = (slots.len() as u32 / 2).saturating_sub(1).min(17);
            slots.push((base, extra));
            base += 1 << extra;
        }
        Ok(Lzx {
            window,
            out: vec![0; window * 2 + FRAME],
            at: 0,
            frames: 0,
            x86: None,
            main_lengths: vec![0; LITERALS + slots.len() * 8],
            length_lengths: vec![0; LENGTHS],
            slots,
            recent: [1; 3],
            block: Block::Stored,
            left: 0,
            pad: false,
        })
    }

    /// Unpacks the next frame, which must fill `frame`.
    pub fn frame(&mut self, input: &[u8], frame: &mut [u8]) -> Result<(), String> {
        if frame.len() > FRAME {
            return Err(DAMAGED.into());
        }
        if self.at + FRAME > self.out.len() {
            self.out.copy_within(self.at - self.window..self.at, 0);
            self.at = self.window;
        }
        let mut bits = Bits { input, at: 0, hold: 0, have: 0 };
        if self.frames == 0 && bits.take(1) == 1 {
            self.x86 = Some((bits.take(16) << 16 | bits.take(16)) as i32);
        }
        let start = self.at;
        let end = start + frame.len();
        while self.at < end {
            if self.left == 0 {
                self.start_block(&mut bits)?;
            }
            let upto = end.min(self.at + self.left);
            let from = self.at;
            if let Block::Stored = self.block {
                self.out[from..upto].copy_from_slice(bits.bytes(upto - from)?);
                self.at = upto;
            } else {
                self.coded(&mut bits, upto)?;
            }
            self.left -= self.at - from;
        }
        // a stored block that ends with the frame has its pad byte in this frame's data
        if self.left == 0 && self.pad && bits.at < input.len() {
            self.pad = false;
        }
        frame.copy_from_slice(&self.out[start..end]);
        if let Some(size) = self.x86.filter(|&s| s != 0 && self.frames < X86_FRAMES) {
            relative(frame, (self.frames * FRAME as u64) as i32, size);
        }
        self.frames += 1;
        Ok(())
    }

    fn start_block(&mut self, bits: &mut Bits) -> Result<(), String> {
        if self.pad {
            bits.bytes(1)?;
            self.pad = false;
        }
        let kind = bits.take(3);
        self.left = (bits.take(16) << 8 | bits.take(8)) as usize;
        if self.left == 0 {
            return Err(DAMAGED.into());
        }
        self.block = match kind {
            1 | 2 => {
                let aligned = if kind == 2 {
                    let mut l = [0u8; ALIGNED_SYMBOLS];
                    l.iter_mut().for_each(|l| *l = bits.take(3) as u8);
                    Some(Code::new(&l)?)
                } else {
                    None
                };
                let (literals, matches) = self.main_lengths.split_at_mut(LITERALS);
                read_lengths(bits, literals)?;
                read_lengths(bits, matches)?;
                read_lengths(bits, &mut self.length_lengths)?;
                Block::Coded { main: Code::new(&self.main_lengths)?, lengths: Code::new(&self.length_lengths)?, aligned }
            }
            3 => {
                bits.to_bytes();
                for r in &mut self.recent {
                    let b = bits.bytes(4)?;
                    *r = u32::from_le_bytes([b[0], b[1], b[2], b[3]]);
                }
                self.pad = self.left % 2 == 1;
                Block::Stored
            }
            _ => return Err(DAMAGED.into()),
        };
        Ok(())
    }

    /// Literals and matches up to `upto`, where one must end.
    fn coded(&mut self, bits: &mut Bits, upto: usize) -> Result<(), String> {
        let Block::Coded { main, lengths, aligned } = &self.block else { return Err(DAMAGED.into()) };
        let out = &mut self.out[..];
        let mut at = self.at;
        while at < upto {
            let s = main.symbol(bits)?;
            if s < LITERALS {
                out[at] = s as u8;
                at += 1;
                continue;
            }
            let s = s - LITERALS;
            let mut len = (s & 7) + 2;
            if s & 7 == 7 {
                len += lengths.symbol(bits)?;
            }
            let slot = s >> 3;
            if slot < 3 {
                self.recent.swap(0, slot);
            } else {
                let (base, extra) = self.slots[slot];
                let more = match aligned {
                    Some(a) if extra >= 3 => bits.take(extra - 3) << 3 | a.symbol(bits)? as u32,
                    _ => bits.take(extra),
                };
                self.recent = [base + more - 2, self.recent[0], self.recent[1]];
            }
            let offset = self.recent[0] as usize;
            if offset == 0 || offset > at || offset > self.window || len > upto - at {
                return Err(DAMAGED.into());
            }
            if offset >= len {
                out.copy_within(at - offset..at - offset + len, at);
            } else {
                for i in at..at + len {
                    out[i] = out[i - offset];
                }
            }
            at += len;
        }
        self.at = at;
        Ok(())
    }
}

/// Makes the x86 call targets in a frame relative again; `start` is where the frame is in the folder.
fn relative(frame: &mut [u8], start: i32, size: i32) {
    let end = frame.len().saturating_sub(10);
    let mut i = 0;
    while i < end {
        if frame[i] != 0xe8 {
            i += 1;
            continue;
        }
        let at = start.wrapping_add(i as i32);
        let target = i32::from_le_bytes([frame[i + 1], frame[i + 2], frame[i + 3], frame[i + 4]]);
        if target >= -at && target < size {
            let v = if target >= 0 { target - at } else { target.wrapping_add(size) };
            frame[i + 1..i + 5].copy_from_slice(&v.to_le_bytes());
        }
        i += 5;
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;

    /// Writes bits as LZX has them.
    #[derive(Default)]
    pub struct Pack {
        out: Vec<u8>,
        word: u32,
        have: u32,
    }

    impl Pack {
        pub fn put(&mut self, v: u32, n: u32) {
            for i in (0..n).rev() {
                self.word = self.word << 1 | (v >> i & 1);
                self.have += 1;
                if self.have == 16 {
                    self.out.extend((self.word as u16).to_le_bytes());
                    (self.word, self.have) = (0, 0);
                }
            }
        }

        pub fn done(mut self) -> Vec<u8> {
            while self.have != 0 {
                self.put(0, 1);
            }
            self.out
        }

        /// A block of Huffman codes for a 32 KB window: 16 of the match symbols have 8-bit codes
        /// (0 to 15), the rest and the literals 9-bit ones. No length code.
        pub fn block(&mut self, size: u32) {
            self.put(1, 3);
            self.put(size, 24);
            // the changes 8 (to 9 bits) and 9 (to 8 bits), a bit each
            let pre = |p: &mut Pack, a: usize, b: usize| (0..PRE_SYMBOLS).for_each(|s| p.put((s == a || s == b) as u32, 4));
            pre(self, 8, 9);
            self.put(0, 32);
            (0..7).for_each(|_| self.put(0, 32));
            pre(self, 8, 9);
            self.put(0xffff, 16);
            (0..7).for_each(|_| self.put(0, 32));
            // 249 zeros: 4 runs of 51 and one of 45
            pre(self, 17, 18);
            for n in [51, 51, 51, 51, 45] {
                self.put(1, 1);
                self.put(n - 20, 5);
            }
        }

        pub fn literal(&mut self, b: u8) {
            self.put(32 + b as u32, 9);
        }
    }

    #[test]
    fn slots() {
        for (bits, n) in [(15, 30), (16, 32), (17, 34), (18, 36), (19, 38), (20, 42), (21, 50)] {
            assert_eq!(Lzx::new(bits).unwrap().slots.len(), n);
        }
    }

    #[test]
    fn literals_matches_and_stored() {
        let mut p = Pack::default();
        p.put(0, 1); // no x86 step
        p.block(9);
        p.literal(b'a');
        p.literal(b'b');
        // slot 3 (offset 1) is match symbols 24 to 31; slot 0 (the last offset), length 2, is 0
        p.put(32 + 256 + 24 - 16 + 3, 9); // 5 of "b"
        p.put(0, 8); // 2 more
        let mut lzx = Lzx::new(15).unwrap();
        let mut got = [0u8; 9];
        lzx.frame(&p.done(), &mut got).unwrap();
        assert_eq!(&got, b"abbbbbbbb");
    }

    /// A stored block of an odd size, its pad byte, and another block: in one frame, then with the
    /// pad byte last in its frame.
    #[test]
    fn stored_blocks_of_odd_sizes() {
        let stored = |head: &[(u32, u32)]| {
            let mut p = Pack::default();
            head.iter().for_each(|&(v, n)| p.put(v, n));
            let mut input = p.done();
            for r in [1u32, 1, 1] {
                input.extend(r.to_le_bytes());
            }
            input.extend(b"xyz\0");
            input
        };
        let mut after = Pack::default();
        after.block(1);
        after.literal(b'!');
        let after = after.done();
        let first = stored(&[(0, 1), (3, 3), (3, 24)]);

        let mut got = [0u8; 4];
        Lzx::new(15).unwrap().frame(&[&first[..], &after].concat(), &mut got).unwrap();
        assert_eq!(&got, b"xyz!");

        let mut lzx = Lzx::new(15).unwrap();
        lzx.frame(&first, &mut got[..3]).unwrap();
        got[3] = 0;
        lzx.frame(&after, &mut got[3..]).unwrap();
        assert_eq!(&got, b"xyz!");
    }

    /// A stored block can go on into a frame with an odd number of bytes left, and the next block
    /// starts right after them.
    #[test]
    fn a_stored_block_after_an_odd_number_of_bytes() {
        let stored = |p: Pack, data: &[u8]| {
            let mut input = p.done();
            [1u32, 1, 1].iter().for_each(|r| input.extend(r.to_le_bytes()));
            input.extend(data);
            input
        };
        let mut p = Pack::default();
        p.put(0, 1);
        p.put(3, 3);
        p.put(4, 24);
        let first = stored(p, b"a");
        let mut p = Pack::default();
        p.put(3, 3);
        p.put(2, 24);
        let second = [&b"bcd"[..], &stored(p, b"ef")].concat();
        let mut got = [0u8; 6];
        let mut lzx = Lzx::new(15).unwrap();
        lzx.frame(&first, &mut got[..1]).unwrap();
        lzx.frame(&second, &mut got[1..]).unwrap();
        assert_eq!(&got, b"abcdef");
    }

    #[test]
    fn x86_targets() {
        let mut frame = [0u8; 20];
        frame[2] = 0xe8;
        frame[3..7].copy_from_slice(&500i32.to_le_bytes());
        relative(&mut frame, 100, 1000);
        assert_eq!(frame[3..7], 398i32.to_le_bytes());
    }

    #[test]
    fn damaged_input_never_panics() {
        let mut seed = 7u32;
        for _ in 0..3000 {
            let input: Vec<u8> = (0..300)
                .map(|_| {
                    seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12345);
                    (seed >> 16) as u8
                })
                .collect();
            let mut lzx = Lzx::new(15).unwrap();
            for _ in 0..3 {
                let _ = lzx.frame(&input, &mut [0; 5000]);
            }
        }
    }
}
