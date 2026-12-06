//! 原子保存（docs/02 §6.3）：同目录临时文件 → 写入 → fsync → 原子改名。
//! 任意时刻被杀不会留下半写文件；目标要么是旧内容要么是新内容。

use encoding_rs::GBK;
use std::borrow::Cow;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TextEncoding {
    Utf8,
    Utf16Le,
    Utf16Be,
    Gbk,
}

impl TextEncoding {
    pub fn id(self) -> &'static str {
        match self {
            Self::Utf8 => "utf-8",
            Self::Utf16Le => "utf-16le",
            Self::Utf16Be => "utf-16be",
            Self::Gbk => "gbk",
        }
    }

    pub fn from_id(id: &str) -> Option<Self> {
        match id.to_ascii_lowercase().as_str() {
            "utf-8" | "utf8" => Some(Self::Utf8),
            "utf-16le" | "utf16le" => Some(Self::Utf16Le),
            "utf-16be" | "utf16be" => Some(Self::Utf16Be),
            "gbk" | "gb2312" => Some(Self::Gbk),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LineEnding {
    Lf,
    CrLf,
}

impl LineEnding {
    pub fn id(self) -> &'static str {
        match self {
            Self::Lf => "lf",
            Self::CrLf => "crlf",
        }
    }

    pub fn from_id(id: &str) -> Option<Self> {
        match id.to_ascii_lowercase().as_str() {
            "lf" => Some(Self::Lf),
            "crlf" => Some(Self::CrLf),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TextFileOptions {
    pub encoding: TextEncoding,
    pub bom: bool,
    pub line_ending: LineEnding,
}

impl Default for TextFileOptions {
    fn default() -> Self {
        Self {
            encoding: TextEncoding::Utf8,
            bom: false,
            line_ending: LineEnding::Lf,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DecodedTextFile {
    /// Editor buffers use LF consistently; `options` carries the on-disk EOL.
    pub text: String,
    pub options: TextFileOptions,
}

#[derive(Debug)]
pub enum DecodeError {
    UnsupportedEncoding(String),
    InvalidData(String),
    BinaryContent,
}

impl std::fmt::Display for DecodeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::UnsupportedEncoding(detail) => write!(f, "不支持或无法识别文件编码: {detail}"),
            Self::InvalidData(detail) => write!(f, "文件编码数据无效: {detail}"),
            Self::BinaryContent => write!(f, "文本包含 NUL 字符，按二进制文件处理"),
        }
    }
}

#[derive(Debug)]
pub enum EncodeError {
    InvalidOptions(String),
    UnrepresentableCharacters(String),
}

impl std::fmt::Display for EncodeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::InvalidOptions(detail) => write!(f, "无效的文本文件选项: {detail}"),
            Self::UnrepresentableCharacters(encoding) => {
                write!(f, "当前文本包含无法用 {encoding} 表示的字符")
            }
        }
    }
}

fn decode_utf16(bytes: &[u8], little_endian: bool) -> Result<String, DecodeError> {
    let (pairs, remainder) = bytes.as_chunks::<2>();
    if !remainder.is_empty() {
        return Err(DecodeError::InvalidData("UTF-16 字节数为奇数".to_string()));
    }
    let units = pairs
        .iter()
        .map(|pair| {
            if little_endian {
                u16::from_le_bytes(*pair)
            } else {
                u16::from_be_bytes(*pair)
            }
        })
        .collect::<Vec<_>>();
    String::from_utf16(&units)
        .map_err(|_| DecodeError::InvalidData("UTF-16 代理项序列无效".to_string()))
}

fn decode_bytes(bytes: &[u8], encoding: TextEncoding, bom: bool) -> Result<String, DecodeError> {
    match encoding {
        TextEncoding::Utf8 => std::str::from_utf8(bytes)
            .map(str::to_string)
            .map_err(|e| DecodeError::InvalidData(e.to_string())),
        TextEncoding::Utf16Le => decode_utf16(bytes, true),
        TextEncoding::Utf16Be => decode_utf16(bytes, false),
        TextEncoding::Gbk => {
            if bom {
                return Err(DecodeError::InvalidData("GBK 不支持 BOM".to_string()));
            }
            let (decoded, had_errors) = GBK.decode_without_bom_handling(bytes);
            if had_errors {
                Err(DecodeError::InvalidData("GBK 字节序列无效".to_string()))
            } else {
                Ok(decoded.into_owned())
            }
        }
    }
}

fn strip_matching_bom(bytes: &[u8], encoding: TextEncoding) -> (bool, &[u8]) {
    let prefix_len = match encoding {
        TextEncoding::Utf8 if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) => 3,
        TextEncoding::Utf16Le if bytes.starts_with(&[0xFF, 0xFE]) => 2,
        TextEncoding::Utf16Be if bytes.starts_with(&[0xFE, 0xFF]) => 2,
        _ => 0,
    };
    (prefix_len > 0, &bytes[prefix_len..])
}

