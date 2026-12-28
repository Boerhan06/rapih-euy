<p align="center">
  <img src="rapih_ui/assets/images/app_logo.png" alt="Rapih Euy Logo" width="112" />
</p>

<h1 align="center">Rapih Euy</h1>

<p align="center">
  <b>Modern PC Storage Manager, Adaptive Parallel Cleaner, Safe Relocator &amp; Built-in MCP Server for Windows</b><br/>
  <i>Dibangun dengan <b>Rust Parallel Engine</b> &amp; <b>Flutter Desktop UI</b> bertema bersih <b>Putih &amp; Matcha</b>.</i>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Rust-Adaptive%20Parallel%20Engine-3A7253?style=for-the-badge&logo=rust&logoColor=white" alt="Rust Backend" />
  <img src="https://img.shields.io/badge/Flutter-Windows%20Desktop%20UI-1E3F2E?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter Desktop" />
  <img src="https://img.shields.io/badge/MCP-14%20Tools%20Stdio%20Server-3A7253?style=for-the-badge" alt="MCP Server" />
  <img src="https://img.shields.io/badge/Hashing-BLAKE3-1E3F2E?style=for-the-badge" alt="BLAKE3" />
  <img src="https://img.shields.io/badge/License-MIT-3A7253?style=for-the-badge" alt="MIT License" />
</p>

---

## Ringkasan

**Rapih Euy** adalah aplikasi manajemen penyimpanan Windows yang transparan, cepat, dan aman. Berbeda dari pembersih *black-box* yang menghapus file secara agresif tanpa kejelasan, Rapih Euy berpegang pada prinsip **"Selalu Tanya Aku"**:

- Setiap kandidat pembersihan dan pemindahan ditampilkan lengkap beserta ukuran, kategori, dan alasannya sebelum dieksekusi.
- Mendukung **Multi-Disk (SSD, HDD, USB Flashdisk, & Folder Kustom)** dengan paralelisme adaptif agar kencang di NVMe/SSD tanpa membuat HDD atau flashdisk *thrashing*.
- Terintegrasi langsung dengan **Model Context Protocol (MCP)** (`rapih_engine.exe --mcp`) sehingga dapat dikontrol dari **Antigravity**, **Claude Desktop**, atau **Cursor**.

---

## Fitur Utama

### 1. Dashboard PC Manager — Matcha Split UI
- **5 Tab Terstruktur:** `Ringkasan`, `Pembersih`, `Auto-Rapih`, `Pindah Disk`, dan `Karantina`.
- **Panel Ringkasan & Right Inspector:** Gauge melingkar beranimasi, kartu multi-drive (`SSD Internal`, `HDD Internal`, `USB Flash`), breakdown kategori sampah terbesar, serta latar kertas grid & ornamen *claymorphic* Matcha-Putih.
- **Opening Animation & Pintasan Desktop:** Dilengkapi animasi pembuka ringan (`opening_animation.webp`) yang bisa dilewati kapan saja (`Lewati` / `Esc` / `Space`), serta pintasan keyboard (`Ctrl+1..5`, `Ctrl+R`, `Ctrl+F`, `Esc`).

<p align="center">
  <img src="docs/preview-dashboard.jpg" alt="Pratinjau Dashboard Rapih Euy (Matcha Split)" width="860" />
</p>

### 2. Adaptive Parallel Rust Engine (`rayon` + `BLAKE3`)
- **Per-Drive Concurrency Gate:** Otomatis menyesuaikan jumlah worker berdasarkan jenis media (`SSD Internal`: hingga 8 worker, `HDD Internal`: 2 worker, `USB Removable`: 1 worker).
- **Pemindaian Cepat & Async Progress:** Progres real-time + tombol `Batal`, deteksi duplikat 2-tahap (`3-point quick hash` + `BLAKE3` penuh ≤ 32 MB / `5-point sampled BLAKE3` > 32 MB), serta pengecualian otomatis folder sistem & *reparse point*.
- **Penghapusan Paralel:** Isi folder cache besar (seperti `pnpm-cache` atau cache browser) dihapus paralel dengan ringkasan 1 baris + modal detail untuk file yang sedang dikunci aplikasi lain.

### 3. Karantina Multi-Vault & Hapus Permanen
- **Pilih Lokasi Vault di Dialog Konfirmasi:** Pilih vault internal non-sumber (mis. `D:\.rapih_quarantine`) agar ruang disk `C:` langsung lega, Vault AppData, atau langsung **Hapus Permanen**.
- **1-Klik Restore & Purge:** Seluruh metadata tersimpan atomik (`quarantine_index.json`) dengan pemulihan kembali ke path asal.

### 4. Pindah Disk (Relokasi Aplikasi & Cache ke Drive Non-C)
- Memindahkan aplikasi/cache berat (`CapCut`, `Flutter`, `Rustup`, `Gradle`, `Go`, `Ollama`, dll.) dari `C:` ke fixed internal drive **NTFS** non-C (`D:\RapihMoved`) secara paralel.
- Otomatis membuat **NTFS Junction** (`mklink /J`) dan menyinkronkan variabel `User PATH` / `Environment` dalam satu batch, serta memblokir drive USB/removable sebagai target junction demi keamanan.

### 5. Auto-Rapih (Smart Folder Organizer)
- Merapikan folder (`Downloads`, `Desktop`, `Documents`, atau folder kustom via OS picker) ke subfolder kategori standar (`Documents`, `Images`, `Videos`, `Archives`, `Setups`, `DevProjects`) dengan proteksi anti-bentrok nama file.

