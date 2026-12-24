// OS driver for the MCP server: real mouse/keyboard/screen, no Electron.
// Coordinates are 0-999 across the main display, same as the Skyglide app,
// so a model can reuse what it sees in a screenshot. Every helper runs via
// execFile argv (never a shell string), so typed text cannot inject commands.
const { execFile } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

function run(cmd, args, input) {
  return new Promise((resolve) => {
    const child = execFile(cmd, args, { timeout: 15000, maxBuffer: 32 * 1024 * 1024 },
      (err, stdout) => resolve(err ? null : stdout));
    child.stdin.on('error', () => {});
    child.stdin.end(input || '');
  });
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const clamp999 = (v) => Math.min(999, Math.max(0, Math.round(Number(v) || 0)));

// 1x1 transparent PNG, only for the fake test driver.
const FAKE_PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=';

function fakeDriver() {
  const log = process.env.SKYGLIDE_MCP_FAKE_LOG;
  const note = (entry) => { if (log) fs.appendFileSync(log, JSON.stringify(entry) + '\n'); };
  return {
    async screenshot() { note({ tool: 'screenshot' }); return { data: FAKE_PNG, mimeType: 'image/png' }; },
    async click(x, y, button, clicks) { note({ tool: 'click', x, y, button, clicks }); return `clicked ${x},${y}`; },
    async type(text, pressEnter) { note({ tool: 'type', text, pressEnter }); return 'typed'; },
    async observe() {
      note({ tool: 'observe' });
      return { text: 'Active window: Fake (test driver)\nCursor: 500,500', data: FAKE_PNG, mimeType: 'image/png' };
    },
  };
}

// Cached 60 s: display size rarely changes, and a process spawn per click
// was half the click latency (162 ms measured, two xdotool spawns).
let sizeCache = null, sizeAt = 0;
async function linuxSize() {
  if (sizeCache && Date.now() - sizeAt < 60000) return sizeCache;
  const out = await run('xdotool', ['getdisplaygeometry']);
  const m = String(out || '').match(/(\d+)\s+(\d+)/);
  sizeCache = m ? { w: +m[1], h: +m[2] } : { w: 1920, h: 1080 };
  sizeAt = Date.now();
  return sizeCache;
}

function linuxDriver() {
  const px = async (x, y) => {
    const { w, h } = await linuxSize();
    return [Math.round(clamp999(x) / 999 * (w - 1)), Math.round(clamp999(y) / 999 * (h - 1))];
  };
  async function screenshot() {
    const { w, h } = await linuxSize();
    // First tool that exists wins; ffmpeg x11grab is the common fallback.
    // ffmpeg writes JPEG: measured 162 ms vs 281 ms for PNG in Xvfb.
    const tries = [
      ['grim', ['FILE.png'], 'image/png'],
      ['scrot', ['-o', 'FILE.png'], 'image/png'],
      ['gnome-screenshot', ['-f', 'FILE.png'], 'image/png'],
      ['import', ['-window', 'root', 'FILE.png'], 'image/png'],
      ['ffmpeg', ['-y', '-loglevel', 'error', '-f', 'x11grab',
        '-video_size', w + 'x' + h, '-i', process.env.DISPLAY || ':0',
        '-frames:v', '1', '-q:v', '6', 'FILE.jpg'], 'image/jpeg'],
    ];
    for (const [cmd, args, mimeType] of tries) {
      const file = path.join(os.tmpdir(),
        'skyglide-mcp-' + process.pid + (mimeType === 'image/jpeg' ? '.jpg' : '.png'));
      const realArgs = args.map((x) => x.replace('FILE.png', file).replace('FILE.jpg', file));
      if (await run(cmd, realArgs) !== null && fs.existsSync(file) && fs.statSync(file).size > 0) {
        const data = fs.readFileSync(file).toString('base64');
        fs.rmSync(file, { force: true });
        return { data, mimeType };
      }
    }
    throw new Error('no screenshot tool found — install grim (Wayland) or scrot (X11)');
  }
  return {
    screenshot,
    async click(x, y, button, clicks) {
      const [pxX, pxY] = await px(x, y);
      const btn = { left: 1, middle: 2, right: 3 }[button] || 1;
      const args = ['mousemove', String(pxX), String(pxY)];
      for (let i = 0; i < clicks; i++) args.push('click', String(btn));
      if (await run('xdotool', args) === null)
        throw new Error('xdotool failed — install xdotool (X11/XWayland only)');
      return `clicked ${clamp999(x)},${clamp999(y)}`;
    },
    async type(text, pressEnter) {
      if (await run('xdotool', ['type', '--clearmodifiers', '--delay', '0', '--', text]) === null)
        throw new Error('xdotool failed — install xdotool (X11/XWayland only)');
      if (pressEnter) await run('xdotool', ['key', 'Return']);
      return 'typed';
    },
    async observe() {
      const [title, mouse, shot] = await Promise.all([
        run('xdotool', ['getactivewindow', 'getwindowname']),
        run('xdotool', ['getmouselocation']),
        screenshot().catch((e) => ({ error: e.message })),
      ]);
      const text = 'Active window: ' + (String(title || '').trim() || 'unknown') +
        '\nCursor: ' + (String(mouse || '').trim() || 'unknown') +
        (shot.error ? '\nScreenshot unavailable: ' + shot.error : '');
      return { text, data: shot.data, mimeType: shot.mimeType };
    },
  };
}

function macDriver() {
  // screencapture is built in; clicks/typing go through System Events, which
  // needs the terminal/app running this server in Accessibility settings.
  const osa = async (script) => {
    if (await run('osascript', ['-e', script]) === null)
      throw new Error('osascript failed — allow Accessibility for the app running this server');
  };
  async function size() {
    const out = await run('osascript', ['-e',
      'tell application "Finder" to get bounds of window of desktop']);
    const m = String(out || '').match(/\d+,\s*\d+,\s*(\d+),\s*(\d+)/);
    return m ? { w: +m[1], h: +m[2] } : { w: 1440, h: 900 };
  }
  async function screenshot() {
    const file = path.join(os.tmpdir(), 'skyglide-mcp-' + process.pid + '.png');
    if (await run('screencapture', ['-x', file]) === null)
      throw new Error('screencapture failed — allow Screen Recording for the app running this server');
    const data = fs.readFileSync(file).toString('base64');
    fs.rmSync(file, { force: true });
    return { data, mimeType: 'image/png' };
  }
  return {
    screenshot,
    async click(x, y, button, clicks) {
      const { w, h } = await size();
      const pxX = Math.round(clamp999(x) / 999 * (w - 1));
      const pxY = Math.round(clamp999(y) / 999 * (h - 1));
      const kind = button === 'right' ? 'right click' : 'click';
      for (let i = 0; i < clicks; i++) {
        await osa(`tell application "System Events" to ${kind} at {${pxX}, ${pxY}}`);
        if (clicks > 1) await sleep(120);
      }
      return `clicked ${clamp999(x)},${clamp999(y)}`;
    },
    async type(text, pressEnter) {
      // Text travels via argv to a helper env var, never inside the script.
      const child = await new Promise((resolve) => {
        execFile('osascript', ['-e',
          'tell application "System Events" to keystroke (system attribute "SKYGLIDE_TYPE")'],
          { timeout: 15000, env: { ...process.env, SKYGLIDE_TYPE: text } },
          (err) => resolve(err ? null : 'ok'));
      });
      if (child === null) throw new Error('osascript failed — allow Accessibility for the app running this server');
      if (pressEnter) await osa('tell application "System Events" to key code 36');
      return 'typed';
    },
    async observe() {
      const [title, shot] = await Promise.all([
        run('osascript', ['-e',
          'tell application "System Events" to get name of first process whose frontmost is true']),
        screenshot().catch((e) => ({ error: e.message })),
      ]);
      const text = 'Active app: ' + (String(title || '').trim() || 'unknown') +
        (shot.error ? '\nScreenshot unavailable: ' + shot.error : '');
      return { text, data: shot.data, mimeType: shot.mimeType };
    },
  };
}

function windowsDriver() {
  // PowerShell + user32, same approach as windows/ps.js. Text is passed via
  // stdin, coordinates are validated numbers, so nothing is interpolated raw.
  const ps = (script, input) => run('powershell.exe',
    ['-NoProfile', '-NonInteractive', '-Command', script], input);
  const mouse = `
    Add-Type @"
    using System; using System.Runtime.InteropServices;
    public class M { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
      [DllImport("user32.dll")] public static extern void mouse_event(uint f,uint x,uint y,uint d,IntPtr e);
      [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i); }
"@`;
  async function screenshot() {
    const file = path.join(os.tmpdir(), 'skyglide-mcp-' + process.pid + '.png');
    const script = `Add-Type -AssemblyName System.Windows.Forms,System.Drawing;
      $b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;
      $bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height;
      $g=[System.Drawing.Graphics]::FromImage($bmp);
      $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size);
      $bmp.Save('${file.replace(/'/g, "''")}'); $g.Dispose(); $bmp.Dispose()`;
    if (await ps(script) === null || !fs.existsSync(file))
      throw new Error('screenshot failed via PowerShell');
    const data = fs.readFileSync(file).toString('base64');
    fs.rmSync(file, { force: true });
    return { data, mimeType: 'image/png' };
  }
  return {
    screenshot,
    async click(x, y, button, clicks) {
      const down = { left: 0x0002, right: 0x0008, middle: 0x0020 }[button] || 0x0002;
      const up = down * 2;
      const script = mouse + `
        $w=[M]::GetSystemMetrics(0); $h=[M]::GetSystemMetrics(1);
        [M]::SetCursorPos([int](${clamp999(x)}/999*($w-1)),[int](${clamp999(y)}/999*($h-1)));
        for($i=0;$i -lt ${clicks};$i++){ [M]::mouse_event(${down},0,0,0,[IntPtr]::Zero);
          Start-Sleep -Milliseconds 40; [M]::mouse_event(${up},0,0,0,[IntPtr]::Zero);
          Start-Sleep -Milliseconds 80 }`;
      if (await ps(script) === null) throw new Error('click failed via PowerShell');
      return `clicked ${clamp999(x)},${clamp999(y)}`;
    },
    async type(text, pressEnter) {
      const script = `Add-Type -AssemblyName System.Windows.Forms;
        $t=[Console]::In.ReadToEnd();
        [System.Windows.Forms.SendKeys]::SendWait(($t -replace '([+^%~(){}\\[\\]])','{$1}'))` +
        (pressEnter ? '; [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")' : '');
      if (await ps(script, text) === null) throw new Error('type failed via PowerShell');
      return 'typed';
    },
    async observe() {
      const [title, shot] = await Promise.all([
        ps(`Add-Type @"
          using System; using System.Runtime.InteropServices; using System.Text;
          public class W { [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
            [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n); }
"@; $s=New-Object System.Text.StringBuilder 256;
          [void][W]::GetWindowText([W]::GetForegroundWindow(),$s,256); $s.ToString()`),
        screenshot().catch((e) => ({ error: e.message })),
      ]);
      const text = 'Active window: ' + (String(title || '').trim() || 'unknown') +
        (shot.error ? '\nScreenshot unavailable: ' + shot.error : '');
      return { text, data: shot.data, mimeType: shot.mimeType };
    },
  };
}

function pickDriver() {
  if (process.env.SKYGLIDE_MCP_FAKE === '1') return fakeDriver();
  if (process.platform === 'darwin') return macDriver();
  if (process.platform === 'win32') return windowsDriver();
  return linuxDriver();
}

module.exports = { pickDriver, clamp999, FAKE_PNG };
