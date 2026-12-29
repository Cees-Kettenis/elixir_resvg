use super::{allocation_failed, png_encoding_failed};
use resvg::tiny_skia::Pixmap;
use rustler::{Atom, Binary, Env, NifMap, OwnedBinary, ResourceArc};

struct Bytes(Vec<u8>);

#[rustler::resource_impl]
impl rustler::Resource for Bytes {}

// The BEAM binary retains the original allocation through its last reader.
fn binary(env: Env<'_>, bytes: Vec<u8>) -> Binary<'_> {
    ResourceArc::new(Bytes(bytes)).make_binary(env, |b| &b.0)
}

pub fn rgba_binary(env: Env<'_>, canvas: Pixmap) -> Binary<'_> {
    binary(env, canvas.take_demultiplied())
}

// Consume the canvas so straight-alpha conversion can happen in place. Keep
// tiny-skia's PNG encoder settings for byte compatibility with resvg.
pub fn encode_png(env: Env<'_>, canvas: Pixmap) -> Result<Binary<'_>, Atom> {
    let mut output = Vec::new();
    let mut encoder = png::Encoder::new(&mut output, canvas.width(), canvas.height());
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header().map_err(|_| png_encoding_failed())?;
    writer
        .write_image_data(&canvas.take_demultiplied())
        .map_err(|_| png_encoding_failed())?;
    writer.finish().map_err(|_| png_encoding_failed())?;
    Ok(binary(env, output))
}

#[derive(NifMap)]
pub struct Rgb<'a> {
    pub width: u32,
    pub height: u32,
    pub rgb: Binary<'a>,
    pub alpha: Option<Binary<'a>>,
}

pub fn split_rgb<'a>(env: Env<'a>, canvas: &Pixmap) -> Result<Rgb<'a>, Atom> {
    let pixels = canvas.pixels();
    let mut rgb = OwnedBinary::new(pixels.len() * 3).ok_or_else(allocation_failed)?;
    let mut alpha: Option<OwnedBinary> = None;
    let (colors, _) = rgb.as_mut_slice().as_chunks_mut::<3>();
    for (index, (dst, pixel)) in colors.iter_mut().zip(pixels).enumerate() {
        let color = pixel.demultiply();
        *dst = [color.red(), color.green(), color.blue()];
        if !pixel.is_opaque() && alpha.is_none() {
            let mut mask = OwnedBinary::new(pixels.len()).ok_or_else(allocation_failed)?;
            mask.as_mut_slice()[..index].fill(255);
            alpha = Some(mask);
        }
        if let Some(mask) = &mut alpha {
            mask.as_mut_slice()[index] = color.alpha();
        }
    }
    Ok(Rgb {
        width: canvas.width(),
        height: canvas.height(),
        rgb: rgb.release(env),
        alpha: alpha.map(|mask| mask.release(env)),
    })
}

#[derive(rustler::NifUnitEnum)]
pub enum Format {
    Png,
    Rgba,
    Rgb,
    Image,
}

#[derive(NifMap)]
pub struct Rgba<'a> {
    pub width: u32,
    pub height: u32,
    pub data: Binary<'a>,
}

pub fn finish(env: Env<'_>, canvas: Pixmap, format: Format) -> Result<rustler::Term<'_>, Atom> {
    use rustler::Encoder;
    Ok(match format {
        Format::Png => encode_png(env, canvas)?.encode(env),
        Format::Rgba => Rgba {
            width: canvas.width(),
            height: canvas.height(),
            data: rgba_binary(env, canvas),
        }
        .encode(env),
        Format::Rgb => split_rgb(env, &canvas)?.encode(env),
        Format::Image => crate::image::handle(env, canvas),
    })
}
