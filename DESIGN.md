# Design

Sistem visual DocScanner. Sumber kebenaran token: `lib/config/app_theme.dart`.

## Theme

Light & dark (mengikuti sistem). Palet "Orely Warm Coastal".

## Colors

| Role | Token | Hex |
|---|---|---|
| Primary | `AppColors.primary` | `#203060` (navy) |
| Primary light (dark-mode primary) | `AppColors.primaryLight` | `#5981F0` |
| Secondary / share / success | `AppColors.secondary` | `#16ACC0` (teal) |
| Accent aksi utama (FAB, scan) | `AppColors.accent2` | `#FF7143` (orange) |
| Accent hangat / warning | `AppColors.accent1` | `#F4B166` (sand) |
| Error / destruktif | `AppColors.error` | `#FF4757` |
| BG light / dark | | `#F5F7FA` / `#0F1729` |
| Surface light / dark | | `#FFFFFF` / `#1A2744` |
| Teks primer light / dark | | `#1A1F36` / `#F0F4F8` |
| Teks sekunder light / dark | | `#6B7A99` / `#8899B4` |

Strategi: **restrained** — permukaan netral, aksen hanya untuk aksi & status. Splash & branding memakai navy sebagai surface (committed moment).

## Typography

Satu keluarga: **Nunito** (google_fonts), w400–w800. Skala tetap (bukan fluid): display 32/28, headline 24/20, title 18/16, body 16/14, label 14/12. Letter-spacing display -1.0/-0.5.

## Shape & Spacing

- Radius: xs 8, sm 12, md 16, lg 20 (card), xl 24 (button), xxl 30 (sheet), full pill.
- Spacing: 4/8/16/24/32/48.
- Kartu: elevation rendah + shadow lembut (alpha ≤ 0.08 light).

## Logo

`lib/widgets/app_logo.dart` — mark geometris flat (CustomPainter, tanpa asset gambar):
tile navy rounded-square, empat bracket sudut scan putih, lembar dokumen putih dengan lipatan sudut sand, bar scan teal. Tanpa gradasi/glow. Wordmark: "DocScanner" Nunito w800.
Icon launcher digenerate dari painter yang sama via `test/tools/render_app_icon_test.dart` → `assets/icon/*.png` → `flutter_launcher_icons`.

## Motion

- Transisi halaman: slide 300 ms easeInOutCubic (routes) — jangan tambah choreography per layar.
- Feedback state: 150–250 ms ease-out.
- Splash (`lib/features/splash/splash_screen.dart`): satu-satunya momen brand — logo fade/scale + sweep garis scan, ±1.4 s, lalu crossfade ke Home. Reduced motion → tampil statis singkat + fade.

## Components

- Dialog & bottom sheet: radius mengikuti token, judul w700.
- FAB: orange, circle, icon scanner — satu-satunya elemen orange besar di layar.
- Tab bar Home: pill container, indikator navy penuh, label putih.
- Empty state: icon dalam lingkaran tint primary + headline + instruksi + CTA nyata.
