<p align="center">
  <img src="macos/Resources/AppIcon-1024.png" width="128" alt="HLS Stream Player simgesi">
</p>

<h1 align="center">HLS Stream Player</h1>

<p align="center">
  Kendi <b>HLS / M3U playlist</b>'leriniz ve <b>Xtream Codes</b> hesaplarınız için ücretsiz, açık kaynak oynatıcı.<br>
  Ham bir listeyi Apple TV tarzı bir arayüzle Canlı TV, Filmler ve Diziler olarak düzenler.
</p>

<p align="center">
  <a href="https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest"><b>⬇️ İndir</b></a> ·
  <a href="https://yavuzkomecoglu.github.io/hls-stream-player/">Web sitesi</a> ·
  <a href="docs/FEATURES.md">Özellikler</a> ·
  <a href="docs/USER_GUIDE.md">Kullanım kılavuzu</a> ·
  <a href="demo/README.md">Demo playlist</a> ·
  <a href="docs/DEVELOPMENT.md">Geliştirme</a> ·
  <a href="README.md">English</a>
</p>

---

![macOS – Ana Sayfa](docs/screenshots/tr/macos-home.jpg)

## Platformlar

| Platform | Durum | İndirilecek dosya |
| --- | --- | --- |
| **macOS** 14 Sonoma ve sonrası (Apple silicon ve Intel) | ✅ Hazır | `HLSStreamPlayer-<sürüm>-macOS.zip` |
| **LG webOS TV** (webOS 4.x / 2018 ve sonrası) | ✅ Hazır | `HLSStreamPlayer-<sürüm>-webOS.ipk` |
| **Samsung Tizen TV** (Tizen 4.0 / 2018 ve sonrası) | ✅ Hazır | `HLSStreamPlayer-<sürüm>-Tizen.wgt` (Apps2Samsung) veya `-Tizen.zip` |
| iPhone / iPad, Apple TV, Apple Watch | 🛠 Geliştiriliyor — yakında | – |
| Android TV / Google TV, Android | 🛠 Geliştiriliyor — yakında | – |
| Windows, Linux | 💡 Planlanıyor | – |

