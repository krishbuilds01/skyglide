// Multi-monitor picker, shared by Linux and Windows. By default Skyglide
// looks at (and clicks on) the display under the cursor; look_display pins
// another monitor so "what's on my second screen?" works without moving
// the mouse there first. Pure logic over Electron display objects so it
// unit-tests without a screen: { id, bounds: {x,y,width,height} }.

// The display screenshots and 0-999 coordinates refer to: the pinned one
// while it still exists (unplug-safe), else the cursor's display.
function activeDisplay(displays, pinnedId, cursorDisplay) {
  if (pinnedId != null) {
    const pinned = (displays || []).find((d) => String(d.id) === String(pinnedId));
    if (pinned) return pinned;
  }
  return cursorDisplay || (displays || [])[0] || null;
}

// 1-based index the model/user says ("display 2"); 0 unpins (follow cursor).
// Returns { pinnedId, message } or { error }.
function lookDisplay(displays, index) {
  const list = displays || [];
  if (!Number.isInteger(index))
    return { error: 'error: display index must be a whole number (1, 2, ...; 0 follows the cursor)' };
  if (index === 0)
    return { pinnedId: null, message: 'following the cursor display again — look_again to see it' };
  const d = list[index - 1];
  if (!d)
    return { error: 'error: no display ' + index + ' — this machine has ' +
      list.length + ' display(s); list_displays shows them' };
  return { pinnedId: d.id, message: 'looking at display ' + index + ' (' +
    (d.bounds?.width || '?') + 'x' + (d.bounds?.height || '?') + ') — screenshots and clicks now ' +
    'refer to it; look_again to see it, look_display 0 to follow the cursor' };
}

function describeDisplays(displays, cursorId, pinnedId) {
  const list = displays || [];
  if (!list.length) return 'error: no displays found';
  return list.map((d, i) => 'display ' + (i + 1) + ': ' +
    (d.bounds?.width || '?') + 'x' + (d.bounds?.height || '?') +
    ' at ' + (d.bounds?.x ?? '?') + ',' + (d.bounds?.y ?? '?') +
    (String(d.id) === String(cursorId) ? ' (cursor here)' : '') +
    (pinnedId != null && String(d.id) === String(pinnedId) ? ' (pinned)' : '')
  ).join('\n') + (pinnedId == null ? '\nSkyglide follows the cursor display; look_display N pins one.' : '');
}

module.exports = { activeDisplay, lookDisplay, describeDisplays };