fn detect_line_ending(text: &str) -> LineEnding {
    let bytes = text.as_bytes();
    for (index, byte) in bytes.iter().enumerate() {
        match byte {
            b'\r' if bytes.get(index + 1) == Some(&b'\n') => return LineEnding::CrLf,
            b'\n' => return LineEnding::Lf,
            b'\r' => return LineEnding::Lf,
            _ => {}
        }
    }
    LineEnding::Lf
}

fn normalize_line_endings(text: &str) -> String {
    text.replace("\r\n", "\n").replace('\r', "\n")
}

/// Decode a text file, optionally forcing an encoding for an explicit reopen action.
/// Without an override, BOM wins, then valid UTF-8, then strict GBK fallback.
pub fn decode_file(
    bytes: &[u8],
    encoding_override: Option<TextEncoding>,
) -> Result<DecodedTextFile, DecodeError> {
    let (encoding, bom, payload) = if let Some(encoding) = encoding_override {
        let (bom, payload) = strip_matching_bom(bytes, encoding);
        (encoding, bom, payload)
    } else if bytes.starts_with(&[0x00, 0x00, 0xFE, 0xFF])
        || bytes.starts_with(&[0xFF, 0xFE, 0x00, 0x00])
    {
        return Err(DecodeError::UnsupportedEncoding("UTF-32".to_string()));
    } else if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) {
        (TextEncoding::Utf8, true, &bytes[3..])
    } else if bytes.starts_with(&[0xFF, 0xFE]) {
        (TextEncoding::Utf16Le, true, &bytes[2..])
    } else if bytes.starts_with(&[0xFE, 0xFF]) {
        (TextEncoding::Utf16Be, true, &bytes[2..])
    } else if std::str::from_utf8(bytes).is_ok() {
        (TextEncoding::Utf8, false, bytes)
    } else {
        (TextEncoding::Gbk, false, bytes)
    };

    let decoded = decode_bytes(payload, encoding, bom)?;
    if decoded.contains('\0') {
        return Err(DecodeError::BinaryContent);
    }
    let line_ending = detect_line_ending(&decoded);
    Ok(DecodedTextFile {
        text: normalize_line_endings(&decoded),
        options: TextFileOptions {
            encoding,
            bom,
            line_ending,
        },
    })
}

/// Encode canonical-LF editor text to the selected on-disk charset and EOL.
pub fn encode_file(text: &str, options: TextFileOptions) -> Result<Vec<u8>, EncodeError> {
    if options.encoding == TextEncoding::Gbk && options.bom {
        return Err(EncodeError::InvalidOptions("GBK 不支持 BOM".to_string()));
    }
    let normalized = normalize_line_endings(text);
    let eol_text = match options.line_ending {
        LineEnding::Lf => Cow::Borrowed(normalized.as_str()),
        LineEnding::CrLf => Cow::Owned(normalized.replace('\n', "\r\n")),
    };

    let mut bytes = match options.encoding {
        TextEncoding::Utf8 => eol_text.as_bytes().to_vec(),
        TextEncoding::Utf16Le => eol_text.encode_utf16().flat_map(u16::to_le_bytes).collect(),
        TextEncoding::Utf16Be => eol_text.encode_utf16().flat_map(u16::to_be_bytes).collect(),
        TextEncoding::Gbk => {
            let (encoded, _, had_errors) = GBK.encode(&eol_text);
            if had_errors {
                return Err(EncodeError::UnrepresentableCharacters(
                    options.encoding.id().to_string(),
                ));
            }
            encoded.into_owned()
        }
    };

    if options.bom {
        let mut with_bom = match options.encoding {
            TextEncoding::Utf8 => vec![0xEF, 0xBB, 0xBF],
            TextEncoding::Utf16Le => vec![0xFF, 0xFE],
            TextEncoding::Utf16Be => vec![0xFE, 0xFF],
            TextEncoding::Gbk => unreachable!("GBK BOM rejected above"),
        };
        with_bom.append(&mut bytes);
        bytes = with_bom;
    }
    Ok(bytes)
}

