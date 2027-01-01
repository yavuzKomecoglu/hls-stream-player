<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo/logo-dark.png">
    <img src="docs/logo/logo-light.png" width="520" alt="HLS Stream Player">
  </picture>
</h1>

<p align="center">
  Kendi <b>M3U / HLS listeleriniz</b> ve <b>Xtream Codes</b> hesaplarınız için ücretsiz, açık kaynak oynatıcı.<br>
  Düz bir listeyi Mac, LG TV ve Samsung TV'nizde Canlı TV, Filmler ve Diziler'e dönüştürür.
</p>

<p align="center">
  <a href="https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest"><img src="https://img.shields.io/github/v/release/yavuzKomecoglu/hls-stream-player?label=sürüm&color=ff3b4e" alt="sürüm"></a>
  <img src="https://img.shields.io/badge/platformlar-macOS%20%C2%B7%20LG%20webOS%20%C2%B7%20Samsung%20Tizen-1f2937" alt="macOS, LG webOS, Samsung Tizen">
  <a href="LICENSE"><img src="https://img.shields.io/badge/lisans-MIT-2563eb" alt="MIT"></a>
</p>

<p align="center">
  <a href="https://yavuzkomecoglu.github.io/hls-stream-player/"><b>🌐 Web sitesi: tarayıcıda deneyin</b></a> ·
  <a href="https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest"><b>⬇️ İndir</b></a> ·
  <a href="docs/USER_GUIDE.md">Kullanım kılavuzu</a> ·
  <a href="docs/FEATURES.md">Özellikler</a> ·
  <a href="CHANGELOG.md">Değişiklikler</a> ·
  <a href="README.md">English</a>
</p>

