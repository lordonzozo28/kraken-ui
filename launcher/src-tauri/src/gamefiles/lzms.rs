//! LZMS, the Windows Compression API's strongest format, unpacking only. Square Enix's downloader
//! packs the installer with it (fxpk.rs).
//!
//! A chunk is read from both ends: a range coder's bits forward from its start (what kind of item
//! comes next), Huffman codes and plain bits backward from its end (literals, lengths, offsets).
//! All its probabilities and codes adapt as it goes. Items are literals, matches, and "delta"
//! matches, which repeat the difference between two runs rather than the bytes. x86 call targets
//! are made absolute before packing, so the last step makes them relative again.

const MAX_CODE_LEN: usize = 15;
/// matches of each kind that can be named again without their offset
const REPS: usize = 3;

const LENGTH_SLOTS: usize = 54;
const OFFSET_SLOTS: usize = 799;
/// How many slots in a row are 1 apart, then 2, then 4 and so on; the last slot is given apart.
const LENGTH_RUNS: [u8; 17] = [27, 4, 6, 4, 5, 2, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 1];
const OFFSET_RUNS: [u8; 21] = [9, 0, 9, 7, 10, 15, 15, 20, 20, 30, 33, 40, 42, 45, 60, 73, 80, 85, 95, 105, 6];
const LENGTH_END: u32 = 0x4001_08ab;

const DAMAGED: &str = "the installer's packed data is damaged";

/// Slots: the first value of each and how many plain bits are added to it.
struct Slots {
    base: Vec<u32>,
    extra: Vec<u8>,
}

impl Slots {
    fn new(runs: &[u8], end: Option<u32>) -> Slots {
        let (mut base, mut extra) = (Vec::new(), Vec::new());
        let mut at = 0u32;
        for (order, &run) in runs.iter().enumerate() {
            for _ in 0..run {
                at += 1 << order;
                if !base.is_empty() {
                    extra.push(order as u8);
                }
                base.push(at);
            }
        }
        // the last slot reaches to `end`; an offset's last is past any size unpacked here
        extra.push(end.map_or(0, |e| (e - at).ilog2() as u8));
        Slots { base, extra }
    }

    /// The slots an output of `size` bytes can use: up to the one holding its longest offset.
    fn used(&self, size: usize) -> usize {
        self.base.partition_point(|&b| (b as usize) < size).max(1)
    }
}

/// The tables that are the same for every chunk.
pub struct Decoder {
    lengths: Slots,
    offsets: Slots,
    /// for the x86 step: where each 16-bit target was last seen
    targets: Vec<i64>,
}

/// An adaptive bit's odds: the last 64 bits it gave, and how many were 0.
#[derive(Clone, Copy)]
struct Odds {
    recent: u64,
    zeros: u32,
}

impl Odds {
    const NEW: Odds = Odds { recent: 0x5555_5555, zeros: 48 };
}

/// Odds picked by the last few bits given in the same place (N a power of 2).
struct Context<const N: usize> {
    odds: [Odds; N],
    state: usize,
}

impl<const N: usize> Context<N> {
    fn new() -> Self {
        Context { odds: [Odds::NEW; N], state: 0 }
    }
}

/// The range coder, reading 16-bit words forward.
struct Range<'a> {
    input: &'a [u8],
    at: usize,
    range: u32,
    code: u32,
}

impl<'a> Range<'a> {
    fn new(input: &'a [u8]) -> Self {
        let mut r = Range { input, at: 0, range: u32::MAX, code: 0 };
        r.code = (r.word() << 16) | r.word();
        r
    }

    fn word(&mut self) -> u32 {
        let w = self.input.get(self.at..self.at + 2).map_or(0, |b| u16::from_le_bytes([b[0], b[1]]) as u32);
        self.at += 2;
        w
    }

    fn bit<const N: usize>(&mut self, c: &mut Context<N>) -> bool {
        if self.range >> 16 == 0 {
            self.range <<= 16;
            self.code = (self.code << 16) | self.word();
        }
        let odds = &mut c.odds[c.state];
        let bound = (self.range >> 6) * odds.zeros.clamp(1, 63);
        let bit = self.code >= bound;
        if bit {
            self.range -= bound;
            self.code -= bound;
        } else {
            self.range = bound;
        }
        odds.zeros = odds.zeros + (odds.recent >> 63) as u32 - bit as u32;
        odds.recent = (odds.recent << 1) | bit as u64;
        c.state = ((c.state << 1) | bit as usize) & (N - 1);
        bit
    }
}

