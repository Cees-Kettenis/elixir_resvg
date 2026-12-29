use super::{
    allocation_failed, background_color, check_size, glyph, image, image_too_large, output,
};
use resvg::tiny_skia::{FillRule, Mask, Paint, Path, PathBuilder, Pixmap, Rect, Stroke, Transform};
use rustler::{Atom, Env, NifTaggedEnum, NifUnitEnum, ResourceArc, Term};

rustler::atoms! { invalid_command }

pub type Rgba = (u32, u32, u32, u32);
pub type Matrix = (f32, f32, f32, f32, f32, f32);

#[derive(NifUnitEnum)]
enum Rule {
    Nonzero,
    EvenOdd,
}

impl From<Rule> for FillRule {
    fn from(rule: Rule) -> Self {
        match rule {
            Rule::Nonzero => Self::Winding,
            Rule::EvenOdd => Self::EvenOdd,
        }
    }
}

#[derive(NifTaggedEnum)]
enum Command<'a> {
    Glyph(ResourceArc<glyph::Prepared>, Matrix, Rgba),
    Fill(Term<'a>, Rgba, Rule),
    Stroke(Term<'a>, Rgba, f32),
    Image(Term<'a>, image::Sampling),
    Transform(Matrix, Term<'a>),
    Clip(Term<'a>, Rule, Term<'a>),
}

#[derive(NifTaggedEnum)]
enum Segment {
    MoveTo(f32, f32),
    LineTo(f32, f32),
    QuadTo(f32, f32, f32, f32),
    CubicTo(f32, f32, f32, f32, f32, f32),
    Rect(f32, f32, f32, f32),
    Close,
}

// Walk BEAM lists one cell at a time. Improper tails are input errors, and
// neither the whole page nor its image binaries need copying to decode them.
fn next<'a, T: rustler::Decoder<'a>>(list: &mut Term<'a>) -> Result<T, Atom> {
    let (head, tail) = list.list_get_cell().map_err(|_| invalid_command())?;
    *list = tail;
    head.decode().map_err(|_| invalid_command())
}

enum Outline {
    Inline(Path),
    Shared(ResourceArc<glyph::Prepared>),
}

impl std::ops::Deref for Outline {
    type Target = Path;
    fn deref(&self) -> &Path {
        match self {
            Self::Inline(p) => p,
            Self::Shared(p) => &p.path,
        }
    }
}

fn path(input: Term) -> Result<Outline, Atom> {
    if input.is_list() {
        build_path(input).map(Outline::Inline)
    } else {
        input
            .decode()
            .map(Outline::Shared)
            .map_err(|_| invalid_command())
    }
}

pub fn build_path(mut segments: Term) -> Result<Path, Atom> {
    let mut builder = PathBuilder::new();
    while !segments.is_empty_list() {
        match next(&mut segments)? {
            Segment::MoveTo(x, y) => builder.move_to(x, y),
            Segment::Rect(x, y, w, h) if w > 0.0 && h > 0.0 => {
                builder.push_rect(Rect::from_xywh(x, y, w, h).ok_or_else(invalid_command)?);
            }
            _ if builder.is_empty() => return Err(invalid_command()),
            Segment::LineTo(x, y) => builder.line_to(x, y),
            Segment::QuadTo(x1, y1, x, y) => builder.quad_to(x1, y1, x, y),
            Segment::CubicTo(x1, y1, x2, y2, x, y) => builder.cubic_to(x1, y1, x2, y2, x, y),
            Segment::Close => builder.close(),
            Segment::Rect(..) => return Err(invalid_command()),
        }
    }
    builder.finish().ok_or_else(invalid_command)
}

pub fn paint((r, g, b, a): Rgba) -> Result<Paint<'static>, Atom> {
    let byte = |v| u8::try_from(v).map_err(|_| invalid_command());
    let mut paint = Paint::default();
    paint.set_color_rgba8(byte(r)?, byte(g)?, byte(b)?, byte(a)?);
    Ok(paint)
}

// Scope transforms and clips without recursing on the NIF stack. A transform
// shares its parent's mask. Only clips allocate a new one-byte-per-pixel mask.
fn execute(canvas: &mut Pixmap, mut commands: Term, max_pixels: u64) -> Result<(), Atom> {
    let mut parents = Vec::new();
    let mut masks: Vec<Mask> = Vec::new();
    let mut transform = Transform::identity();
    loop {
        if commands.is_empty_list() {
            let Some((rest, previous, count)) = parents.pop() else {
                return Ok(());
            };
            commands = rest;
            transform = previous;
            masks.truncate(count);
            continue;
        }
        match next(&mut commands)? {
            Command::Glyph(outline, matrix, color) => {
                outline.draw(
                    canvas,
                    glyph::concat(transform, matrix)?,
                    color,
                    masks.last(),
                )?;
            }
            Command::Fill(p, color, rule) => {
                canvas.fill_path(
                    &*path(p)?,
                    &paint(color)?,
                    rule.into(),
                    transform,
                    masks.last(),
                );
            }
            Command::Stroke(p, color, width) => {
                if width <= 0.0 {
                    return Err(invalid_command());
                }
                let stroke = Stroke {
                    width,
                    ..Stroke::default()
                };
                canvas.stroke_path(&*path(p)?, &paint(color)?, &stroke, transform, masks.last());
            }
            Command::Image(input, sampling) => {
                image::draw(canvas, input, sampling, transform, masks.last(), max_pixels).map_err(
                    |error| {
                        if error == image_too_large() || error == allocation_failed() {
                            error
                        } else {
                            invalid_command()
                        }
                    },
                )?;
            }
            Command::Transform(matrix, children) => {
                parents.push((commands, transform, masks.len()));
                transform = glyph::concat(transform, matrix)?;
                commands = children;
            }
            Command::Clip(p, rule, children) => {
                parents.push((commands, transform, masks.len()));
                let (w, h) = (canvas.width(), canvas.height());
                if (masks.len() + 1) * w as usize * h as usize > 64 * 1024 * 1024 {
                    return Err(image_too_large());
                }
                let mut mask = Mask::new(w, h).ok_or_else(allocation_failed)?;
                mask.fill_path(&*path(p)?, rule.into(), true, transform);
                if let Some(parent) = masks.last() {
                    for (coverage, outer) in mask.data_mut().iter_mut().zip(parent.data()) {
                        *coverage = ((u16::from(*coverage) * u16::from(*outer) + 127) / 255) as u8;
                    }
                }
                masks.push(mask);
                commands = children;
            }
        }
        if parents.len() > 128 {
            return Err(invalid_command());
        }
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn draw<'a>(
    env: Env<'a>,
    width: u32,
    height: u32,
    commands: Term<'a>,
    background: Option<String>,
    max_pixels: u64,
    format: output::Format,
) -> Result<Term<'a>, Atom> {
    check_size(width, height, max_pixels)?;
    let background = background_color(background.as_deref())?;
    let mut canvas = Pixmap::new(width, height).ok_or_else(allocation_failed)?;
    if let Some(color) = background {
        canvas.fill(color);
    }
    execute(&mut canvas, commands, max_pixels)?;
    output::finish(env, canvas, format)
}