![macOS'ta HLS Stream Player](docs/screenshots/tr/macos-home.jpg)

> **Önce görmek ister misiniz?** [Web sitesinde](https://yavuzkomecoglu.github.io/hls-stream-player/) LG TV uygulamasının kendisi, 3B bir oturma odasındaki televizyonda
> çalışıyor. Kumandayı alıp gezinin; kurulum gerekmez.

## 1.4 ile gelenler

| | |
| --- | --- |
| **📺 TV rehberi**<br>Her kanalda şu an ne olduğunu görün, bir gün sonrasına kadar üç saatlik rehberde gezinin. Listenizdeki XMLTV rehberini ya da Xtream Codes hesabınızı kullanır. | ![TV'de TV rehberi](docs/screenshots/tr/webos-guide.jpg) |
| **🔄 Mac ile TV arasında aktarım**<br>Listelerinizi Mac'te ekleyin, 6 haneli kodla favoriler ve izleme geçmişiyle birlikte TV'ye alın. Kumandayla uzun adresler yazmaya son. | ![Mac'te aktarım ekranı](docs/screenshots/tr/macos-transfer.jpg) |
| **🔍 Yazım hatasını bağışlayan arama**<br>"elephnts dreem" yazsanız da *Elephants Dream* bulunur. | ![Yazım hatalı arama](docs/screenshots/tr/webos-search.jpg) |

Ayrıca: Mac'te yedekleme ve geri yükleme, M3U dosyalarını sürükleyip bırakarak açma ve Homebrew ile kurulum, Samsung
TV'lerde User-Agent ayarı ve yeni sürüm bildirimi. Ayrıntılar
[1.4.0 sürüm notlarında](https://github.com/yavuzKomecoglu/hls-stream-player/releases/tag/v1.4.0) (İngilizce).

## Kurulum

Cihazınıza uygun dosyayı [son sürümden](https://github.com/yavuzKomecoglu/hls-stream-player/releases/latest) indirin.

| Cihaz | Dosya | Nasıl |
| --- | --- | --- |
| **Mac**, macOS 14 ve sonrası | `…-macOS.zip` ya da Homebrew | [Aşağıda](#mac) |
| **LG TV**, webOS 4.0 ve sonrası (2018+) | `…-webOS.ipk` | [Aşağıda](#lg-tv) |
| **Samsung TV**, Tizen 4.0 ve sonrası (2018+) | `…-Tizen.wgt` ya da `…-Tizen.zip` | [Aşağıda](#samsung-tv) |

### Mac

İndirdiğiniz zip'i açıp `HLSStreamPlayer.app`'i *Uygulamalar* klasörüne sürükleyin ya da Homebrew kullanın:

```bash
brew tap yavuzkomecoglu/hls-stream-player https://github.com/yavuzKomecoglu/hls-stream-player
brew trust --cask yavuzkomecoglu/hls-stream-player/hls-stream-player   # Homebrew 6 ve sonrası
brew install --cask yavuzkomecoglu/hls-stream-player/hls-stream-player
```

Uygulama Apple tarafından onaylanmadığı (notarization) için macOS ilk açılışı engeller. *Sistem Ayarları → Gizlilik ve
Güvenlik → Yine de Aç* ile izin verin ya da `xattr -dr com.apple.quarantine /Applications/HLSStreamPlayer.app` komutunu
çalıştırın.

### LG TV

1. TV'ye LG'nin **Developer Mode** uygulamasını kurup açın (ücretsiz LG geliştirici hesabı gerekir).
2. Aynı ağdaki bir bilgisayarda [webOS Dev Manager](https://github.com/webosbrew/dev-manager-desktop)'ı açın, TV'yi ekleyin
   ve `.ipk` dosyasını kurun.

Güncellerken yeni sürümü eskisinin üzerine kurun; listeleriniz ve ayarlarınız kalır.
[Adım adım](docs/USER_GUIDE.md#lg-webos-tv) (İngilizce)

### Samsung TV

1. TV'de **Developer Mode**'u açın.
2. [Apps2Samsung](https://apps2samsung.com)'u açıp *HLS Stream Player*'ı aratın ya da `.wgt` dosyasını seçip kurun. Uygulamayı
   kendi ücretsiz Samsung sertifikanızla imzalar.

Tizen Studio kullanıyorsanız `.zip` dosyasıyla da kurabilirsiniz. [Adım adım](docs/USER_GUIDE.md#samsung-tizen-tv) (İngilizce)

## Kullanım

1. **Liste ekleyin.** *Playlist Ekle*'yi seçip bir **M3U adresi**, kullanıcı adı ve şifresiyle bir **Xtream Codes** sunucusu
   ya da (Mac'te) bir **M3U dosyası** girin. Kanallar, filmler ve diziler otomatik ayrılır.
2. **TV'niz de mi var?** Mac'te *Ayarlar → TV* bölümünden aktarımı başlatın. TV'de *Mac ile Aktar*'ı seçip adresi ve kodu
   girin. [Ayrıntılar](docs/USER_GUIDE.md#transfer-between-mac-and-tv) (İngilizce)
3. **İzleyin.** Favorilere eklemek için kumandada OK'a basılı tutun (Mac'te sağ tıklayın). Filmler ve bölümler kaldığınız
   yerden devam eder.

Elinizde liste yoksa, herkese açık test yayınları ve açık filmlerden oluşan [demo listeyi](demo/README.md) deneyin:

```
https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u
```

| TV kumandasında | | Mac'te | |
| --- | --- | --- | --- |
| OK | Aç, oynat / duraklat | `Boşluk` | Oynat / duraklat |
| CH+ / CH− | Kanal değiştir | `⌘K` | Hızlı arama |
| OK'a basılı tut ya da kırmızı tuş | Favorilere ekle | `⌘G` | TV rehberi |
| Geri | Geri dön, oynatıcıdan çık | `⇧⌘M` | Çoklu izleme |

Bütün tuşlar ve ayarlar [kullanım kılavuzunda](docs/USER_GUIDE.md) (İngilizce).

## Özellikler

**Her cihazda**

- **Kendi kaynaklarınız:** çok büyükleri dahil M3U / M3U8 listeleri ve Xtream Codes hesapları.
- **Düzenli kitaplık:** afişler, kategoriler, sıralama ve aramayla Canlı TV, Filmler ve Diziler. `S01E02`, `1x02` ya da
  `Sezon 1 Bölüm 2` gibi bölümler dizi ve sezonlara göre gruplanır.
- **Kaldığınız yerden devam:** favoriler, geçmiş, film ve dizi kartlarında ilerleme, geri sayımlı *Sonraki Bölüm* düğmesi.
- **Kesintisiz oynatma:** HLS, MPEG-TS, MP4, MKV, HEVC, AC3 ve daha fazlası; canlı yayın koparsa kendiliğinden yeniden bağlanır.
  Ses, altyazı ve görüntü oranını siz seçersiniz.
- **Gizlilik:** hesap yok, reklam yok, analitik yok. Listeleriniz ve geçmişiniz cihazlarınızda kalır.
- **Türkçe ve İngilizce**; sistem dilinizi izler.

**Yalnızca Mac'te**

- Yüzen mini oynatıcı, dört kanala kadar çoklu izleme, `⌘K` hızlı arama, çentikte ve menü çubuğunda canlı kontroller
- AirPlay, Siri ve Kestirmeler, Spotlight, uyku zamanlayıcısı ve trackpad hareketleri

**TV için tasarlandı**

- LG Magic Remote, Samsung Smart Remote ve standart kumandalarla, renkli tuşlar dahil çalışır
- Büyük yazılar ve akıcı kalan uzun kanal listeleri

Platformlara göre tam liste: [docs/FEATURES.md](docs/FEATURES.md) (İngilizce).

## Ekran görüntüleri

### Mac

| Filmler | Canlı TV |
| --- | --- |
| ![Filmler](docs/screenshots/tr/macos-movies.jpg) | ![Canlı TV](docs/screenshots/tr/macos-live-tv.jpg) |
| **TV rehberi** | **İlerlemesiyle diziler** |
| ![TV rehberi](docs/screenshots/tr/macos-guide.jpg) | ![Diziler](docs/screenshots/tr/macos-series-progress.jpg) |

### LG ve Samsung TV

İki TV uygulamasının arayüzü aynıdır.

| Ana Sayfa | Canlı TV |
| --- | --- |
| ![Ana Sayfa](docs/screenshots/tr/webos-home.jpg) | ![Canlı TV](docs/screenshots/tr/webos-live-tv.jpg) |
| **Filmler** | **Sonraki bölüm** |
| ![Filmler](docs/screenshots/tr/webos-movies.jpg) | ![Sonraki bölüm](docs/screenshots/tr/webos-next-episode.jpg) |
| **Ayarlar** | **Mac ile aktarım** |
| ![Ayarlar](docs/screenshots/tr/webos-settings.jpg) | ![Aktarım](docs/screenshots/tr/webos-transfer.jpg) |

<sub>Görüntülerde demo liste var; TV rehberindeki programlar örnek veridir. Filmler © Blender Foundation, CC BY.</sub>

## Diğer platformlar

iPhone / iPad, Apple TV, Apple Watch ve Android TV / Android uygulamaları geliştiriliyor. Windows ve Linux planlanıyor.
Haberdar olmak için GitHub'da **Watch → Releases**'i seçin.

## Yardım ve katkı

- **Bir şey çalışmıyor mu?** [SSS](docs/USER_GUIDE.md#faq--troubleshooting) bölümüne bakın ya da cihaz modeliniz ve uygulama
  sürümüyle [sorun bildirin](https://github.com/yavuzKomecoglu/hls-stream-player/issues). Lütfen liste adreslerinizi ve şifrelerinizi paylaşmayın.
- **Katkıda bulunmak ister misiniz?** Çeviriler, hata bildirimleri ve pull request'ler memnuniyetle karşılanır:
  [CONTRIBUTING.md](CONTRIBUTING.md).
- **Geliştiriciler:** derleme, mimari ve testler [geliştirme kılavuzunda](docs/DEVELOPMENT.md), yayımlama adımları
  [burada](docs/RELEASING.md) (İngilizce).

## Yasal uyarı

HLS Stream Player **yalnızca bir oynatıcıdır**. Herhangi bir kanal, film ya da içerik sağlamaz, barındırmaz,
satmaz veya bunlara bağlantı vermez. Uygulamayla gelen tek liste, yalnızca herkese açık test yayınları ve açık
lisanslı filmlerden oluşan [demo listesidir](demo/README.md). Uygulamaya eklediğiniz içerikleri izleme hakkına
sahip olduğunuzdan emin olmak sizin sorumluluğunuzdadır.

## Lisans

[MIT](LICENSE). macOS uygulaması, derleme sırasında indirilen ve değiştirilmeden dinamik framework olarak gömülen
[VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL-2.1) kütüphanesini kullanır.
