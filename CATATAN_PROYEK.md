# Catatan Proyek — DocScanner

Catatan hasil review kode per 2026-08-02. Disusun sebagai referensi cepat: tech stack, fitur, dan bug/temuan yang perlu diperbaiki.

---

## 1. Tech Stack

**Framework:** Flutter (Dart SDK ^3.10.8), state management pakai `setState` biasa (provider ada di pubspec tapi tidak dipakai di mana pun — bisa dihapus).

**Native Android (Kotlin):** `MainActivity.kt` menangani MethodChannel `com.example.coba_aplikasi_flutter/image_processing` untuk:
- Scan dokumen via **Google ML Kit Document Scanner** (`GmsDocumentScanning`)
- Filter gambar (grayscale, B&W threshold, "magic color") pakai `ColorMatrix` Android native
- Terima shared image dari aplikasi lain (Intent `ACTION_SEND` / `ACTION_SEND_MULTIPLE`)

**Package penting:**
| Kategori | Package |
|---|---|
| Kamera | `camera` |
| Image processing (Dart-side) | `image` (crop, rotate, composite, thumbnail) |
| PDF | `pdf`, `printing` |
| Storage | `path_provider`, `path`, `permission_handler`, `share_plus`, `open_filex` |
| Tanda tangan | `signature` |
| Google Drive | `googleapis`, `googleapis_auth`, `google_sign_in` (**belum dipakai — lihat bug**) |
| UI | `provider` (tidak dipakai), `uuid`, `intl`, `google_fonts` |

**Target platform aktual:** Android only. `flutter_launcher_icons` di-set `ios: false`, dan seluruh fitur inti (scan, filter) bergantung pada MethodChannel yang cuma diimplementasikan di Kotlin — di iOS (`AppDelegate.swift`) tidak ada handler sama sekali, jadi build iOS akan menghasilkan aplikasi yang tidak bisa scan/filter sama sekali (gagal senyap, `MissingPluginException` ditangkap lalu balikin path asli/list kosong).

---

## 2. Fitur

### Berfungsi dan reachable dari UI
- **Home** — grid/list dokumen, search, 3 tab (Dokumen / PDF / Gambar), multi-select + bulk delete/share.
- **Scan dokumen** — via tombol FAB di Home → langsung panggil ML Kit native scanner (bukan lewat custom `CameraScreen`).
- **Editor** — filter (Original/B&W/Magic/Grayscale), rotate, crop (buka `CropScreen`), reorder halaman (drag & drop grid), hapus halaman, simpan sebagai: grup dokumen / PDF / gambar.
- **Crop** — 4 titik sudut draggable + magnifier lens saat drag.
- **Tanda tangan** — gambar tanda tangan (pen warna & ketebalan custom) → simpan sebagai PNG → galeri tanda tangan → overlay ke dokumen (drag + pinch resize) → hasil di-capture sebagai composite PNG.
- **Galeri PDF & Galeri Gambar** — daftar file dari folder `Download/DocScanner/{PDF,Foto}`, buka/share/rename/hapus, thumbnail PDF via `printing`.
- **Share intent masuk** — kalau user share gambar dari app lain ke DocScanner, otomatis dibuka di Editor.

### Ada di kode tapi TIDAK bisa diakses dari UI (dead code)
- `CameraScreen` (kamera custom dengan overlay edge-detection, mode selector Document/ID Card/QR Code, batch capture) — **tidak pernah di-push** di mana pun (`AppRoutes.camera` tidak dipanggil).
- `IdCardScreen` (capture depan+belakang KTP lalu di-composite) — hanya dipanggil dari dalam `CameraScreen` yang sendiri sudah dead code, jadi ini juga tidak reachable.
- `PreviewScreen` (viewer full-screen sebelum simpan) — `AppRoutes.preview` tidak pernah dipanggil.

Jadi ada 3 layar penuh (kamera custom, mode KTP/KTM, preview) yang sudah dikerjakan tapi user tidak akan pernah melihatnya karena alur nyatanya lewat native ML Kit scanner.

