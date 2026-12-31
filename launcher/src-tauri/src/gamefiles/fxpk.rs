//! The set Square Enix's downloader (FFXIDownloaderUS.exe) fetches: FFXI_US.p01, .p02 and on, one
//! file cut into volumes. It is a tar of the installer's folder, cut into blocks of 8 MB that are
//! each packed alone, so any file in it can be read without unpacking what comes before.
//!
//! The file starts "FXPK", version, block size and a zero. Each block has its packed and unpacked
//! sizes, then a Windows Compression API buffer: a 24-byte header, then 64 KB chunks, each with its
//! packed size first. A chunk that did not get smaller is stored as it is (the installer's cabinets
//! are packed already, so most are).

use super::lzms::Decoder;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

const MAGIC: &[u8; 4] = b"FXPK";
const HEADER: u64 = 16;
const BLOCK_HEADER: u64 = 8;
const MAX_BLOCK: u32 = 64 << 20;
const BUFFER_MAGIC: [u8; 4] = [0x0a, 0x51, 0xe5, 0xc0];
const BUFFER_HEADER: usize = 24;
const BUFFER_LZMS: u8 = 5;

const DAMAGED: &str = "the installer's packed data is damaged";

#[derive(Clone, Debug)]
pub struct Entry {
    /// its path in the archive, '/'-separated
    pub name: String,
    pub dir: bool,
    pub size: u64,
    /// where its bytes start in the tar
    at: u64,
}

struct Block {
    /// where its packed bytes start in the volumes put together, and how many there are
    packed_at: u64,
    packed: u32,
    /// where it starts in the tar, and its size there
    at: u64,
    size: u32,
}

pub struct Archive {
    volumes: Vec<PathBuf>,
    /// where each volume starts, and the end of the last
    starts: Vec<u64>,
    blocks: Vec<Block>,
    entries: Vec<Entry>,
}

/// Whether `name` is a set's first volume.
pub fn is_first(name: &str) -> bool {
    name.to_ascii_lowercase().ends_with(".p01")
}

/// The volumes of the set `first` starts, while they exist.
pub fn volumes(first: &Path) -> Vec<PathBuf> {
    let mut out = vec![first.to_path_buf()];
    for n in 2..100 {
        let next = first.with_extension(format!("p{n:02}"));
        if !next.is_file() {
            break;
        }
        out.push(next);
    }
    out
}

/// The volumes read as the one file they were cut from.
struct Joined<'a> {
    archive: &'a Archive,
    open: Option<(usize, File)>,
}

impl Joined<'_> {
    fn read_at(&mut self, mut at: u64, mut buf: &mut [u8]) -> Result<(), String> {
        while !buf.is_empty() {
            let v = self.archive.volume_at(at).ok_or("the installer ends early: a part is missing")?;
            let path = &self.archive.volumes[v];
            let show = |e: std::io::Error| format!("{}: {e}", path.display());
            if self.open.as_ref().map(|(n, _)| *n) != Some(v) {
                self.open = Some((v, File::open(path).map_err(show)?));
            }
            let Some((_, f)) = self.open.as_mut() else { unreachable!() };
            let n = buf.len().min((self.archive.starts[v + 1] - at) as usize);
            let (now, rest) = buf.split_at_mut(n);
            f.seek(SeekFrom::Start(at - self.archive.starts[v])).map_err(show)?;
            f.read_exact(now).map_err(show)?;
            buf = rest;
            at += n as u64;
        }
        Ok(())
    }
}

/// The tar, unpacked a block at a time as it is read.
struct Tar<'a> {
    archive: &'a Archive,
    input: Joined<'a>,
    decoder: Decoder,
    at: u64,
    block: Option<usize>,
    data: Vec<u8>,
}

impl<'a> Tar<'a> {
    fn new(archive: &'a Archive) -> Self {
        Tar { archive, input: Joined { archive, open: None }, decoder: Decoder::new(), at: 0, block: None, data: Vec::new() }
    }

    fn load(&mut self, n: usize) -> Result<(), String> {
        let b = &self.archive.blocks[n];
        let mut packed = vec![0u8; b.packed as usize];
        self.input.read_at(b.packed_at, &mut packed)?;
        self.block = None;
        self.data.resize(b.size as usize, 0);
        unpack_buffer(&mut self.decoder, &packed, &mut self.data)?;
        self.block = Some(n);
        Ok(())
    }
}

impl Read for Tar<'_> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        let Some(n) = self.archive.block_at(self.at) else { return Ok(0) };
        if self.block != Some(n) {
            self.load(n).map_err(std::io::Error::other)?;
        }
        let from = &self.data[(self.at - self.archive.blocks[n].at) as usize..];
        let len = buf.len().min(from.len());
        buf[..len].copy_from_slice(&from[..len]);
        self.at += len as u64;
        Ok(len)
    }
}