/// Plain bits, read in 16-bit words from the end back, each word's high bit first.
struct Bits<'a> {
    input: &'a [u8],
    end: usize,
    hold: u64,
    have: u32,
}

impl Bits<'_> {
    /// Makes at least 32 bits ready (zeros past the start of the input).
    fn fill(&mut self) {
        while self.have <= 48 {
            let mut w = 0;
            if self.end >= 2 {
                self.end -= 2;
                w = u16::from_le_bytes([self.input[self.end], self.input[self.end + 1]]) as u64;
            }
            self.hold |= w << (48 - self.have);
            self.have += 16;
        }
    }

    fn take(&mut self, n: u32) -> u32 {
        if n == 0 {
            return 0;
        }
        self.fill();
        let v = (self.hold >> (64 - n)) as u32;
        self.hold <<= n;
        self.have -= n;
        v
    }
}

/// A Huffman code made again from its symbols' counts every `every` symbols.
struct Code {
    counts: Vec<u32>,
    every: u32,
    left: u32,
    /// symbols by code length, then by number, and how many have each length
    sorted: Vec<u16>,
    per_len: [u32; MAX_CODE_LEN + 1],
}

impl Code {
    fn new(symbols: usize, every: u32) -> Code {
        let mut c = Code { counts: vec![1; symbols], every, left: every, sorted: Vec::new(), per_len: [0; MAX_CODE_LEN + 1] };
        c.build();
        c
    }

    fn build(&mut self) {
        self.per_len = code_lengths(&self.counts);
        let mut by_count: Vec<u16> = (0..self.counts.len() as u16).collect();
        by_count.sort_by_key(|&s| (self.counts[s as usize], s));
        // the rarest symbols get the longest codes; within a length, codes go by symbol
        self.sorted.clear();
        let mut end = by_count.len();
        for len in 1..=MAX_CODE_LEN {
            let start = end - self.per_len[len] as usize;
            by_count[start..end].sort_unstable();
            self.sorted.extend_from_slice(&by_count[start..end]);
            end = start;
        }
    }

    fn symbol(&mut self, bits: &mut Bits) -> Result<usize, String> {
        bits.fill();
        let (mut code, mut first, mut index) = (0u32, 0u32, 0u32);
        for len in 1..=MAX_CODE_LEN {
            code = (bits.hold >> (64 - len)) as u32;
            let n = self.per_len[len];
            if code < first + n {
                bits.hold <<= len;
                bits.have -= len as u32;
                let s = self.sorted[(index + code - first) as usize] as usize;
                self.counts[s] += 1;
                self.left -= 1;
                if self.left == 0 {
                    self.build();
                    self.counts.iter_mut().for_each(|c| *c = (*c >> 1) + 1);
                    self.left = self.every;
                }
                return Ok(s);
            }
            index += n;
            first = (first + n) << 1;
        }
        let _ = code;
        Err(DAMAGED.into())
    }
}

/// How many codes have each length in the Huffman code for `counts`, none longer than MAX_CODE_LEN.
fn code_lengths(counts: &[u32]) -> [u32; MAX_CODE_LEN + 1] {
    let mut per_len = [0u32; MAX_CODE_LEN + 1];
    let n = counts.len();
    if n < 2 {
        per_len[1] = n as u32;
        return per_len;
    }
    let mut leaves = counts.to_vec();
    leaves.sort_unstable();
    // the two rarest are joined until one is left; of a leaf and a node as rare, the leaf goes first
    let mut nodes: Vec<u32> = Vec::with_capacity(n - 1);
    let mut parent = vec![0usize; n - 1];
    let (mut leaf, mut node) = (0, 0);
    for made in 0..n - 1 {
        let mut sum = 0;
        for _ in 0..2 {
            if leaf < n && (node == made || leaves[leaf] <= nodes[node]) {
                sum += leaves[leaf];
                leaf += 1;
            } else {
                sum += nodes[node];
                parent[node] = made;
                node += 1;
            }
        }
        nodes.push(sum);
    }
    // from the root down: a node at a depth takes one code there and gives two below it
    per_len[1] = 2;
    let mut depth = vec![0usize; n - 1];
    for i in (0..n - 2).rev() {
        depth[i] = depth[parent[i]] + 1;
        let mut len = depth[i];
        if len >= MAX_CODE_LEN {
            len = MAX_CODE_LEN - 1;
            while per_len[len] == 0 {
                len -= 1;
            }
        }
        per_len[len] -= 1;
        per_len[len + 1] += 2;
    }
    per_len
}