### 6. Built-in MCP Server (Kontrol dari AI Agent)
- Jalankan `rapih_engine.exe --mcp` atau klik **`Engine Aktif · MCP → Pasang ke Antigravity`** langsung di dalam aplikasi.
- Menyediakan **14 MCP tools** (`disk_info`, `scan_storage`, `scan_organizer`, `scan_relocate`, `list_quarantine`, `list_quarantine_vaults`, `list_relocated`, `quarantine_files`, `restore_quarantine`, `execute_organize`, `execute_relocate`, `restore_relocated`, serta `delete_files_permanently` & `purge_quarantine` yang mewajibkan `confirm: true`).

---

## Arsitektur Sistem

```mermaid
graph LR
    subgraph UI["Frontend (Flutter Windows)"]
        Shell["MainLayout (Matcha Split)"]
        State["AppState (Provider)"]
        Service["RustEngineService"]
        Shell --> State --> Service
    end

    subgraph AI["AI Clients (Antigravity / Claude / Cursor)"]
        MCPClient["MCP Stdio Client"]
    end

    subgraph Engine["Backend (rapih_engine — Rust)"]
        RPC["JSON-RPC / HTTP :8787"]
        MCP["MCP Server (--mcp)"]
        Scanner["Adaptive Parallel Scanner"]
        Quarantine["Multi-Vault Quarantine"]
        Relocator["NTFS Junction Relocator"]
        Organizer["Smart Organizer"]

        Service <--> RPC
        MCPClient <--> MCP
        RPC --> Scanner & Quarantine & Relocator & Organizer
        MCP --> Scanner & Quarantine & Relocator & Organizer
    end
```

---

## Struktur Proyek

```text
rapih-euy/
├── docs/
│   ├── ARCHITECTURE.md           # Spesifikasi arsitektur teknis
│   └── preview-dashboard.jpg     # Tangkapan layar UI Matcha Split
├── rapih_engine/                 # Backend Rust (rayon, blake3, sysinfo, walkdir)
│   ├── Cargo.toml
│   └── src/
│       ├── main.rs               # Stdio JSON-RPC, HTTP :8787, CLI & --mcp entry
│       ├── mcp.rs                # Server MCP JSON-RPC 2.0 (14 tools) & config helper
│       ├── scanner.rs            # Pemindai adaptif paralel & BLAKE3 duplikat
│       ├── fs_utils.rs           # DriveConcurrencyGate, reparse guard & parallel delete
│       ├── quarantine.rs         # Multi-vault quarantine & restore manager
│       ├── relocator.rs          # Relokasi NTFS junction & batch env/PATH sync
│       ├── organizer.rs          # Smart file organizer anti-collision
│       └── models.rs             # Model data & RPC schema
├── rapih_ui/                     # Frontend Flutter Desktop (zero external native plugins)
│   ├── assets/
│   │   ├── fonts/                # Plus Jakarta Sans (bundled lokal)
│   │   └── images/               # Logo app & opening_animation.webp
│   ├── lib/
│   │   ├── main.dart             # Entry point + OpeningSplashOverlay
│   │   ├── theme/                # Palet Putih & Matcha, shadows, AppMotion
│   │   ├── models/               # Dart RPC models
│   │   ├── services/             # Transport stdio/HTTP ke rapih_engine
│   │   ├── providers/            # AppState (async scan polling, multi-disk, vaults)
│   │   ├── views/                # Overview, Pembersih, Auto-Rapih, Pindah Disk, Karantina
│   │   └── widgets/              # BackgroundGraphics, MotionWidgets, Dialogs, Cards
│   └── test/widget_test.dart     # 14 widget tests
├── scripts/
│   ├── build-app.mjs             # Build standalone dist/RapihEuy/RapihEuy.exe
│   ├── install-shortcut.ps1      # Buat shortcut Desktop & Start Menu berlogo app
│   └── setup-windows-toolchain.ps1
├── src/
│   └── BackgroundGraphics.tsx    # Referensi sumber grafis latar belakang
└── package.json
```

---

## Memulai & Build

### Prasyarat
- **Windows 10 / 11**
- **Rust Toolchain** (`cargo` & `rustc`)
- **Flutter SDK** (`>= 3.2.0`) & **Node.js**
- **Visual Studio 2022 Build Tools** (`Desktop development with C++`) untuk build native `.exe`

### Perintah Utama
```powershell
# Jalankan mode development (build Rust engine + luncurkan Flutter UI)
npm run dev

# Build aplikasi standalone Windows (dist/RapihEuy/RapihEuy.exe + rapih_engine.exe)
npm run build

# Pasang shortcut Desktop & Start Menu dengan logo aplikasi
npm run install:shortcut
```

### Pengujian
```powershell
# Unit test backend Rust (23 tests)
cd rapih_engine; cargo test

# Analisis & widget test Flutter (14 tests)
cd rapih_ui; flutter analyze --no-pub --no-fatal-infos; flutter test --no-pub
```

---

## Konfigurasi MCP Manual (Antigravity / Claude Desktop / Cursor)

Selain tombol **1-klik `Pasang ke Antigravity`** di pojok kiri bawah aplikasi, kamu juga dapat menambahkan blok berikut ke `~/.gemini/config/mcp_config.json`:

```json
{
  "mcpServers": {
    "rapih-euy": {
      "command": "D:\\Projek\\2026\\rapih-euy\\dist\\RapihEuy\\rapih_engine.exe",
      "args": ["--mcp"]
    }
  }
}
```

---

## Lisensi

Proyek ini dilisensikan di bawah **[MIT License](LICENSE)** — bebas digunakan, dimodifikasi, dan didistribusikan sesuai ketentuan pada berkas `LICENSE`.
