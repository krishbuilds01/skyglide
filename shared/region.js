// Screenshot-region ask: "what does that small text say?" The model names
// a region (0-999), the next observation is that region cropped and
// upscaled instead of the whole screen — small text becomes readable
// without sending a bigger full screenshot (accuracy up, tokens down).
// Pure crop math here; each platform cuts its own screenshot bitmap.

// Clamp a requested region into the screen. Min size keeps a degenerate
// 1px ask from returning an unreadable sliver; max keeps it a region.
function clampRegion(r) {
  const num = (v, d) => (Number.isFinite(+v) ? +v : d);
  let w = Math.min(999, Math.max(40, num(r?.w, 300)));
  let h = Math.min(999, Math.max(40, num(r?.h, 300)));
  // x,y may be the centre (what the model sees) or top-left; centre is
  // what "look at 500,300" means, so treat them as centre.
  let x = Math.min(999 - w / 2, Math.max(w / 2, num(r?.x, 500)));
  let y = Math.min(999 - h / 2, Math.max(h / 2, num(r?.y, 500)));
  return { x: Math.round(x - w / 2), y: Math.round(y - h / 2),
    w: Math.round(w), h: Math.round(h) };
}

// Region (0-999) -> pixel rect in an image of imgW x imgH.
function toPixels(region, imgW, imgH) {
  if (!(imgW > 0) || !(imgH > 0)) return { x: 0, y: 0, width: 1, height: 1 };
  // Clamp inside the image: x=999 used to start the crop at imgW (outside).
  const num = (v, d) => (Number.isFinite(+v) ? +v : d);
  const x = Math.min(imgW - 1, Math.max(0, Math.round(num(region?.x, 0) / 999 * imgW)));
  const y = Math.min(imgH - 1, Math.max(0, Math.round(num(region?.y, 0) / 999 * imgH)));
  return {
    x, y,
    width: Math.max(1, Math.min(imgW - x, Math.round(num(region?.w, 0) / 999 * imgW))),
    height: Math.max(1, Math.min(imgH - y, Math.round(num(region?.h, 0) / 999 * imgH))),
  };
}

// Note sent with the crop so coordinates stay in full-screen 0-999 space.
function regionNote(region) {
  return `[Zoomed region: x ${region.x}...${region.x + region.w}, ` +
    `y ${region.y}...${region.y + region.h} of the full screen. ` +
    'Coordinates for click/type are still full-screen 0-999.]';
}

module.exports = { clampRegion, toPixels, regionNote };
