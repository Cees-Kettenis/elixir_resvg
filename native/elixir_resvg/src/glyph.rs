use super::canvas::{Matrix, Rgba, invalid_command, paint};
use crate::allocation_failed;
use resvg::tiny_skia::{FillRule, Mask, Path, Pixmap, PixmapPaint, Transform};
use rustler::{Atom, ResourceArc, Term};
use std::sync::{Arc, Mutex};

// Up to four subpixel placements per outline, at most 64 KiB total.
// There is no process-wide cache. Dropping the path also drops its rasters.
struct Entry {
    local: Transform,
    color: Rgba,
    pixels: Arc<Pixmap>,
}

pub struct Prepared {
    pub path: Path,
    cache: Mutex<Vec<Entry>>,
}

#[rustler::resource_impl]
impl rustler::Resource for Prepared {}

#[rustler::nif(schedule = "DirtyCpu")]
fn prepare_path(segments: Term) -> Result<ResourceArc<Prepared>, Atom> {
    Ok(ResourceArc::new(Prepared {
        path: super::canvas::build_path(segments)?,
        cache: Mutex::default(),
    }))
}

pub fn concat(parent: Transform, (a, b, c, d, e, f): Matrix) -> Result<Transform, Atom> {
    let result = parent.pre_concat(Transform::from_row(a, b, c, d, e, f));
    if !result.is_valid() || result.invert().is_none() {
        return Err(invalid_command());
    }
    Ok(result)
}

impl Prepared {
    fn cached(&self, local: Transform, color: Rgba) -> Option<Arc<Pixmap>> {
        let cache = self.cache.try_lock().ok()?;
        cache
            .iter()
            .find(|e| e.local == local && e.color == color)
            .map(|e| e.pixels.clone())
    }

    pub fn draw(
        &self,
        canvas: &mut Pixmap,
        transform: Transform,
        color: Rgba,
        mask: Option<&Mask>,
    ) -> Result<(), Atom> {
        let paint = paint(color)?;
        let bounds = self
            .path
            .bounds()
            .transform(transform)
            .ok_or_else(invalid_command)?;
        let (x, y) = (bounds.left().floor(), bounds.top().floor());
        let w = bounds.right().ceil() - x;
        let h = bounds.bottom().ceil() - y;
        if x >= canvas.width() as f32
            || y >= canvas.height() as f32
            || bounds.right() <= 0.0
            || bounds.bottom() <= 0.0
        {
            return Ok(());
        }
        // Use direct coverage when the viewport or a clip cuts the glyph.
        // Clipping after rasterization can change antialiasing at the edge.
        if x < 0.0
            || y < 0.0
            || bounds.right() > canvas.width() as f32
            || bounds.bottom() > canvas.height() as f32
            || mask.is_some()
            || transform.has_skew()
            || !(1.0..=64.0).contains(&w)
            || !(1.0..=64.0).contains(&h)
        {
            canvas.fill_path(&self.path, &paint, FillRule::Winding, transform, mask);
            return Ok(());
        }
        // Preserve fractional positioning. Never round the glyph advance.
        let local = transform.post_translate(-x, -y);
        let pixels = if let Some(hit) = self.cached(local, color) {
            hit
        } else {
            let mut tile = Pixmap::new(w as u32, h as u32).ok_or_else(allocation_failed)?;
            tile.fill_path(&self.path, &paint, FillRule::Winding, local, None);
            let pixels = Arc::new(tile);
            if let Ok(mut cache) = self.cache.try_lock() {
                if cache.len() == 4 {
                    cache.remove(0);
                }
                cache.push(Entry {
                    local,
                    color,
                    pixels: pixels.clone(),
                });
            }
            pixels
        };
        canvas.draw_pixmap(
            x as i32,
            y as i32,
            pixels.as_ref().as_ref(),
            &PixmapPaint::default(),
            Transform::identity(),
            mask,
        );
        Ok(())
    }
}