impl Seek for Tar<'_> {
    fn seek(&mut self, to: SeekFrom) -> std::io::Result<u64> {
        let at = match to {
            SeekFrom::Start(n) => Some(n),
            SeekFrom::Current(n) => self.at.checked_add_signed(n),
            SeekFrom::End(n) => self.archive.tar_size().checked_add_signed(n),
        };
        self.at = at.ok_or_else(|| std::io::Error::other(DAMAGED))?;
        Ok(self.at)
    }
}

fn u32_at(b: &[u8], at: usize) -> Result<u32, String> {
    let s = b.get(at..at + 4).ok_or(DAMAGED)?;
    Ok(u32::from_le_bytes([s[0], s[1], s[2], s[3]]))
}

/// Unpacks a Windows Compression API buffer, which must fill `out`.
fn unpack_buffer(decoder: &mut Decoder, packed: &[u8], out: &mut [u8]) -> Result<(), String> {
    if packed.len() < BUFFER_HEADER || packed[..4] != BUFFER_MAGIC || packed[7] != BUFFER_LZMS {
        return Err("the installer is packed in a way the launcher does not know".into());
    }
    let size = u32_at(packed, 8)? as usize;
    let chunk = u32_at(packed, 16)? as usize;
    if size != out.len() || chunk == 0 || u32_at(packed, 12)? != 0 || u32_at(packed, 20)? != 0 {
        return Err(DAMAGED.into());
    }
    let mut at = BUFFER_HEADER;
    for piece in out.chunks_mut(chunk) {
        let n = u32_at(packed, at)? as usize;
        let from = packed.get(at + 4..).and_then(|p| p.get(..n)).ok_or(DAMAGED)?;
        if n == piece.len() {
            piece.copy_from_slice(from);
        } else {
            decoder.unpack(from, piece)?;
        }
        at += 4 + n;
    }
    Ok(())
}

impl Archive {
    /// Reads where every block and file of the set `first` starts is.
    pub fn open(first: &Path) -> Result<Archive, String> {
        let volumes = volumes(first);
        let mut starts = vec![0];
        for v in &volumes {
            let len = v.metadata().map_err(|e| format!("{}: {e}", v.display()))?.len();
            starts.push(starts[starts.len() - 1] + len);
        }
        let end = starts[volumes.len()];
        let mut a = Archive { volumes, starts, blocks: Vec::new(), entries: Vec::new() };

        let mut blocks = Vec::new();
        {
            let mut input = Joined { archive: &a, open: None };
            let mut head = [0u8; HEADER as usize];
            input.read_at(0, &mut head)?;
            if &head[..4] != MAGIC || u32_at(&head, 4)? != 1 {
                return Err(format!("{} is not an installer the launcher knows.", first.display()));
            }
            let (mut packed_at, mut at) = (HEADER, 0);
            while packed_at < end {
                let mut head = [0u8; BLOCK_HEADER as usize];
                input.read_at(packed_at, &mut head)?;
                let (packed, size) = (u32_at(&head, 0)?, u32_at(&head, 4)?);
                packed_at += BLOCK_HEADER;
                if size == 0 || size > MAX_BLOCK || packed > MAX_BLOCK * 2 {
                    return Err(DAMAGED.into());
                }
                if packed_at + packed as u64 > end {
                    return Err("The installer ends early: put all its parts in one folder.".into());
                }
                blocks.push(Block { packed_at, packed, at, size });
                packed_at += packed as u64;
                at += size as u64;
            }
        }
        a.blocks = blocks;

        let mut entries = Vec::new();
        let mut tar = tar::Archive::new(Tar::new(&a));
        for e in tar.entries_with_seek().map_err(|e| e.to_string())? {
            let e = e.map_err(|e| e.to_string())?;
            let kind = e.header().entry_type();
            if !kind.is_file() && !kind.is_dir() {
                continue;
            }
            entries.push(Entry {
                name: String::from_utf8_lossy(&e.path_bytes()).replace('\\', "/").trim_end_matches('/').to_string(),
                dir: kind.is_dir(),
                size: e.size(),
                at: e.raw_file_position(),
            });
        }
        drop(tar);
        a.entries = entries;
        Ok(a)
    }

    fn tar_size(&self) -> u64 {
        self.blocks.last().map_or(0, |b| b.at + b.size as u64)
    }

    fn block_at(&self, at: u64) -> Option<usize> {
        (at < self.tar_size()).then(|| self.blocks.partition_point(|b| b.at <= at) - 1)
    }

    fn volume_at(&self, at: u64) -> Option<usize> {
        (at < self.starts[self.volumes.len()]).then(|| self.starts.partition_point(|&s| s <= at) - 1)
    }