### Stub / belum diimplementasikan
- **Google Drive sync** (`drive_service.dart`) — seluruh method (`signIn`, `uploadFile`, `listFiles`, `downloadFile`) masih `TODO`, langsung return `false`/`null`/`[]`. Dependency `googleapis*` & `google_sign_in` di pubspec tidak dipakai sama sekali di UI (tidak ada tombol "Sync ke Drive").
- **`PdfService.overlaySignatureOnImage`** — cuma placeholder, `return documentImagePath;` tanpa compositing apa pun (comment sendiri bilang "Placeholder"). Overlay tanda tangan yang beneran jalan lewat `SignatureOverlayScreen` (capture widget jadi PNG), bukan lewat fungsi ini.
- **Tombol galeri di `CameraScreen`** (`Icons.photo_library_rounded`) — `onTap: () {}` kosong, walau screen-nya sendiri juga dead code.
- **Mode "QR CODE"** di `ModeSelector` — tidak ada logic khusus baca QR sama sekali; kalau dipilih, capture tetap diperlakukan seperti mode Document biasa.

---

## 3. Bug & Temuan Teknis

### 🔴 Prioritas tinggi
1. **Capture ID Card di `CameraScreen` membuang foto yang baru diambil.**
   `lib/features/camera/camera_screen.dart:108-109` — saat mode `'ID CARD'`, setelah `takePicture()` sukses, kode langsung `Navigator.pushNamed(context, AppRoutes.idCard)` **tanpa mengirim `image.path`**. `IdCardScreen` lalu buka kamera baru dari nol. Foto pertama hilang percuma. (Berlaku juga secara teoritis kalau `CameraScreen` dipakai lagi nanti — saat ini tidak berdampak karena screen-nya dead code.)

2. **Filter di Editor menghapus efek rotate (dan sebaliknya).**
   `lib/features/editor/editor_screen.dart:66,99-104` — `_applyFilter` selalu memproses dari `widget.imagePaths[_currentPageIndex]` (path asli/original), bukan dari `_currentPaths[_currentPageIndex]` (hasil rotate terakhir). Kalau user rotate dulu lalu pilih filter, hasilnya balik ke orientasi awal (rotasi hilang). Filter dan rotate tidak bisa digabung.

3. **Permission storage tidak sesuai Android modern (13+).**
   `lib/main.dart:17-22` — minta `Permission.storage` dan `Permission.manageExternalStorage` di setiap start app. `READ/WRITE_EXTERNAL_STORAGE` sudah no-op di Android 13+ (API 33+), dan `MANAGE_EXTERNAL_STORAGE` ("All files access") **tidak muncul sebagai dialog biasa** — ini membuka halaman Settings khusus yang harus di-approve manual oleh user, dan kalau app didaftarkan ke Play Store perlu declaration form khusus (Google sering reject app yang pakai ini tanpa justifikasi kuat). Ini juga jalan di `main()` sebelum `runApp`, artinya delay startup + prompt yang membingungkan tanpa penjelasan konteks ke user.

4. **Path storage publik di-hardcode ke `/storage/emulated/0/Download/DocScanner/...`.**
   Muncul berulang di `file_service.dart`, `editor_screen.dart`, `pdf_service.dart`. Ini path legacy pre-scoped-storage. Hanya bisa ditulis kalau `MANAGE_EXTERNAL_STORAGE` benar-benar granted (lihat poin 3) — kalau user menolak permission, semua flow simpan PDF/gambar akan **gagal silent atau exception yang cuma di-`debugPrint`**, dan hardcode path juga berarti app 100% tidak portable ke iOS (folder ini tidak ada di iOS sama sekali).

