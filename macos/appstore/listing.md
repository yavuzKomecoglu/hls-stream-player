# App Store listing

All texts fit Apple's length limits. "IPTV" and provider brand names are left out on purpose. The store name starts with
YVZ because another developer's app is already called "HLS Stream Player"; on the Mac the app keeps its short name.

## English (U.S.)

| Field | Text |
| --- | --- |
| Name | YVZ HLS Stream Player: M3U |
| Subtitle | Play your own M3U playlists |
| Keywords | `m3u8,tv,live,guide,epg,xmltv,video,series,movies,multiview,mini,subtitles,library,channels` |
| Promotional text | New: a three-hour TV guide, encrypted transfer of your playlists to LG and Samsung TVs, and a search that forgives typos. |
| What's new | First version on the Mac App Store. |

Description:

```text
HLS Stream Player turns your own playlist into a tidy TV library on your Mac.

Add an M3U link, an M3U file or your provider account. The app sorts the list into Live TV, Movies and Series, recognizes seasons and episodes, and remembers where you stopped.

HLS Stream Player is only a player. It contains no channels, movies, series or playlists and does not offer any. Add only sources you have the right to watch.

LIVE TV
• TV guide with what is on now and three hours for all channels (XMLTV or your provider's guide)
• Channel list while watching, reconnects by itself when a stream drops
• Two or four channels side by side

MOVIES AND SERIES
• Resume where you stopped, with progress on every title
• Next Episode button with a countdown
• Sort by date added, name, year or rating
• Search that forgives typing errors

PLAYER
• HLS, MPEG-TS, MP4 and MKV
• Audio track and subtitle selection, your own subtitle files
• Mini player that stays on top, sleep timer, picture modes

MADE FOR THE MAC
• Quick search from anywhere, controls in the menu bar
• Widgets, Spotlight, Shortcuts and media keys
• Backup and restore

FOR YOUR TV TOO
Send playlists, favorites and history to the free LG and Samsung TV apps over your own network, encrypted with a 6-digit code.

PRIVATE
No account, no ads, no analytics. Everything stays on your Mac. Free and open source, in English and Turkish.
```

## Turkish

| Field | Text |
| --- | --- |
| Name | YVZ HLS Stream Player: M3U |
| Subtitle | Kendi M3U listelerinizi açın |
| Keywords | `m3u8,tv,canlı,rehber,epg,xmltv,video,dizi,film,çoklu,mini,altyazı,kitaplık,kanal,oynatıcı` |
| Promotional text | Yeni: üç saatlik TV rehberi, listelerinizi LG ve Samsung TV'nize şifreli aktarma ve yazım hatalarını hoş gören arama. |
| What's new | Mac App Store'daki ilk sürüm. |

Description:

```text
HLS Stream Player, kendi yayın listenizi Mac'inizde düzenli bir TV kitaplığına dönüştürür.

Bir M3U bağlantısı, M3U dosyası ya da sağlayıcı hesabınızı ekleyin. Uygulama listeyi Canlı TV, Filmler ve Diziler olarak ayırır, sezon ve bölümleri tanır, kaldığınız yeri hatırlar.

HLS Stream Player yalnızca bir oynatıcıdır. Kanal, film, dizi ya da liste içermez ve sunmaz. Yalnızca izleme hakkınız olan kaynakları ekleyin.

CANLI TV
• Şu an ne olduğunu ve tüm kanalların üç saatini gösteren TV rehberi (XMLTV ya da sağlayıcınızın rehberi)
• İzlerken kanal listesi; yayın koparsa kendiliğinden yeniden bağlanma
• Yan yana iki ya da dört kanal

FİLMLER VE DİZİLER
• Kaldığınız yerden devam etme, her içerikte ilerleme çubuğu
• Geri sayımlı Sonraki Bölüm düğmesi
• Eklenme tarihine, ada, yıla ya da puana göre sıralama
• Yazım hatalarını hoş gören arama

OYNATICI
• HLS, MPEG-TS, MP4 ve MKV
• Ses ve altyazı seçimi, kendi altyazı dosyalarınız
• Üstte kalan mini oynatıcı, uyku zamanlayıcısı, görüntü modları

MAC İÇİN
• Her yerden hızlı arama, menü çubuğundan denetim
• Araç takımları, Spotlight, Kestirmeler ve medya tuşları
• Yedekleme ve geri yükleme

TV'NİZ İÇİN DE
Listelerinizi, favorilerinizi ve geçmişinizi ücretsiz LG ve Samsung TV uygulamalarına kendi ağınızda, 6 haneli kodla şifreli olarak aktarın.

GİZLİLİK
Hesap yok, reklam yok, analitik yok. Her şey Mac'inizde kalır. Ücretsiz ve açık kaynak; Türkçe ve İngilizce.
```

## Review notes (paste into App Review Information → Notes)

```text
HLS Stream Player is a media player for playlists the user provides. It contains no content, offers no playlists or
subscriptions, and has no account, purchases or ads. No sign-in is needed.

To test it:
1. Click "Add Playlist", choose "M3U URL" and enter
   https://raw.githubusercontent.com/yavuzKomecoglu/hls-stream-player/main/demo/demo-playlist.m3u
2. The list holds public test streams (Apple, Mux, Unified Streaming) and the Blender Foundation's open movies (CC BY).
3. Open Movies, pick "Tears of Steel" and press Play.

Permissions:
- Incoming connections / local network: only for Settings > TV, where the user sends playlists to our TV app on the same
  network. The Mac listens only after the user presses Start Transfer, until the transfer ends.
- Arbitrary loads (HTTP): users' playlists and streams are often served over plain HTTP from addresses we cannot know.

Video is decoded with VLCKit (VideoLAN, LGPL 2.1), a dynamic framework. Notices: Settings > About > Open Source Licenses.
The app's source code: https://github.com/yavuzKomecoglu/hls-stream-player
```
