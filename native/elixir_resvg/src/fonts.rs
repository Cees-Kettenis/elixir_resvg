// Font database reuse adapted from mrdotb/resvg_nif (MIT).
use resvg::usvg::{FontdbResolver, fontdb};
use rustler::{Binary, Encoder, Env, NifMap, ResourceArc, Term};
use std::sync::{Arc, LazyLock};

#[derive(NifMap)]
pub struct FontOptions {
    skip_system_fonts: bool,
    font_files: Vec<String>,
    font_dirs: Vec<String>,
    serif_family: Option<String>,
    sans_serif_family: Option<String>,
    cursive_family: Option<String>,
    fantasy_family: Option<String>,
    monospace_family: Option<String>,
}

pub struct Fonts {
    db: Arc<fontdb::Database>,
    pub resolver: FontdbResolver,
}

#[rustler::resource_impl]
impl rustler::Resource for Fonts {}

impl Fonts {
    fn new(db: fontdb::Database) -> Self {
        let db = Arc::new(db);
        let copy = db.clone();
        Self {
            db,
            resolver: FontdbResolver::new(move || copy),
        }
    }
}

fn fallback(db: &mut fontdb::Database, system: bool) {
    // Some Linux hosts lack the default serif family.
    let query = fontdb::Query {
        families: &[
            fontdb::Family::Serif,
            fontdb::Family::Name("DejaVu Serif"),
            fontdb::Family::Name("Liberation Serif"),
            fontdb::Family::Name("Noto Serif"),
            fontdb::Family::Name("DejaVu Sans"),
            fontdb::Family::Name("Noto Sans"),
        ],
        ..Default::default()
    };
    let preferred = if system {
        db.query(&query).and_then(|id| db.face(id))
    } else {
        None
    };
    let family = preferred
        .or_else(|| db.faces().next())
        .and_then(|f| f.families.first())
        .map(|v| v.0.clone());
    if let Some(name) = family {
        db.set_serif_family(name);
    }
}

static SYSTEM: LazyLock<Arc<fontdb::Database>> = LazyLock::new(|| {
    let mut db = fontdb::Database::new();
    db.load_system_fonts();
    fallback(&mut db, true);
    Arc::new(db)
});

// Keep the system database lazy even for text that only occurs inside nested images.
pub static SYSTEM_RESOLVER: LazyLock<FontdbResolver> =
    LazyLock::new(|| FontdbResolver::new(|| SYSTEM.clone()));

#[rustler::nif(schedule = "DirtyCpu")]
fn font_database<'a>(
    env: Env<'a>,
    data: Vec<Binary<'a>>,
    opts: FontOptions,
) -> Result<Term<'a>, String> {
    let mut db = if opts.skip_system_fonts {
        fontdb::Database::new()
    } else {
        (**SYSTEM).clone()
    };
    for font in data {
        let before = db.len();
        db.load_font_data(font.as_slice().to_vec());
        if db.len() == before {
            return Err("Invalid font data".into());
        }
    }
    for path in opts.font_files {
        let before = db.len();
        db.load_font_file(path)
            .map_err(|e| format!("Error loading font file: {e}"))?;
        if db.len() == before {
            return Err("Invalid font file".into());
        }
    }
    for path in opts.font_dirs {
        if !std::path::Path::new(&path).is_dir() {
            return Err("Invalid font directory".into());
        }
        db.load_fonts_dir(path);
    }
    if let Some(name) = opts.serif_family {
        db.set_serif_family(name);
    } else {
        fallback(&mut db, !opts.skip_system_fonts);
    }
    if let Some(name) = opts.sans_serif_family {
        db.set_sans_serif_family(name);
    }
    if let Some(name) = opts.monospace_family {
        db.set_monospace_family(name);
    }
    if let Some(name) = opts.cursive_family {
        db.set_cursive_family(name);
    }
    if let Some(name) = opts.fantasy_family {
        db.set_fantasy_family(name);
    }
    Ok(ResourceArc::new(Fonts::new(db)).encode(env))
}

#[rustler::nif(schedule = "DirtyCpu")]
fn list_fonts(fonts: Term) -> Result<Vec<String>, rustler::Atom> {
    let custom;
    let db = if super::system() == fonts {
        &*SYSTEM
    } else if super::none() == fonts {
        return Ok(Vec::new());
    } else {
        custom = fonts
            .decode::<ResourceArc<Fonts>>()
            .map_err(|_| super::invalid_fonts())?;
        &custom.db
    };
    Ok(db
        .faces()
        .map(|face| {
            let path = match &face.source {
                fontdb::Source::File(path) => path.to_string_lossy().into_owned(),
                _ => "<memory>".to_string(),
            };
            // Match Elixir paths when fontdb appends a filename during directory scans.
            #[cfg(windows)]
            let path = path.replace('\\', "/");
            let names = face
                .families
                .iter()
                .map(|(name, lang)| {
                    format!("{} ({}, {})", name, lang.primary_language(), lang.region())
                })
                .collect::<Vec<_>>()
                .join("', '");
            format!(
                "{}: '{}', {}, {:?}, {:?}, {:?}",
                path, names, face.index, face.style, face.weight.0, face.stretch
            )
        })
        .collect())
}