/// The offsets last used, newest first. One used by the item just before is not offered again:
/// the ones after it are.
struct Recent<T>([T; REPS + 1]);

impl<T: Copy> Recent<T> {
    fn push(&mut self, v: T) {
        self.0.copy_within(0..REPS, 1);
        self.0[0] = v;
    }

    /// Takes the `n`th one offered and makes it the newest.
    fn again(&mut self, n: usize, just_used: bool) -> T {
        let at = n + just_used as usize;
        let v = self.0[at];
        self.0[at] = self.0[n];
        self.0.copy_within(0..n, 1);
        self.0[0] = v;
        v
    }
}

#[derive(PartialEq)]
enum Item {
    Literal,
    Match,
    Delta,
}

impl Decoder {
    pub fn new() -> Decoder {
        let d = Decoder {
            lengths: Slots::new(&LENGTH_RUNS, Some(LENGTH_END)),
            offsets: Slots::new(&OFFSET_RUNS, None),
            targets: vec![0; 1 << 16],
        };
        debug_assert!(d.lengths.base.len() == LENGTH_SLOTS && d.offsets.base.len() == OFFSET_SLOTS);
        d
    }

    /// Unpacks one chunk, which must fill `out`.
    pub fn unpack(&mut self, input: &[u8], out: &mut [u8]) -> Result<(), String> {
        if input.len() < 4 || input.len() % 2 != 0 {
            return Err(DAMAGED.into());
        }
        let mut range = Range::new(input);
        let mut bits = Bits { input, end: input.len(), hold: 0, have: 0 };
        let slots = self.offsets.used(out.len());
        let mut literals = Code::new(256, 1024);
        let mut lengths = Code::new(LENGTH_SLOTS, 512);
        let mut match_offsets = Code::new(slots, 1024);
        let mut delta_offsets = Code::new(slots, 1024);
        let mut delta_powers = Code::new(8, 512);
        let mut is_match = Context::<16>::new();
        let mut is_delta = Context::<32>::new();
        let mut match_again = Context::<64>::new();
        let mut match_which = [Context::<64>::new(), Context::<64>::new()];
        let mut delta_again = Context::<64>::new();
        let mut delta_which = [Context::<64>::new(), Context::<64>::new()];
        let mut recent_matches = Recent([1u32, 2, 3, 4]);
        let mut recent_deltas = Recent([(0u32, 1u32), (0, 2), (0, 3), (0, 4)]);
        let mut last = Item::Literal;

        let mut at = 0;
        while at < out.len() {
            if !range.bit(&mut is_match) {
                out[at] = literals.symbol(&mut bits)? as u8;
                at += 1;
                last = Item::Literal;
                continue;
            }
            let delta = range.bit(&mut is_delta);
            if !delta {
                let offset = if range.bit(&mut match_again) {
                    let n = which(&mut range, &mut match_which);
                    recent_matches.again(n, last == Item::Match)
                } else {
                    let v = value(&self.offsets, &mut match_offsets, &mut bits)?;
                    recent_matches.push(v);
                    v
                } as usize;
                last = Item::Match;
                let len = value(&self.lengths, &mut lengths, &mut bits)? as usize;
                if offset > at || len > out.len() - at {
                    return Err(DAMAGED.into());
                }
                for i in at..at + len {
                    out[i] = out[i - offset];
                }
                at += len;
            } else {
                let (power, raw) = if range.bit(&mut delta_again) {
                    let n = which(&mut range, &mut delta_which);
                    recent_deltas.again(n, last == Item::Delta)
                } else {
                    let power = delta_powers.symbol(&mut bits)? as u32;
                    let v = (power, value(&self.offsets, &mut delta_offsets, &mut bits)?);
                    recent_deltas.push(v);
                    v
                };
                last = Item::Delta;
                let len = value(&self.lengths, &mut lengths, &mut bits)? as usize;
                let span = 1usize << power;
                let offset = (raw as u64) << power;
                if offset + span as u64 > at as u64 || len > out.len() - at {
                    return Err(DAMAGED.into());
                }
                let offset = offset as usize;
                for i in at..at + len {
                    out[i] = out[i - offset].wrapping_add(out[i - span]).wrapping_sub(out[i - offset - span]);
                }
                at += len;
            }
        }
        self.x86(out);
        Ok(())
    }

