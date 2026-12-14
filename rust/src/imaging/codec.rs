use crate::error::DocError;
use image::codecs::jpeg::JpegEncoder;
use image::{ColorType, DynamicImage, RgbImage};
use std::fs::{self, File};
use std::io::BufReader;
use std::path::Path;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::SystemTime;
use zune_jpeg::zune_core::bytestream::ZCursor;
use zune_jpeg::zune_core::colorspace::ColorSpace;
use zune_jpeg::zune_core::options::DecoderOptions;
use zune_jpeg::JpegDecoder;

pub struct CachedSourceEntry {
    path: String,
    file_len: u64,
    modified: Option<SystemTime>,
    pub full_rgb: RgbImage,
    preview_2048: OnceLock<RgbImage>,
}

impl CachedSourceEntry {
    pub fn preview_source(&self, max_dim: u32) -> &RgbImage {
        if max_dim <= 2048 && self.full_rgb.width().max(self.full_rgb.height()) > 2048 {
            self.preview_2048
                .get_or_init(|| crate::imaging::geometry::downscale_to_max_dim(&self.full_rgb, 2048))
        } else {
            &self.full_rgb
        }
    }
}

static LAST_SOURCE_CACHE: OnceLock<Mutex<Option<Arc<CachedSourceEntry>>>> = OnceLock::new();

/// Reads EXIF orientation tag (1..=8), defaulting to 1 when absent or unreadable.
pub fn read_exif_orientation(path: &Path) -> u32 {
    let Ok(file) = File::open(path) else {
        return 1;
    };
    let mut bufreader = BufReader::new(file);
    let Ok(exif) = exif::Reader::new().read_from_container(&mut bufreader) else {
        return 1;
    };
    exif.get_field(exif::Tag::Orientation, exif::In::PRIMARY)
        .and_then(|field| field.value.get_uint(0))
        .filter(|&v| (1..=8).contains(&v))
        .unwrap_or(1)
}

/// Fast header-only image dimensions adjusted for EXIF 90/270 orientation tags (5..=8).
pub fn get_image_dimensions_impl(path_str: &str) -> Result<(u32, u32), DocError> {
    let path = Path::new(path_str);
    if !path.exists() {
        return Err(DocError::FileNotFound(path_str.to_string()));
    }
    let (w, h) = image::image_dimensions(path)
        .map_err(|e| DocError::DecodeFailed(format!("{}: {}", path_str, e)))?;
    let orientation = read_exif_orientation(path);
    if (5..=8).contains(&orientation) {
        Ok((h, w))
    } else {
        Ok((w, h))
    }
}

/// Normalizes an RgbImage according to EXIF orientation tag 1..=8.
pub fn apply_exif_orientation(img: RgbImage, orientation: u32) -> RgbImage {
    match orientation {
        2 => image::imageops::flip_horizontal(&img),
        3 => image::imageops::rotate180(&img),
        4 => image::imageops::flip_vertical(&img),
        5 => {
            let flipped = image::imageops::flip_horizontal(&img);
            image::imageops::rotate270(&flipped)
        }
        6 => image::imageops::rotate90(&img),
        7 => {
            let flipped = image::imageops::flip_horizontal(&img);
            image::imageops::rotate90(&flipped)
        }
        8 => image::imageops::rotate270(&img),
        _ => img,
    }
}

/// Decodes JPEG (via SIMD zune-jpeg) or PNG/WebP (via image crate) into a shared upright RgbImage,
/// reusing the active editor page buffer when file path, size, and mtime match.
pub fn decode_rgb_entry_cached(path_str: &str) -> Result<Arc<CachedSourceEntry>, DocError> {
    let path = Path::new(path_str);
    let meta = fs::metadata(path).map_err(|_| DocError::FileNotFound(path_str.to_string()))?;
    let file_len = meta.len();
    let modified = meta.modified().ok();

    let cache = LAST_SOURCE_CACHE.get_or_init(|| Mutex::new(None));
    if let Ok(guard) = cache.lock() {
        if let Some(ref entry) = *guard {
            if entry.path == path_str && entry.file_len == file_len && entry.modified == modified {
                return Ok(Arc::clone(entry));
            }
        }
    }

    let full_rgb = decode_rgb_upright_uncached(path_str)?;
    let entry = Arc::new(CachedSourceEntry {
        path: path_str.to_string(),
        file_len,
        modified,
        full_rgb,
        preview_2048: OnceLock::new(),
    });
    if let Ok(mut guard) = cache.lock() {
        *guard = Some(Arc::clone(&entry));
    }
    Ok(entry)
}