    pub fn entries(&self) -> &[Entry] {
        &self.entries
    }

    pub fn volumes(&self) -> &[PathBuf] {
        &self.volumes
    }

    /// The volumes that hold some of `e`'s packed data.
    pub fn volumes_of(&self, e: &Entry) -> std::ops::Range<usize> {
        if e.size == 0 {
            return 0..0;
        }
        let (Some(first), Some(last)) = (self.block_at(e.at), self.block_at(e.at + e.size - 1)) else { return 0..0 };
        let (first, last) = (&self.blocks[first], &self.blocks[last]);
        let from = self.volume_at(first.packed_at).unwrap_or(0);
        let to = self.volume_at(last.packed_at + (last.packed as u64).max(1) - 1).unwrap_or(from);
        from..to + 1
    }

    /// Unpacks one file into `out`; `progress` gets the bytes unpacked so far.
    pub fn unpack(&self, e: &Entry, out: &mut dyn Write, progress: &mut dyn FnMut(u64)) -> Result<(), String> {
        let mut tar = Tar::new(self);
        tar.at = e.at;
        let mut buf = vec![0u8; 1 << 20];
        let mut done = 0;
        while done < e.size {
            let want = buf.len().min((e.size - done) as usize);
            let n = tar.read(&mut buf[..want]).map_err(|err| format!("{}: {err}", e.name))?;
            if n == 0 {
                return Err(format!("{}: {DAMAGED}", e.name));
            }
            out.write_all(&buf[..n]).map_err(|err| err.to_string())?;
            done += n as u64;
            progress(done);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A set of stored chunks holding `files`, cut into volumes of `cut` bytes.
    fn set(dir: &Path, files: &[(&str, &[u8])], block: usize, cut: usize) -> PathBuf {
        let mut t = tar::Builder::new(Vec::new());
        for (name, data) in files {
            let mut h = tar::Header::new_gnu();
            h.set_size(data.len() as u64);
            h.set_mode(0o644);
            h.set_cksum();
            t.append_data(&mut h, name, *data).unwrap();
        }
        let t = t.into_inner().unwrap();
        let mut all = [&MAGIC[..], &1u32.to_le_bytes(), &(block as u32).to_le_bytes(), &[0; 4]].concat();
        for b in t.chunks(block) {
            let mut p = [&BUFFER_MAGIC[..], &[0x18, 0, 0, BUFFER_LZMS]].concat();
            p.extend((b.len() as u64).to_le_bytes());
            p.extend(512u64.to_le_bytes());
            for c in b.chunks(512) {
                p.extend((c.len() as u32).to_le_bytes());
                p.extend(c);
            }
            all.extend((p.len() as u32).to_le_bytes());
            all.extend((b.len() as u32).to_le_bytes());
            all.extend(p);
        }
        std::fs::create_dir_all(dir).unwrap();
        for (i, v) in all.chunks(cut).enumerate() {
            std::fs::write(dir.join(format!("FFXI_US.p{:02}", i + 1)), v).unwrap();
        }
        dir.join("FFXI_US.p01")
    }

    #[test]
    fn files_across_blocks_and_volumes() {
        let dir = std::env::temp_dir().join(format!("fxpk-{}", std::process::id()));
        let big: Vec<u8> = (0..20_000u32).map(|i| (i % 253) as u8).collect();
        let first = set(&dir, &[("S/a.txt", b"hello"), ("S/big.cab", &big), ("S/z.msi", b"end")], 4096, 7000);
        let a = Archive::open(&first).unwrap();
        assert_eq!(a.entries().iter().map(|e| e.name.as_str()).collect::<Vec<_>>(), ["S/a.txt", "S/big.cab", "S/z.msi"]);
        for (i, want) in [&b"hello"[..], &big, b"end"].iter().enumerate() {
            let mut got = Vec::new();
            a.unpack(&a.entries()[i], &mut got, &mut |_| {}).unwrap();
            assert_eq!(&got, want);
        }
        assert_eq!(a.volumes_of(&a.entries()[0]), 0..1);
        assert!(a.volumes_of(&a.entries()[1]).len() > 2);
        std::fs::remove_file(dir.join("FFXI_US.p02")).unwrap();
        assert!(Archive::open(&first).is_err(), "a missing part shows");
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// Lists a real set (XI_TEST_SET: its first volume):
    ///   XI_TEST_SET=~/Downloads/FFXI_US.p01 cargo test --release real_list -- --ignored --nocapture
    #[test]
    #[ignore]
    fn real_list() {
        let a = Archive::open(Path::new(&std::env::var("XI_TEST_SET").expect("XI_TEST_SET"))).unwrap();
        for e in a.entries() {
            println!("{:>12} {:?} {}", e.size, a.volumes_of(e), e.name);
        }
    }
}
