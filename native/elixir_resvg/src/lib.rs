mod fonts;
mod input;

use input::{ParseOptions, parse};
use resvg::{tiny_skia, usvg};
use rustler::{Atom, Binary, Env, NifMap, NifStruct, OwnedBinary, Term};

rustler::atoms! {
    system, none, invalid_fonts, invalid_svg, invalid_encoding, invalid_options, external_image,
    image_too_large, allocation_failed, png_encoding_failed, invalid_background, svgz_too_large,
    node_not_found, empty_drawing
}

type Bounds = (f32, f32, f32, f32);

fn coords(r: usvg::Rect) -> Bounds {
    (r.x(), r.y(), r.width(), r.height())
}

#[rustler::nif(schedule = "DirtyCpu")]
fn bounds(
    svg: Binary,
    id: Option<String>,
    fonts: Term,
    opts: ParseOptions,
) -> Result<Option<Bounds>, Atom> {
    let tree = parse(svg, fonts, opts)?;
    Ok(match id {
        Some(id) => tree
            .node_by_id(&id)
            .and_then(|node| node.abs_stroke_bounding_box()),
        None => tree.root().abs_layer_bounding_box().map(|r| r.to_rect()),
    }
    .map(coords))
}

#[derive(NifStruct)]
#[module = "ElixirResvg.Native.Node"]
struct Node {
    id: String,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
}

fn collect(group: &usvg::Group, recursive: bool, nodes: &mut Vec<Node>) {
    let round = |n: f32| {
        if recursive {
            (f64::from(n) * 1000.0).round() / 1000.0
        } else {
            f64::from((n * 1000.0).round() / 1000.0)
        }
    };
    for node in group.children() {
        if !node.id().is_empty() {
            let bbox = if recursive {
                node.abs_layer_bounding_box()
                    .map(|r| r.to_rect())
                    .or_else(|| node.abs_bounding_box())
            } else {
                node.abs_stroke_bounding_box()
            };
            if let Some(r) = bbox {
                nodes.push(Node {
                    id: node.id().into(),
                    x: round(r.x()),
                    y: round(r.y()),
                    width: round(r.width()),
                    height: round(r.height()),
                });
            }
        }
        if recursive && let usvg::Node::Group(child) = node {
            collect(child, true, nodes);
        }
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn nodes(svg: Binary, fonts: Term, opts: ParseOptions, recursive: bool) -> Result<Vec<Node>, Atom> {
    let tree = parse(svg, fonts, opts)?;
    let mut result = Vec::new();
    collect(tree.root(), recursive, &mut result);
    Ok(result)
}

#[derive(NifMap)]
struct Output {
    width: Option<u32>,
    height: Option<u32>,
    zoom: f64,
    background: Option<String>,
    max_pixels: u64,
    export_id: Option<String>,
    export_area_page: bool,
    export_area_drawing: bool,
}

impl Output {
    fn scale(&self, size: usvg::Size) -> f64 {
        let x = self.width.map(|x| f64::from(x) / f64::from(size.width()));
        let y = self.height.map(|y| f64::from(y) / f64::from(size.height()));
        match (x, y) {
            (Some(x), Some(y)) => x.min(y),
            (Some(x), None) => x,
            (None, Some(y)) => y,
            _ => self.zoom,
        }
    }
}

fn find_node<'a>(group: &'a usvg::Group, id: &str) -> Option<(&'a usvg::Node, usvg::Transform)> {
    for node in group.children() {
        if node.id() == id {
            return Some((node, group.abs_transform()));
        }
        if let usvg::Node::Group(child) = node
            && let Some(found) = find_node(child, id)
        {
            return Some(found);
        }
    }
    None
}

#[rustler::nif(schedule = "DirtyCpu")]
fn render<'a>(
    env: Env<'a>,
    svg: Binary<'a>,
    fonts: Term<'a>,
    opts: ParseOptions,
    out: Output,
    legacy_size: bool,
) -> Result<Binary<'a>, Atom> {
    let background = out
        .background
        .as_deref()
        .map(str::parse::<svgtypes::Color>)
        .transpose()
        .map_err(|_| invalid_background())?;
    let tree = parse(svg, fonts, opts)?;
    let mut size = tree.size();
    let mut origin = (0.0, 0.0);
    let mut selected = None;
    if let Some(id) = &out.export_id {
        let (node, parent) = find_node(tree.root(), id).ok_or_else(node_not_found)?;
        let bbox = node.abs_layer_bounding_box().ok_or_else(empty_drawing)?;
        if !out.export_area_page {
            size = bbox.size();
            origin = (bbox.x(), bbox.y());
        }
        selected = Some((node, parent, bbox));
    } else if out.export_area_drawing {
        let bbox = tree
            .root()
            .abs_layer_bounding_box()
            .ok_or_else(empty_drawing)?;
        size = bbox.size();
        origin = (bbox.x(), bbox.y());
    }
    let (x, y, sx, sy) = if legacy_size && selected.is_none() && !out.export_area_drawing {
        // The original Elixir API scales the rounded intrinsic dimensions.
        let base = size.to_int_size();
        let target = match (out.width, out.height) {
            (Some(w), Some(h)) => tiny_skia::IntSize::from_wh(w, h).map(|size| base.scale_to(size)),
            (Some(w), None) => base.scale_to_width(w),
            (None, Some(h)) => base.scale_to_height(h),
            _ => base.scale_by(out.zoom as f32),
        }
        .ok_or_else(invalid_options)?;
        let (x, y) = target.dimensions();
        (
            x,
            y,
            x as f32 / base.width() as f32,
            y as f32 / base.height() as f32,
        )
    } else {
        let scale = out.scale(size);
        let pixels = |n: f32| ((f64::from(n) * scale).ceil().max(1.0)) as u32;
        let x = pixels(size.width()).min(out.width.unwrap_or(u32::MAX));
        let y = pixels(size.height()).min(out.height.unwrap_or(u32::MAX));
        (x, y, scale as f32, scale as f32)
    };
    if x > 32768
        || y > 32768
        || u64::from(x) * u64::from(y) > out.max_pixels
        || !sx.is_finite()
        || !sy.is_finite()
        || sx <= 0.0
        || sy <= 0.0
    {
        return Err(image_too_large());
    }
    let mut canvas = tiny_skia::Pixmap::new(x, y).ok_or_else(allocation_failed)?;
    if let Some(c) = background {
        canvas.fill(tiny_skia::Color::from_rgba8(
            c.red, c.green, c.blue, c.alpha,
        ));
    }
    let transform = tiny_skia::Transform::from_scale(sx, sy).pre_translate(-origin.0, -origin.1);
    if let Some((node, parent, bbox)) = selected {
        // render_node subtracts the absolute bounding box internally. Restore it
        // before applying the ancestor transform and the requested viewport.
        let ts = transform
            .pre_concat(parent)
            .pre_translate(bbox.x(), bbox.y());
        resvg::render_node(node, ts, &mut canvas.as_mut()).ok_or_else(empty_drawing)?;
    } else {
        resvg::render(&tree, transform, &mut canvas.as_mut());
    }
    // Binary transfer adapted from mrdotb/resvg_nif (MIT).
    let png = canvas.encode_png().map_err(|_| png_encoding_failed())?;
    let mut binary = OwnedBinary::new(png.len()).ok_or_else(allocation_failed)?;
    binary.as_mut_slice().copy_from_slice(&png);
    Ok(binary.release(env))
}

rustler::init!("Elixir.ElixirResvg.Native");