#[derive(Debug)]
pub enum SaveError {
    NoParentDir(String),
    ReadOnlyTarget(String),
    TargetChanged(String),
    InspectTargetFailed(String, std::io::Error),
    CreateTempFailed(String, std::io::Error),
    WriteFailed(String, std::io::Error),
    SyncFailed(String, std::io::Error),
    RenameFailed(String, std::io::Error),
    InvalidOptions(String),
    UnrepresentableCharacters(String),
}

impl std::fmt::Display for SaveError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SaveError::NoParentDir(p) => write!(f, "目标没有父目录: {p}"),
            SaveError::ReadOnlyTarget(p) => write!(f, "目标文件是只读文件: {p}"),
            SaveError::TargetChanged(p) => write!(f, "目标文件已变化: {p}"),
            SaveError::InspectTargetFailed(p, e) => write!(f, "检查保存目标失败 ({p}): {e}"),
            SaveError::CreateTempFailed(p, e) => write!(f, "创建临时文件失败 ({p}): {e}"),
            SaveError::WriteFailed(p, e) => write!(f, "写入失败 ({p}): {e}"),
            SaveError::SyncFailed(p, e) => write!(f, "fsync 失败 ({p}): {e}"),
            SaveError::RenameFailed(p, e) => write!(f, "原子改名失败 ({p}): {e}"),
            SaveError::InvalidOptions(detail) => write!(f, "无效的文本文件选项: {detail}"),
            SaveError::UnrepresentableCharacters(encoding) => {
                write!(f, "当前文本包含无法用 {encoding} 表示的字符")
            }
        }
    }
}

fn temp_path(parent: &Path, target: &Path) -> PathBuf {
    static NEXT_TEMP: AtomicU64 = AtomicU64::new(0);
    let sequence = NEXT_TEMP.fetch_add(1, Ordering::Relaxed);
    let pid = std::process::id();
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.subsec_nanos())
        .unwrap_or(0);
    let name = target
        .file_name()
        .map(|n| format!(".{}.tmp{pid}-{nanos:x}-{sequence:x}", n.to_string_lossy()))
        .unwrap_or_else(|| format!(".alula-tmp{pid}-{nanos:x}-{sequence:x}"));
    parent.join(name)
}

/// 原子保存：写同目录临时文件并 fsync 后 rename 覆盖目标。
pub fn atomic_save(path: &str, content: &str) -> Result<(), SaveError> {
    atomic_save_bytes(path, content.as_bytes())
}

/// 原子保存并按指定编码、BOM 与 EOL 生成文件字节。
pub fn atomic_save_with_options(
    path: &str,
    content: &str,
    options: TextFileOptions,
) -> Result<(), SaveError> {
    let bytes = encode_file(content, options).map_err(|e| match e {
        EncodeError::InvalidOptions(detail) => SaveError::InvalidOptions(detail),
        EncodeError::UnrepresentableCharacters(encoding) => {
            SaveError::UnrepresentableCharacters(encoding)
        }
    })?;
    atomic_save_bytes(path, &bytes)
}

pub const LOCAL_HISTORY_RESTORE_LIMIT: usize = 16 * 1024 * 1024;

/// Replace an existing regular file with the exact snapshot bytes, provided
/// its current bytes still match the version shown at confirmation time.
pub fn restore_snapshot(path: &str, snapshot: &str, expected: &[u8]) -> Result<(), SaveError> {
    let bytes = read_restore_snapshot(snapshot)?;
    write_replacement(path, &bytes, SaveTarget::Matching(expected))
}

/// Publish exact snapshot bytes at an absent path without replacing another entry.
pub fn restore_missing_snapshot(path: &str, snapshot: &str) -> Result<(), SaveError> {
    let bytes = read_restore_snapshot(snapshot)?;
    write_replacement(path, &bytes, SaveTarget::Missing)
}

fn read_restore_snapshot(snapshot: &str) -> Result<Vec<u8>, SaveError> {
    let inspect = |error| SaveError::InspectTargetFailed(snapshot.to_string(), error);
    let file = std::fs::File::open(snapshot).map_err(inspect)?;
    let mut bytes = Vec::new();
    file.take((LOCAL_HISTORY_RESTORE_LIMIT + 1) as u64)
        .read_to_end(&mut bytes)
        .map_err(inspect)?;
    if bytes.len() > LOCAL_HISTORY_RESTORE_LIMIT {
        return Err(inspect(std::io::Error::new(
            std::io::ErrorKind::InvalidData,
            "local history snapshot exceeds 16 MiB",
        )));
    }
    Ok(bytes)
}