### 🟡 Prioritas sedang
5. **`ImageProcessingService` tidak ada fallback kalau native channel gagal secara fungsional (bukan cuma exception).**
   `applyBlackAndWhite`/`applyMagicColor`/`applyGrayscale` — kalau `invokeMethod` throw, fungsi `return imagePath` (path asli tanpa filter) tanpa memberi tahu user bahwa filter gagal diterapkan. User akan mengira filter sudah aktif padahal gambar tidak berubah.

6. **`FileService.deleteDocument`/rename tidak divalidasi terhadap folder di luar `_storageDir`.**
   Bukan celah keamanan besar (documentId di-generate sendiri via UUID), tapi tidak ada guard kalau `documentId` kosong/aneh — `Directory(p.join(dir.path, documentId))` akan point ke folder acak.

7. **Provider package di-declare di `pubspec.yaml` tapi tidak dipakai di manapun** (`grep` tidak menemukan `Provider`/`ChangeNotifier` di `lib/`). State semuanya `StatefulWidget` + `setState`. Bukan bug, tapi dependency mati yang bisa dibersihkan.

8. **`ImageGalleryScreen._deleteImage` memanggil `FileService.deletePdf()` untuk menghapus gambar** (dengan komentar `// reuse delete method`). Secara fungsional benar (method itu cuma `File.delete()` generik), tapi penamaan menyesatkan kalau dibaca orang lain / calon kontributor.

9. **`SignatureController` dibuat ulang setiap ganti warna/ketebalan pena** (`signature_screen.dart:52-59,65-72`), meng-copy `points` lama ke controller baru. Ini works tapi agak boros — dan kalau `SignatureController` versi baru dari package `signature` berubah constructor-nya, ini rawan patah.

10. **`applyFilter` Kotlin native pakai `Bitmap.Config.RGB_565`** untuk hasil grayscale/B&W/magic (`MainActivity.kt:191,217,225`) — kualitas warna 16-bit, bisa menyebabkan banding pada gradasi halus dibanding `ARGB_8888`. Untuk dokumen teks biasanya tidak masalah, tapi untuk foto ber-gradasi (mode Magic Color) bisa terlihat.

### 🟢 Minor / catatan
- `PdfService.overlaySignatureOnImage` sebaiknya dihapus saja kalau memang tidak dipakai (dead code + placeholder yang menyesatkan).
- `DriveService` seluruhnya scaffold kosong — kalau fitur cloud sync tidak jadi prioritas dekat ini, pertimbangkan hapus dependency `googleapis`, `googleapis_auth`, `google_sign_in` dari `pubspec.yaml` supaya build lebih ringan & attack surface (OAuth) tidak nganggur di app.
- README menyebut "Ukuran aplikasi optimal (~20MB release)" — klaim ini sebaiknya diverifikasi ulang tiap kali dependency baru ditambahkan (terutama `googleapis` yang cukup besar meski tidak dipakai, tree-shaking Dart biasanya membuang kode tak terpakai tapi worth di-cek dengan `flutter build apk --analyze-size`).
- `applicationId` masih default `com.example.coba_aplikasi_flutter` — perlu diganti sebelum rilis ke Play Store.

---

## 4. Rekomendasi Prioritas (kalau mau lanjut dikerjakan)
1. Putuskan: `CameraScreen` + `IdCardScreen` custom mau dipakai (ganti FAB Home supaya nge-push ke sana) atau dihapus total supaya tidak jadi dead code yang membingungkan.
2. Perbaiki bug filter-vs-rotate di Editor (pakai `_currentPaths` sebagai source, bukan `widget.imagePaths`, atau chain hasil filter dari state rotate terakhir).
3. Migrasi skema permission ke `Permission.photos`/`Permission.videos` (Android 13+) dengan fallback ke `manageExternalStorage` hanya kalau benar-benar perlu akses folder publik custom — atau lebih baik pindah ke `MediaStore`/`saf` (`share_plus`/`path_provider` + scoped storage) supaya tidak butuh "All files access" sama sekali.
4. Hapus atau selesaikan `DriveService` — saat ini menjanjikan fitur di README/menu (kalau ada) yang tidak nyata.