Şu an yayında olan uygulamalar aynı tasarımı, aynı playlist motorunu ve aynı özellikleri paylaşıyor. Diğer
cihazlar için geliştirme sürüyor; hazır oldukça burada paylaşılacak. Haberdar olmak için depoyu **Watch**'layın
ya da [Releases](https://github.com/yavuzKomecoglu/hls-stream-player/releases) sayfasına göz atın.

🌍 **Diller:** Türkçe ve İngilizce. Uygulamalar sistem dilini izler; Ayarlar'dan değiştirilebilir.

## Hızlı başlangıç

1. Cihazınıza uygun dosyayı [son sürümden](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest) indirin.
2. **Kurun**
   - **macOS:** zip'i açın, `HLSStreamPlayer.app`'i *Uygulamalar* klasörüne sürükleyin. Uygulama Apple tarafından
     noter onaylı olmadığı için ilk açılışta sağ tıklayıp **Aç** deyin (ya da
     `xattr -dr com.apple.quarantine /Applications/HLSStreamPlayer.app` komutunu çalıştırın).
     [Homebrew ile](docs/USER_GUIDE.md#install) de kurabilirsiniz.
   - **LG TV:** LG'nin Developer Mode özelliğini açın ve `.ipk` dosyasını
     [webOS Dev Manager](https://github.com/webosbrew/dev-manager-desktop) ya da `ares-install` ile kurun. Adım adım anlatım
     [kullanım kılavuzunda](docs/USER_GUIDE.md#lg-webos-tv).
   - **Samsung TV:** en kolayı [Apps2Samsung](https://apps2samsung.com): *HLS Stream Player*'ı aratın ya da
     `Tizen.wgt` dosyasını kurun; uygulamayı kendi ücretsiz Samsung sertifikanızla imzalar. Tizen Studio ile
     kurmak için `Tizen.zip` dosyasını açıp `./sign-and-install.sh <TV-IP>` komutunu çalıştırın. Adım adım anlatım
     [kullanım kılavuzunda](docs/USER_GUIDE.md#samsung-tizen-tv).
3. **Playlist Ekle**'ye basıp **M3U URL**, **M3U Dosyası** ya da **Xtream Codes** seçin. Elinizde liste yoksa
   demo listeyi kullanın:

   ```
   https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u
   ```

Hepsi bu — kanallar, filmler ve diziler otomatik ayrılır. İyi seyirler! 🍿

## Öne çıkanlar

- **Tüm yaygın kaynaklar:** HTTP(S) üzerinden M3U / M3U8, yerel `.m3u` dosyaları ve Xtream Codes (`get.php` linkleri de tanınır).
- **Akıllı kütüphane:** içerik *Canlı TV*, *Filmler* ve *Diziler* olarak ayrılır; bölümler (`S01E02`, `1x02`, `Sezon 1 Bölüm 2`…) dizi ve sezonlara göre gruplanır.
- **Apple TV tarzı arayüz:** öne çıkan içerik, afiş rafları, aranabilir kategori sütunu, sıralama seçenekleri, logo yoksa otomatik kapak.
- **Favoriler, geçmiş ve kaldığın yerden devam.** Dizi kartlarında son izlenen bölüm (`S02E04`) ve o bölümde
  ne kadar ilerlediğin görünür.
- **Neredeyse her formatı oynatır:** HLS, MPEG-TS, MP4, MKV, HEVC, AC3… (macOS'ta libVLC + AVFoundation, webOS'ta TV'nin donanım çözücüsü, Tizen'de Samsung AVPlay).
- **macOS'a özel:** her zaman üstte mini oynatıcı, çoklu izleme (4 kanala kadar), ⌘K hızlı arama, çentik "canlı ada", menü çubuğu kontrolleri, widget'lar, Siri ve Kestirmeler, Spotlight, uyku zamanlayıcısı, trackpad hareketleri, AirPlay.
- **TV'lere özel (webOS ve Tizen):** LG Magic Remote, Samsung Smart Remote ve normal kumandalar için tasarlandı (oklar, OK, Geri, CH±, renkli tuşlar), büyük listelerde akıcı ızgaralar, uygulama güncellemelerinde kaybolmayan ayarlar.
- **Türkçe ve İngilizce arayüz** — sistem diline göre açılır, Ayarlar'dan değiştirilebilir.
- **Gizlilik:** hesap yok, analitik yok, sunucu yok — listeleriniz yalnızca cihazınızda kalır.

Tam liste: **[docs/FEATURES.md](docs/FEATURES.md)**.

## Ekran görüntüleri

### macOS

| Filmler | Canlı TV |
| --- | --- |
| ![Filmler](docs/screenshots/tr/macos-movies.jpg) | ![Canlı TV](docs/screenshots/tr/macos-live-tv.jpg) |
| **Diziler** | **Playlist ekleme** |
| ![Diziler](docs/screenshots/tr/macos-series.jpg) | ![Playlist ekleme](docs/screenshots/tr/macos-add-playlist.jpg) |

### LG webOS TV

| Ana Sayfa | Canlı TV |
| --- | --- |
| ![webOS Ana Sayfa](docs/screenshots/tr/webos-home.jpg) | ![webOS Canlı TV](docs/screenshots/tr/webos-live-tv.jpg) |
| **Filmler** | **Hakkında** |
| ![webOS Filmler](docs/screenshots/tr/webos-movies.jpg) | ![webOS Ayarlar](docs/screenshots/tr/webos-settings.jpg) |

Samsung Tizen uygulaması webOS uygulamasıyla aynı arayüze sahiptir.

## Dokümanlar

Kullanıcı ve geliştirici dokümanları İngilizcedir:
[Kullanım kılavuzu](docs/USER_GUIDE.md) · [Özellikler](docs/FEATURES.md) · [Demo playlist](demo/README.md) ·
[Geliştirme](docs/DEVELOPMENT.md) · [Sürüm çıkarma](docs/RELEASING.md) · [Katkı](CONTRIBUTING.md)

## Yasal uyarı

HLS Stream Player **yalnızca bir oynatıcıdır**. Herhangi bir kanal, film ya da içerik sağlamaz, barındırmaz,
satmaz veya bunlara bağlantı vermez. Uygulamayla gelen tek liste, yalnızca herkese açık test yayınları ve açık
lisanslı filmlerden oluşan [demo listesidir](demo/README.md). Uygulamaya eklediğiniz içerikleri izleme hakkına
sahip olduğunuzdan emin olmak sizin sorumluluğunuzdadır.

## Lisans

[MIT](LICENSE). macOS uygulaması, derleme sırasında indirilen ve değiştirilmeden dinamik framework olarak gömülen
[VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL-2.1) kütüphanesini kullanır.