/// Decodes JPEG (via SIMD zune-jpeg) or PNG/WebP (via image crate) into an owned upright RgbImage.
pub fn decode_rgb_upright_uncached(path_str: &str) -> Result<RgbImage, DocError> {
    let path = Path::new(path_str);
    if !path.exists() {
        return Err(DocError::FileNotFound(path_str.to_string()));
    }

    let orientation = read_exif_orientation(path);
    let bytes = fs::read(path).map_err(|e| DocError::IoError(format!("{}: {}", path_str, e)))?;

    let is_jpeg = bytes.len() >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    if is_jpeg {
        let opts = DecoderOptions::default().jpeg_set_out_colorspace(ColorSpace::RGB);
        let mut decoder = JpegDecoder::new_with_options(ZCursor::new(&bytes), opts);
        if let Ok(pixels) = decoder.decode() {
            if let Some((w, h)) = decoder.dimensions() {
                if let Some(rgb) = RgbImage::from_raw(w as u32, h as u32, pixels) {
                    return Ok(apply_exif_orientation(rgb, orientation));
                }
            }
        }
    }

    let dyn_img: DynamicImage = image::load_from_memory(&bytes)
        .map_err(|e| DocError::DecodeFailed(format!("{}: {}", path_str, e)))?;
    Ok(apply_exif_orientation(dyn_img.to_rgb8(), orientation))
}

/// Encodes an RgbImage to an in-memory JPEG buffer at the specified quality (1..=100).
pub fn encode_jpeg_bytes(img: &RgbImage, quality: u8) -> Result<Vec<u8>, DocError> {
    let q = quality.clamp(1, 100);
    let mut out = Vec::with_capacity((img.width() as usize * img.height() as usize) / 4 + 1024);
    let mut encoder = JpegEncoder::new_with_quality(&mut out, q);
    encoder
        .encode(img.as_raw(), img.width(), img.height(), ColorType::Rgb8.into())
        .map_err(|e| DocError::IoError(format!("Gagal mengenkode JPEG: {}", e)))?;
    Ok(out)
}

/// Atomically writes an RgbImage to disk as a JPEG via a temporary file rename.
pub fn write_jpeg_to_path(img: &RgbImage, output_path: &str, quality: u8) -> Result<(), DocError> {
    let bytes = encode_jpeg_bytes(img, quality)?;
    let out_path = Path::new(output_path);
    if let Some(parent) = out_path.parent() {
        if !parent.as_os_str().is_empty() && !parent.exists() {
            fs::create_dir_all(parent)
                .map_err(|e| DocError::IoError(format!("{}: {}", parent.display(), e)))?;
        }
    }
    let tmp_path = format!("{}.tmp", output_path);
    fs::write(&tmp_path, &bytes)
        .map_err(|e| DocError::IoError(format!("{}: {}", tmp_path, e)))?;
    fs::rename(&tmp_path, out_path).or_else(|_| {
        let res = fs::copy(&tmp_path, out_path).map(|_| ());
        let _ = fs::remove_file(&tmp_path);
        res.map_err(|e| DocError::IoError(format!("{}: {}", output_path, e)))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{ImageBuffer, Rgb};

    #[test]
    fn reads_header_dimensions_fast() {
        let dir = tempfile::tempdir().expect("tempdir");
        let img_path = dir.path().join("sample.jpg");
        let img: ImageBuffer<Rgb<u8>, Vec<u8>> =
            ImageBuffer::from_pixel(320, 240, Rgb([250, 250, 250]));
        img.save(&img_path).expect("save sample jpg");

        let dims = get_image_dimensions_impl(img_path.to_str().unwrap()).expect("read dims");
        assert_eq!(dims, (320, 240));
    }

    #[test]
    fn missing_file_returns_file_not_found() {
        let err = get_image_dimensions_impl("nonexistent_file_xyz_123.jpg").unwrap_err();
        assert!(matches!(err, DocError::FileNotFound(_)));
    }
}
