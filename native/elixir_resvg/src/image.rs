use crate::{allocation_failed, check_size, invalid_options, output};
use resvg::tiny_skia::{
    ColorU8, FilterQuality, IntRect, IntSize, Mask, MaskType, Pixmap, PixmapPaint, Transform,
};
use rustler::{
    Atom, Binary, Encoder, Env, NifStruct, NifTaggedEnum, NifUnitEnum, ResourceArc, Term,
};
use std::io::Cursor;

rustler::atoms! { invalid_image }

pub struct Raster(pub Pixmap);

#[rustler::resource_impl]
impl rustler::Resource for Raster {}

#[derive(NifStruct)]
#[module = "ElixirResvg.Image"]
struct Image {
    width: u32,
    height: u32,
    resource: ResourceArc<Raster>,
}

pub fn handle(env: Env<'_>, pixels: Pixmap) -> Term<'_> {
    Image {
        width: pixels.width(),
        height: pixels.height(),
        resource: ResourceArc::new(Raster(pixels)),
    }
    .encode(env)
}

fn get(term: Term) -> Result<ResourceArc<Raster>, Atom> {
    let image = term.decode::<Image>().map_err(|_| invalid_image())?;
    let pixels = &image.resource.0;
    if pixels.width() != image.width || pixels.height() != image.height {
        return Err(invalid_image());
    }
    Ok(image.resource)
}

#[derive(NifUnitEnum)]
pub enum Sampling {
    Nearest,
    Bilinear,
    Bicubic,
}

impl Sampling {
    pub fn paint(self) -> PixmapPaint {
        let quality = match self {
            Self::Nearest => FilterQuality::Nearest,
            Self::Bilinear => FilterQuality::Bilinear,
            Self::Bicubic => FilterQuality::Bicubic,
        };
        PixmapPaint {
            quality,
            ..PixmapPaint::default()
        }
    }
}

fn dimensions(width: u32, height: u32, max: u64) -> Result<IntSize, Atom> {
    check_size(width, height, max)?;
    IntSize::from_wh(width, height).ok_or_else(invalid_image)
}

fn from_pixels(term: Term, max: u64) -> Result<Pixmap, Atom> {
    if let Ok(output::Rgba {
        width,
        height,
        data,
    }) = term.decode()
    {
        dimensions(width, height, max)?;
        if data.len() != width as usize * height as usize * 4 {
            return Err(invalid_image());
        }
        let mut out = Pixmap::new(width, height).ok_or_else(allocation_failed)?;
        for (dst, &[r, g, b, a]) in out.pixels_mut().iter_mut().zip(data.as_chunks::<4>().0) {
            *dst = ColorU8::from_rgba(r, g, b, a).premultiply();
        }
        Ok(out)
    } else {
        let output::Rgb {
            width,
            height,
            rgb,
            alpha,
        } = term.decode().map_err(|_| invalid_image())?;
        dimensions(width, height, max)?;
        let n = width as usize * height as usize;
        if rgb.len() != n * 3 || alpha.is_some_and(|a| a.len() != n) {
            return Err(invalid_image());
        }
        let mut out = Pixmap::new(width, height).ok_or_else(allocation_failed)?;
        for (i, (dst, &[r, g, b])) in out
            .pixels_mut()
            .iter_mut()
            .zip(rgb.as_chunks::<3>().0)
            .enumerate()
        {
            *dst = ColorU8::from_rgba(r, g, b, alpha.map_or(255, |a| a[i])).premultiply();
        }
        Ok(out)
    }
}

// Validate dimensions before allocating the decoded raster. PNG's header
// reader and the pixel decoder see the same immutable input bytes.
fn decode(data: &[u8], max: u64) -> Result<Pixmap, Atom> {
    if data.starts_with(&[0xff, 0xd8]) {
        use zune_jpeg::zune_core::{colorspace::ColorSpace, options::DecoderOptions};
        let options = DecoderOptions::default()
            .jpeg_set_out_colorspace(ColorSpace::RGBA)
            .set_max_width(32768)
            .set_max_height(32768);
        let mut decoder = zune_jpeg::JpegDecoder::new_with_options(Cursor::new(data), options);
        decoder.decode_headers().map_err(|_| invalid_image())?;
        let info = decoder.info().ok_or_else(invalid_image)?;
        let size = dimensions(info.width.into(), info.height.into(), max)?;
        if decoder.output_colorspace() != Some(ColorSpace::RGBA) {
            return Err(invalid_image());
        }
        let pixels = decoder.decode().map_err(|_| invalid_image())?;
        Pixmap::from_vec(pixels, size).ok_or_else(invalid_image)
    } else {
        let mut decoder = png::Decoder::new(Cursor::new(data));
        let info = decoder.read_header_info().map_err(|_| invalid_image())?;
        dimensions(info.width, info.height, max)?;
        Pixmap::decode_png(data).map_err(|_| invalid_image())
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn image_new<'a>(env: Env<'a>, data: Term<'a>, max: u64) -> Result<Term<'a>, Atom> {
    let pixels = if let Ok(bytes) = data.decode::<Binary>() {
        decode(&bytes, max)?
    } else {
        from_pixels(data, max)?
    };
    Ok(handle(env, pixels))
}

pub fn draw(
    canvas: &mut Pixmap,
    source: Term,
    sampling: Sampling,
    transform: Transform,
    mask: Option<&Mask>,
    max: u64,
) -> Result<(), Atom> {
    let resource;
    let pixels;
    let source = if let Ok(image) = get(source) {
        resource = image;
        let p = &resource.0;
        check_size(p.width(), p.height(), max)?;
        p
    } else {
        pixels = from_pixels(source, max)?;
        &pixels
    };
    canvas.draw_pixmap(0, 0, source.as_ref(), &sampling.paint(), transform, mask);
    Ok(())
}

#[derive(NifTaggedEnum)]
enum Operation<'a> {
    Resize(u32, u32, Sampling, u64),
    Crop(u32, u32, u32, u32),
    ApplyMask(Term<'a>),
    Composite(Term<'a>, i32, i32),
    Convert(output::Format),
}

#[rustler::nif(schedule = "DirtyCpu")]
fn image_op<'a>(env: Env<'a>, image: Term<'a>, operation: Term<'a>) -> Result<Term<'a>, Atom> {
    let resource = get(image)?;
    let pixels = &resource.0;
    let (w, h) = (pixels.width(), pixels.height());
    let op = operation.decode().map_err(|_| invalid_options())?;
    let result = match op {
        Operation::Resize(width, height, sampling, max) => {
            dimensions(width, height, max)?;
            if (w, h) == (width, height) {
                return Ok(image);
            }
            let mut dst = Pixmap::new(width, height).ok_or_else(allocation_failed)?;
            let scale = Transform::from_scale(width as f32 / w as f32, height as f32 / h as f32);
            dst.draw_pixmap(0, 0, pixels.as_ref(), &sampling.paint(), scale, None);
            dst
        }
        Operation::Crop(x, y, width, height) => {
            if x >= w || y >= h || width > w - x || height > h - y {
                return Err(invalid_options());
            }
            let rect = IntRect::from_xywh(x as i32, y as i32, width, height)
                .ok_or_else(invalid_options)?;
            pixels.clone_rect(rect).ok_or_else(allocation_failed)?
        }
        Operation::ApplyMask(source) => {
            let mask = if let Ok(bytes) = source.decode::<Binary>() {
                if bytes.len() != pixels.pixels().len() {
                    return Err(invalid_image());
                }
                Mask::from_vec(
                    bytes.to_vec(),
                    IntSize::from_wh(w, h).ok_or_else(invalid_image)?,
                )
                .ok_or_else(invalid_image)?
            } else {
                let other = get(source)?;
                if (other.0.width(), other.0.height()) != (w, h) {
                    return Err(invalid_image());
                }
                Mask::from_pixmap(other.0.as_ref(), MaskType::Alpha)
            };
            let mut dst = pixels.clone();
            dst.apply_mask(&mask);
            dst
        }
        Operation::Composite(foreground, x, y) => {
            let other = get(foreground)?;
            if i64::from(x) + i64::from(other.0.width()) <= 0
                || i64::from(y) + i64::from(other.0.height()) <= 0
                || x >= w as i32
                || y >= h as i32
            {
                return Ok(image);
            }
            let mut dst = pixels.clone();
            dst.draw_pixmap(
                x,
                y,
                other.0.as_ref(),
                &PixmapPaint::default(),
                Transform::identity(),
                None,
            );
            dst
        }
        Operation::Convert(output::Format::Rgb) => {
            return Ok(output::split_rgb(env, pixels)?.encode(env));
        }
        Operation::Convert(output::Format::Image) => return Ok(image),
        Operation::Convert(format) => return output::finish(env, pixels.clone(), format),
    };
    Ok(handle(env, result))
}
