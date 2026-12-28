import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const rootDir = path.resolve(__dirname, '..');
const engineDir = path.join(rootDir, 'rapih_engine');
const uiDir = path.join(rootDir, 'rapih_ui');

const args = process.argv.slice(2);
const isWeb = args.includes('--web');
const skipVsCheck = args.includes('--skip-vs-check');

function run(cmd, cmdArgs, options = {}) {
  const res = spawnSync(cmd, cmdArgs, {
    cwd: options.cwd || rootDir,
    stdio: options.stdio || 'inherit',
    shell: options.shell ?? false,
    env: options.env || process.env,
  });
  return res.status ?? 1;
}

function resolveBuiltEngineExe() {
  const candidates = [
    path.join(engineDir, 'target', 'release', 'rapih_engine.exe'),
    path.join(engineDir, 'target', 'x86_64-pc-windows-gnu', 'release', 'rapih_engine.exe'),
  ].filter((p) => fs.existsSync(p));

  if (candidates.length === 0) return null;
  candidates.sort((a, b) => fs.statSync(b).mtimeMs - fs.statSync(a).mtimeMs);
  return candidates[0];
}

function checkEngineNotLocked() {
  if (process.platform !== 'win32') return;
  const check = spawnSync('tasklist', ['/FI', 'IMAGENAME eq rapih_engine.exe', '/FO', 'CSV', '/NH'], {
    encoding: 'utf8',
    shell: false,
  });
  if (check.status === 0 && check.stdout && check.stdout.toLowerCase().includes('rapih_engine.exe')) {
    console.warn('[build] Warning: rapih_engine.exe is currently running.');
    console.warn('[build] Close running Rapih Euy / dev processes if Cargo hits a file lock.');
  }
}

function findClExe(vsPath) {
  const msvcRoot = path.join(vsPath, 'VC', 'Tools', 'MSVC');
  if (!fs.existsSync(msvcRoot)) return false;
  for (const ver of fs.readdirSync(msvcRoot)) {
    const candidates = [
      path.join(msvcRoot, ver, 'bin', 'Hostx64', 'x64', 'cl.exe'),
      path.join(msvcRoot, ver, 'bin', 'Hostx86', 'x64', 'cl.exe'),
    ];
    if (candidates.some((p) => fs.existsSync(p))) {
      return true;
    }
  }
  return false;
}

function hasWindows10Or11Sdk() {
  const roots = [
    path.join(process.env['ProgramFiles(x86)'] || 'C:\\Program Files (x86)', 'Windows Kits', '10', 'Include'),
    path.join(process.env.ProgramFiles || 'C:\\Program Files', 'Windows Kits', '10', 'Include'),
  ];
  return roots.some((inc) => fs.existsSync(inc) && fs.readdirSync(inc).some((v) => v.startsWith('10.0.')));
}