enum SaveTarget<'a> {
    Unchecked,
    Matching(&'a [u8]),
    Missing,
}

fn atomic_save_bytes(path: &str, bytes: &[u8]) -> Result<(), SaveError> {
    write_replacement(path, bytes, SaveTarget::Unchecked)
}

fn verify_restore_target(path: &Path, expected: &[u8]) -> Result<(), SaveError> {
    let changed = || SaveError::TargetChanged(path.display().to_string());
    let inspect = |error| SaveError::InspectTargetFailed(path.display().to_string(), error);
    let metadata = path.symlink_metadata().map_err(inspect)?;
    if !metadata.is_file() || metadata.len() != expected.len() as u64 {
        return Err(changed());
    }
    let mut current = std::fs::File::open(path).map_err(inspect)?;
    let mut buffer = [0u8; 8192];
    for chunk in expected.chunks(buffer.len()) {
        let read = &mut buffer[..chunk.len()];
        current.read_exact(read).map_err(inspect)?;
        if read != chunk {
            return Err(changed());
        }
    }
    if current.read(&mut buffer[..1]).map_err(inspect)? != 0 {
        return Err(changed());
    }
    Ok(())
}

fn write_replacement(path: &str, bytes: &[u8], policy: SaveTarget<'_>) -> Result<(), SaveError> {
    let requested = Path::new(path);
    // A rename over the alias would destroy the link. Resolve the final link
    // and stage the replacement beside its target, including across volumes.
    let resolved;
    let inspect_error = |error| SaveError::InspectTargetFailed(path.to_string(), error);
    let (target, metadata) = match requested.symlink_metadata() {
        Ok(_) if matches!(policy, SaveTarget::Missing) => {
            return Err(SaveError::TargetChanged(path.to_string()));
        }
        Ok(link) if matches!(policy, SaveTarget::Matching(_)) && !link.is_file() => {
            return Err(SaveError::TargetChanged(path.to_string()));
        }
        Ok(link) if link.is_symlink() => {
            resolved = requested.canonicalize().map_err(inspect_error)?;
            let metadata = resolved.metadata().map_err(inspect_error)?;
            (resolved.as_path(), Some(metadata))
        }
        Ok(metadata) => (requested, Some(metadata)),
        Err(error)
            if !matches!(policy, SaveTarget::Matching(_))
                && error.kind() == std::io::ErrorKind::NotFound =>
        {
            (requested, None)
        }
        Err(error) => return Err(inspect_error(error)),
    };
    if let Some(metadata) = &metadata {
        if metadata.is_dir() {
            return Err(inspect_error(std::io::ErrorKind::IsADirectory.into()));
        }
        if !metadata.is_file() {
            return Err(inspect_error(std::io::Error::new(
                std::io::ErrorKind::InvalidInput,
                "save target is not a regular file",
            )));
        }
        if metadata.permissions().readonly() {
            return Err(SaveError::ReadOnlyTarget(path.to_string()));
        }
        // Replacing an entry needs directory permissions, which alone could
        // allow overwriting a file the caller has no permission to write.
        std::fs::OpenOptions::new()
            .write(true)
            .open(target)
            .map_err(inspect_error)?;
    }
    let Some(parent) = target.parent().filter(|p| !p.as_os_str().is_empty()) else {
        return Err(SaveError::NoParentDir(path.to_string()));
    };
    let tmp = temp_path(parent, target);
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    if metadata.is_some() {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = options
        .open(&tmp)
        .map_err(|e| SaveError::CreateTempFailed(tmp.display().to_string(), e))?;
    let write_result = (|| {
        file.write_all(bytes)
            .map_err(|e| SaveError::WriteFailed(tmp.display().to_string(), e))?;
        #[cfg(unix)]
        if let Some(metadata) = metadata {
            use std::os::unix::fs::PermissionsExt;
            let mode = metadata.permissions().mode() & 0o777;
            file.set_permissions(std::fs::Permissions::from_mode(mode))
                .map_err(|e| SaveError::WriteFailed(tmp.display().to_string(), e))?;
        }
        file.sync_all()
            .map_err(|e| SaveError::SyncFailed(tmp.display().to_string(), e))
    })();
    drop(file);
    let write_result = write_result.and_then(|()| {
        if let SaveTarget::Matching(expected) = policy {
            verify_restore_target(target, expected)?;
        }
        Ok(())
    });
    if let Err(error) = write_result {
        let _ = std::fs::remove_file(&tmp);
        return Err(error);
    }

    if matches!(policy, SaveTarget::Missing) {
        // Publishing the staged inode as a new directory entry is atomic and
        // fails if any file, directory or link appeared after the initial check.
        let published = std::fs::hard_link(&tmp, target);
        let _ = std::fs::remove_file(&tmp);
        return published.map_err(|error| {
            if error.kind() == std::io::ErrorKind::AlreadyExists {
                SaveError::TargetChanged(path.to_string())
            } else {
                SaveError::RenameFailed(format!("{} -> {}", tmp.display(), target.display()), error)
            }
        });
    }

    if let Err(e) = std::fs::rename(&tmp, target) {
        let _ = std::fs::remove_file(&tmp);
        return Err(SaveError::RenameFailed(
            format!("{} -> {}", tmp.display(), target.display()),
            e,
        ));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmpdir(_name: &str) -> tempfile::TempDir {
        tempfile::tempdir().unwrap()
    }

    #[cfg(windows)]
    #[allow(clippy::permissions_set_readonly_false)] // Clear only the Windows file attribute so TempDir can delete the fixture.
    fn clear_readonly_test_file(path: &std::path::Path) {
        let mut permissions = std::fs::metadata(path).unwrap().permissions();
        permissions.set_readonly(false);
        std::fs::set_permissions(path, permissions).unwrap();
    }

    #[test]
    fn save_creates_and_overwrites() {
        let td = tmpdir("doc-save");
        let target = td.path().join("out.txt");

        atomic_save(target.to_str().unwrap(), "第一版").unwrap();
        assert_eq!(std::fs::read_to_string(&target).unwrap(), "第一版");

        atomic_save(target.to_str().unwrap(), "第二版内容更长的内容").unwrap();
        assert_eq!(
            std::fs::read_to_string(&target).unwrap(),
            "第二版内容更长的内容"
        );

        // 目录内不应残留临时文件
        let leftovers: Vec<_> = std::fs::read_dir(td.path())
            .unwrap()
            .filter_map(|e| e.ok())
            .filter(|e| e.file_name().to_string_lossy().contains(".tmp"))
            .collect();
        assert!(leftovers.is_empty(), "残留临时文件: {leftovers:?}");
    }

    #[test]
    fn unicode_and_crlf_preserved() {
        let td = tmpdir("doc-uni");
        let target = td.path().join("u.txt");
        let content = "中文🦊emoji\r\n行二\r\n";
        atomic_save(target.to_str().unwrap(), content).unwrap();
        assert_eq!(std::fs::read_to_string(&target).unwrap(), content);
    }

    #[test]
    fn encoded_roundtrip_preserves_bom_eol_and_missing_final_newline() {
        let text = "你好 🦊\n第二行";
        let cases = [
            (
                TextFileOptions {
                    encoding: TextEncoding::Utf8,
                    bom: false,
                    line_ending: LineEnding::CrLf,
                },
                None,
            ),
            (
                TextFileOptions {
                    encoding: TextEncoding::Utf8,
                    bom: true,
                    line_ending: LineEnding::Lf,
                },
                None,
            ),
            (
                TextFileOptions {
                    encoding: TextEncoding::Utf16Le,
                    bom: true,
                    line_ending: LineEnding::CrLf,
                },
                None,
            ),
            (
                TextFileOptions {
                    encoding: TextEncoding::Utf16Be,
                    bom: true,
                    line_ending: LineEnding::Lf,
                },
                None,
            ),
            (
                TextFileOptions {
                    encoding: TextEncoding::Utf16Le,
                    bom: false,
                    line_ending: LineEnding::Lf,
                },
                Some(TextEncoding::Utf16Le),
            ),
            (
                TextFileOptions {
                    encoding: TextEncoding::Utf16Be,
                    bom: false,
                    line_ending: LineEnding::CrLf,
                },
                Some(TextEncoding::Utf16Be),
            ),
        ];

        for (options, override_encoding) in cases {
            let bytes = encode_file(text, options).unwrap();
            let decoded = decode_file(&bytes, override_encoding).unwrap();
            assert_eq!(decoded.text, text);
            assert_eq!(decoded.options, options);
            assert!(!decoded.text.ends_with('\n'));
        }
    }

    #[test]
    fn mixed_endings_use_the_first_style_and_normalize_all_lines() {
        let decoded = decode_file(b"a\r\nb\nc\r", None).unwrap();
        assert_eq!(decoded.text, "a\nb\nc\n");
        assert_eq!(decoded.options.line_ending, LineEnding::CrLf);
        let saved = encode_file(&decoded.text, decoded.options).unwrap();
        assert_eq!(saved, b"a\r\nb\r\nc\r\n");
    }

    #[test]
    fn gbk_roundtrip_and_unrepresentable_text_are_explicit() {
        let options = TextFileOptions {
            encoding: TextEncoding::Gbk,
            bom: false,
            line_ending: LineEnding::CrLf,
        };
        let bytes = encode_file("你好\n世界", options).unwrap();
        let decoded = decode_file(&bytes, None).unwrap();
        assert_eq!(decoded.text, "你好\n世界");
        assert_eq!(decoded.options, options);

        let error = encode_file("你好🦊", options).unwrap_err();
        assert!(matches!(error, EncodeError::UnrepresentableCharacters(_)));
    }

    #[test]
    fn unsupported_or_malformed_encodings_fail_without_replacement() {
        assert!(matches!(
            decode_file(&[0x00, 0x00, 0xFE, 0xFF, 0x00, 0x00, 0x00, 0x41], None),
            Err(DecodeError::UnsupportedEncoding(_))
        ));
        assert!(matches!(
            decode_file(&[0xFF, 0xFE, 0x41], None),
            Err(DecodeError::InvalidData(_))
        ));
    }

    #[test]
    fn no_parent_dir_rejected() {
        assert!(matches!(
            atomic_save("just-a-name.txt", "x"),
            Err(SaveError::NoParentDir(_))
        ));
    }

    #[cfg(unix)]
    #[test]
    fn save_through_symlink_preserves_link_and_target_permissions() {
        use std::os::unix::fs::{symlink, PermissionsExt};

        let td = tmpdir("doc-symlink");
        let target = td.path().join("中文 100%25 #.txt");
        let link = td.path().join("alias.txt");
        std::fs::write(&target, "original").unwrap();
        std::fs::set_permissions(&target, std::fs::Permissions::from_mode(0o640)).unwrap();
        symlink(target.file_name().unwrap(), &link).unwrap();

        atomic_save(link.to_str().unwrap(), "updated").unwrap();
        assert!(link.symlink_metadata().unwrap().is_symlink());
        assert_eq!(std::fs::read_to_string(&target).unwrap(), "updated");
        assert_eq!(
            target.metadata().unwrap().permissions().mode() & 0o777,
            0o640
        );

        std::fs::set_permissions(&target, std::fs::Permissions::from_mode(0o440)).unwrap();
        assert!(matches!(
            atomic_save(link.to_str().unwrap(), "rejected"),
            Err(SaveError::ReadOnlyTarget(_))
        ));
        assert_eq!(std::fs::read_to_string(&target).unwrap(), "updated");

        std::fs::remove_file(&target).unwrap();
        assert!(atomic_save(link.to_str().unwrap(), "rejected").is_err());
        assert!(link.symlink_metadata().unwrap().is_symlink());
        assert!(!target.exists());
    }

    #[test]
    fn read_only_target_is_rejected_before_replacement() {
        let td = tmpdir("doc-readonly");
        let target = td.path().join("readonly.txt");
        std::fs::write(&target, b"disk version").unwrap();

        #[cfg(unix)]
        let original_mode = {
            use std::os::unix::fs::PermissionsExt;
            std::fs::metadata(&target).unwrap().permissions().mode()
        };
        let mut permissions = std::fs::metadata(&target).unwrap().permissions();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            permissions.set_mode(original_mode & !0o222);
        }
        #[cfg(windows)]
        permissions.set_readonly(true);
        std::fs::set_permissions(&target, permissions).unwrap();

        assert!(matches!(
            atomic_save(target.to_str().unwrap(), "replacement"),
            Err(SaveError::ReadOnlyTarget(_))
        ));
        assert_eq!(std::fs::read(&target).unwrap(), b"disk version");

        #[cfg(unix)]
        let permissions = {
            use std::os::unix::fs::PermissionsExt;
            let mut permissions = std::fs::metadata(&target).unwrap().permissions();
            permissions.set_mode(original_mode);
            permissions
        };
        #[cfg(windows)]
        clear_readonly_test_file(&target);
        #[cfg(unix)]
        std::fs::set_permissions(&target, permissions).unwrap();
    }
}
