use super::{
    external_image, fonts, invalid_encoding, invalid_fonts, invalid_options, invalid_svg, none,
    system,
};
use flate2::read::GzDecoder;
use resvg::usvg;
use rustler::{Atom, Binary, NifMap, ResourceArc, Term};
use std::{
    borrow::Cow,
    io::Read,
    path::{Component, Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
};

#[derive(NifMap)]
pub struct ParseOptions {
    width: Option<u32>,
    height: Option<u32>,
    dpi: f32,
    font_family: String,
    font_size: f32,
    languages: Vec<String>,
    shape_rendering: String,
    text_rendering: String,
    image_rendering: String,
    resources_dir: Option<String>,
    resources_root: Option<String>,
    skip_missing_images: bool,
    style_sheet: Option<String>,
    max_depth: u32,
    allow_dtd: bool,
}

const MAX_EXPANDED: u64 = 64 * 1024 * 1024;

fn decompress(bytes: &[u8]) -> Result<Cow<'_, [u8]>, Atom> {
    if !bytes.starts_with(&[0x1f, 0x8b]) {
        return Ok(Cow::Borrowed(bytes));
    }
    let mut decoded = Vec::new();
    GzDecoder::new(bytes)
        .take(MAX_EXPANDED + 1)
        .read_to_end(&mut decoded)
        .map_err(|_| invalid_svg())?;
    if decoded.len() as u64 > MAX_EXPANDED {
        return Err(super::svgz_too_large());
    }
    Ok(Cow::Owned(decoded))
}

struct Files {
    base: PathBuf,
    root: PathBuf,
}

impl Files {
    fn new(base: Option<String>, root: Option<String>) -> Option<Self> {
        let base = std::fs::canonicalize(base?).ok()?;
        let root = match root {
            Some(path) => std::fs::canonicalize(path).ok()?,
            None => base.clone(),
        };
        (base.is_dir() && base.starts_with(&root)).then_some(Self { base, root })
    }

    fn read(&self, href: &str) -> Option<Vec<u8>> {
        if href.contains(':') {
            return None;
        }
        let mut file = self.base.clone();
        for part in Path::new(href).components() {
            match part {
                Component::Normal(name) => file.push(name),
                Component::CurDir => (),
                Component::ParentDir if file != self.root => {
                    file.pop();
                }
                _ => return None,
            }
        }
        let file = file.canonicalize().ok()?;
        if !file.starts_with(&self.root) || !file.is_file() {
            return None;
        }
        std::fs::read(file).ok()
    }
}

pub fn parse(svg: Binary, fonts: Term, opts: ParseOptions) -> Result<usvg::Tree, Atom> {
    let bytes = decompress(svg.as_slice())?;
    let text = std::str::from_utf8(&bytes).map_err(|_| invalid_encoding())?;
    let xml = usvg::roxmltree::Document::parse_with_options(
        text,
        usvg::roxmltree::ParsingOptions {
            allow_dtd: opts.allow_dtd,
            ..Default::default()
        },
    )
    .map_err(|_| invalid_svg())?;
    let options = usvg::Options {
        dpi: opts.dpi,
        font_family: opts.font_family,
        font_size: opts.font_size,
        languages: opts.languages,
        shape_rendering: opts
            .shape_rendering
            .parse()
            .map_err(|_| invalid_options())?,
        text_rendering: opts.text_rendering.parse().map_err(|_| invalid_options())?,
        image_rendering: opts
            .image_rendering
            .parse()
            .map_err(|_| invalid_options())?,
        default_size: usvg::Size::from_wh(
            opts.width.unwrap_or(100) as f32,
            opts.height.unwrap_or(100) as f32,
        )
        .ok_or_else(invalid_options)?,
        style_sheet: opts.style_sheet,
        max_depth: opts.max_depth,
        resources_dir: None,
    };
    let files = Files::new(opts.resources_dir, opts.resources_root);
    let custom;
    let denied = AtomicBool::new(false);
    let mut resolvers = usvg::Resolvers::default();
    if system() == fonts {
        resolvers.font = &*fonts::SYSTEM_RESOLVER;
    } else if none() != fonts {
        custom = fonts
            .decode::<ResourceArc<fonts::Fonts>>()
            .map_err(|_| invalid_fonts())?;
        resolvers.font = &custom.resolver;
    }
    let data_resolver = usvg::ImageHrefResolver::default_data_resolver();
    resolvers.image_href.resolve_data = Box::new(move |mime, data, options, resolvers| {
        if data.starts_with(&[0x1f, 0x8b]) && matches!(mime, "image/svg+xml" | "text/plain") {
            let uncompressed = decompress(&data).ok()?.into_owned();
            data_resolver(mime, Arc::new(uncompressed), options, resolvers)
        } else {
            data_resolver(mime, data, options, resolvers)
        }
    });
    resolvers.image_href.resolve_string = Box::new(|href, options, resolvers| {
        if let Some(data) = files.as_ref().and_then(|f| f.read(href)) {
            // usvg sniffs raster formats and parses nested SVG with external lookups disabled.
            (resolvers.image_href.resolve_data)("text/plain", Arc::new(data), options, resolvers)
        } else {
            denied.store(true, Ordering::Relaxed);
            None
        }
    });
    let tree = usvg::Tree::from_xmltree(&xml, &options, &resolvers).map_err(|_| invalid_svg())?;
    if !opts.skip_missing_images && denied.load(Ordering::Relaxed) {
        return Err(external_image());
    }
    Ok(tree)
}