function inspectVsToolchain() {
  const pf86 = process.env['ProgramFiles(x86)'] || 'C:\\Program Files (x86)';
  const vswhere = path.join(pf86, 'Microsoft Visual Studio', 'Installer', 'vswhere.exe');
  if (!fs.existsSync(vswhere)) {
    return { ok: false, reason: 'Visual Studio Installer (vswhere.exe) not found.' };
  }

  const out = spawnSync(vswhere, ['-all', '-prerelease', '-products', '*', '-format', 'json'], {
    encoding: 'utf8',
    shell: false,
  });
  if (out.status !== 0 || !out.stdout) {
    return { ok: false, reason: 'Unable to query Visual Studio installations via vswhere.exe.' };
  }

  let instances = [];
  try {
    instances = JSON.parse(out.stdout);
  } catch {
    return { ok: false, reason: 'Failed to parse vswhere output.' };
  }

  if (!Array.isArray(instances) || instances.length === 0) {
    return { ok: false, reason: 'No Visual Studio 2022 / Build Tools instance found.' };
  }

  for (const inst of instances) {
    const installPath = inst.installationPath;
    if (!installPath) continue;
    const workloadCheck = spawnSync(
      vswhere,
      [
        '-all',
        '-prerelease',
        '-products',
        '*',
        '-requiresAny',
        '-requires',
        'Microsoft.VisualStudio.Workload.VCTools',
        'Microsoft.VisualStudio.Workload.NativeDesktop',
        '-format',
        'json',
      ],
      { encoding: 'utf8', shell: false },
    );
    let hasCppWorkload = false;
    try {
      const matched = JSON.parse(workloadCheck.stdout || '[]');
      hasCppWorkload = Array.isArray(matched) && matched.length > 0;
    } catch {
      hasCppWorkload = false;
    }

    const hasCl = findClExe(installPath);
    const hasCmake = fs.existsSync(
      path.join(installPath, 'Common7', 'IDE', 'CommonExtensions', 'Microsoft', 'CMake', 'CMake', 'bin', 'cmake.exe'),
    );
    const hasSdk = hasWindows10Or11Sdk();

    if (inst.isComplete && hasCppWorkload && hasCl && hasCmake && hasSdk) {
      return { ok: true, installPath };
    }

    const missing = [];
    if (!inst.isComplete) missing.push('incomplete VS installation (isComplete=false)');
    if (!hasCppWorkload) missing.push('Workload "Desktop development with C++" (Microsoft.VisualStudio.Workload.VCTools)');
    if (!hasCl) missing.push('MSVC C++ compiler (cl.exe)');
    if (!hasCmake) missing.push('CMake Tools for Windows');
    if (!hasSdk) missing.push('Windows 10/11 SDK');

    return {
      ok: false,
      installPath,
      hasSdk,
      reason: `Visual Studio at ${installPath} is missing: ${missing.join(', ')}.`,
    };
  }

  return { ok: false, reason: 'No valid Visual Studio installation detected.' };
}

function getDirStats(dir) {
  let bytes = 0;
  let files = 0;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      const sub = getDirStats(full);
      bytes += sub.bytes;
      files += sub.files;
    } else if (entry.isFile()) {
      bytes += fs.statSync(full).size;
      files += 1;
    }
  }
  return { bytes, files };
}