    /// Makes x86 targets relative again. Only code is touched: a run counts as code from where a
    /// target repeats one seen within the last 64 KB.
    fn x86(&mut self, data: &mut [u8]) {
        const NEAR: i64 = 1023;
        if data.len() <= 17 {
            return;
        }
        self.targets.fill(-(1 << 16));
        let mut last_code = -NEAR - 1;
        let end = data.len() - 16;
        let mut i = 1;
        while i < end {
            let mut near = NEAR;
            let opcode = match (data[i], data[i + 1], data[i + 2]) {
                (0x48, 0x8b, 0x05 | 0x0d) => 3,
                (0x48 | 0x4c, 0x8d, m) if m & 7 == 5 => 3,
                (0xe8, ..) => {
                    near = NEAR / 2;
                    1
                }
                (0xe9, ..) => {
                    i += 5;
                    continue;
                }
                (0xf0, 0x83, 0x05) => 3,
                (0xff, 0x15, _) => 2,
                _ => {
                    i += 1;
                    continue;
                }
            };
            let p = i + opcode;
            if i as i64 - last_code <= near {
                let v = u32::from_le_bytes([data[p], data[p + 1], data[p + 2], data[p + 3]]);
                data[p..p + 4].copy_from_slice(&v.wrapping_sub(i as u32).to_le_bytes());
            }
            let target = (i as u16).wrapping_add(u16::from_le_bytes([data[p], data[p + 1]])) as usize;
            i = p + 3;
            if i as i64 - self.targets[target] <= 0xffff {
                last_code = i as i64;
            }
            self.targets[target] = i as i64;
            i += 1;
        }
    }
}

/// Which of the recent offsets is used again.
fn which(range: &mut Range, c: &mut [Context<64>; 2]) -> usize {
    if !range.bit(&mut c[0]) {
        0
    } else {
        1 + range.bit(&mut c[1]) as usize
    }
}

fn value(slots: &Slots, code: &mut Code, bits: &mut Bits) -> Result<u32, String> {
    let s = code.symbol(bits)?;
    Ok(slots.base[s] + bits.take(slots.extra[s] as u32))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slots() {
        let d = Decoder::new();
        assert_eq!((d.lengths.base.len(), d.lengths.extra.len()), (LENGTH_SLOTS, LENGTH_SLOTS));
        assert_eq!((d.offsets.base.len(), d.offsets.extra.len()), (OFFSET_SLOTS, OFFSET_SLOTS));
        assert_eq!(d.offsets.base[8..11], [9, 13, 17]);
        assert_eq!(d.offsets.extra[7..10], [0, 2, 2]);
    }

    #[test]
    fn code_lengths_fill_the_code_and_stay_short() {
        // counts that double would give the rarest a code of 29 bits
        let steep: Vec<u32> = (0..30).map(|i| 1 << i).collect();
        for counts in [vec![1; 256], vec![1, 1], steep] {
            let per_len = code_lengths(&counts);
            assert_eq!(per_len.iter().sum::<u32>() as usize, counts.len());
            let room: u32 = (1..=MAX_CODE_LEN).map(|l| per_len[l] << (MAX_CODE_LEN - l)).sum();
            assert_eq!(room, 1 << MAX_CODE_LEN);
        }
    }

    #[test]
    fn damaged_input_is_an_error_or_rubbish_but_never_a_panic() {
        let mut d = Decoder::new();
        let mut seed = 1u32;
        for size in [1usize, 2, 17, 18, 1000, 1 << 16] {
            for _ in 0..200 {
                let input: Vec<u8> = (0..512)
                    .map(|_| {
                        seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12345);
                        (seed >> 16) as u8
                    })
                    .collect();
                let _ = d.unpack(&input, &mut vec![0; size]);
            }
        }
    }
}