function formatBytes(bytes) {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

function locateWindowsReleaseDir() {
  const candidates = [
    path.join(uiDir, 'build', 'windows', 'x64', 'runner', 'Release'),
    path.join(uiDir, 'build', 'windows', 'runner', 'Release'),
  ];
  for (const dir of candidates) {
    if (!fs.existsSync(dir)) continue;
    if (fs.existsSync(path.join(dir, 'RapihEuy.exe')) || fs.existsSync(path.join(dir, 'rapih_ui.exe'))) {
      return dir;
    }
  }
  return null;
}

console.log('=== [1/3] Building Rust Backend (rapih_engine.exe --release) ===');
checkEngineNotLocked();
const engineStatus = run('node', [path.join('scripts', 'build-engine.mjs')]);
if (engineStatus !== 0) {
  console.error('[build] Failed to build rapih_engine.exe.');
  process.exit(engineStatus);
}

const builtEngineExe = resolveBuiltEngineExe();
if (!builtEngineExe) {
  console.error('[build] Could not find compiled rapih_engine.exe in target release directory.');
  process.exit(1);
}
console.log(`[build] Engine ready: ${builtEngineExe}`);

if (isWeb) {
  console.log('\n=== [2/3] Building Flutter Web Release ===');
  const webStatus = run('flutter', ['build', 'web', '--release'], { cwd: uiDir, shell: true });
  if (webStatus !== 0) {
    console.error('[build] flutter build web --release failed.');
    process.exit(webStatus);
  }

  console.log('\n=== [3/3] Packaging Standalone Web Bundle ===');
  const distWebDir = path.join(rootDir, 'dist', 'RapihEuyWeb');
  fs.rmSync(distWebDir, { recursive: true, force: true });
  fs.mkdirSync(distWebDir, { recursive: true });
  fs.cpSync(path.join(uiDir, 'build', 'web'), path.join(distWebDir, 'web'), { recursive: true });
  fs.copyFileSync(builtEngineExe, path.join(distWebDir, 'rapih_engine.exe'));

  const stats = getDirStats(distWebDir);
  console.log(`[build] Web bundle ready: ${distWebDir} (${stats.files} files, ${formatBytes(stats.bytes)})`);
  process.exit(0);
}

if (!skipVsCheck) {
  const vsCheck = inspectVsToolchain();
  if (!vsCheck.ok) {
    console.error('\n[build] Visual Studio Windows C++ toolchain is incomplete:');
    console.error(`        ${vsCheck.reason}`);
    console.error('[build] Run PowerShell as Administrator to finish setup onto D:\\VSBuildTools:');
    console.error('        powershell -ExecutionPolicy Bypass -File scripts\\setup-windows-toolchain.ps1');
    if (!vsCheck.hasSdk) {
      console.error('[build] (Pastikan ruang kosong di drive C: minimal ~4 GB untuk Windows SDK.)');
    }
    process.exit(1);
  }
}

console.log('\n=== [2/3] Building Flutter Windows Desktop App (Release) ===');
const winStatus = run('flutter', ['build', 'windows', '--release'], { cwd: uiDir, shell: true });
if (winStatus !== 0) {
  console.error('[build] flutter build windows --release failed.');
  console.error('[build] Run `flutter doctor -v` or `scripts\\setup-windows-toolchain.ps1` as Administrator.');
  process.exit(winStatus);
}

const releaseDir = locateWindowsReleaseDir();
if (!releaseDir) {
  console.error('[build] Flutter Windows build succeeded, but Release output folder was not found.');
  process.exit(1);
}

function maybeRefreshWindowsShortcuts() {
  if (process.platform !== 'win32') return;

  const shortcutScript = path.join(rootDir, 'scripts', 'install-shortcut.ps1');
  if (!fs.existsSync(shortcutScript)) return;

  const userProfile = process.env.USERPROFILE || '';
  const appData = process.env.APPDATA || '';
  const existingShortcutCandidates = [
    userProfile ? path.join(userProfile, 'Desktop', 'Rapih Euy.lnk') : '',
    appData ? path.join(appData, 'Microsoft', 'Windows', 'Start Menu', 'Programs', 'Rapih Euy.lnk') : '',
  ].filter(Boolean);

  if (existingShortcutCandidates.some((p) => fs.existsSync(p))) {
    const status = run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', shortcutScript]);
    if (status !== 0) {
      console.warn('[build] Warning: Failed to refresh existing Windows shortcuts. Run `npm run install:shortcut` manually.');
    }
  } else {
    console.log('[build] Tip: Run `npm run install:shortcut` to create Desktop & Start Menu shortcuts.');
  }
}

console.log('\n=== [3/3] Packaging Standalone Windows App ===');
const distAppDir = path.join(rootDir, 'dist', 'RapihEuy');
fs.rmSync(distAppDir, { recursive: true, force: true });
fs.mkdirSync(distAppDir, { recursive: true });
fs.cpSync(releaseDir, distAppDir, { recursive: true });
fs.copyFileSync(builtEngineExe, path.join(distAppDir, 'rapih_engine.exe'));

const appIconSource = path.join(uiDir, 'windows', 'runner', 'resources', 'app_icon.ico');
const appIconDest = path.join(distAppDir, 'app_icon.ico');
if (fs.existsSync(appIconSource)) {
  fs.copyFileSync(appIconSource, appIconDest);
}

const exeName = fs.existsSync(path.join(distAppDir, 'RapihEuy.exe')) ? 'RapihEuy.exe' : 'rapih_ui.exe';
const stats = getDirStats(distAppDir);

console.log('\n[build] Build complete!');
console.log(`        App folder : ${distAppDir}`);
console.log(`        Executable : ${path.join(distAppDir, exeName)}`);
console.log(`        Engine     : ${path.join(distAppDir, 'rapih_engine.exe')}`);
if (fs.existsSync(appIconDest)) {
  console.log(`        Icon       : ${appIconDest}`);
}
console.log(`        Bundle size: ${formatBytes(stats.bytes)} (${stats.files} files)`);

maybeRefreshWindowsShortcuts();
