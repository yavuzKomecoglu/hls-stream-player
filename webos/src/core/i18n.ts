/**
 * UI translations (Turkish / English).
 *
 * The Turkish text is the key, so call sites stay readable: `t("Canlı TV")`, `t("{0} kanal", n)`.
 * `{0}`, `{1}`… are placeholders; numbers are formatted for the active language. English entries may be
 * `[singular, plural]`, chosen by the first numeric argument (1 → singular). A key without an English
 * entry falls back to the Turkish key. `msg("…")` only marks a string for translation (for constant
 * tables evaluated before the language is known); translate it with `t()` when rendering.
 *
 * Deliberately avoids Intl.PluralRules and other APIs missing on webOS 4.x (Chromium 53).
 */

export type Language = "tr" | "en";
export type LanguagePref = "system" | Language;
export const LANGUAGE_PREFS: LanguagePref[] = ["system", "tr", "en"];

type Entry = string | [one: string, other: string];

export const EN: Record<string, Entry> = {
  // Tabs & navigation
  "Ana Sayfa": "Home",
  "Canlı TV": "Live TV",
  "Filmler": "Movies",
  "Diziler": "Series",
  "Favoriler": "Favorites",
  "Son İzlenenler": "Recently Watched",
  "Ara": "Search",
  "Ayarlar": "Settings",
  "Yükleniyor…": "Loading…",

  // Loading / errors
  "Playlist yüklenemedi": "Couldn't load the playlist",
  "Tekrar Dene": "Try Again",
  "Playlist yükleniyor…": "Loading playlist…",
  "Sunucu HTTP {0} döndürdü.": "The server returned HTTP {0}.",
  "Önbellek bozuk, playlist'i yenileyin.": "The cache is corrupt; refresh the playlist.",
  "Playlist içinde oynatılabilir bir kayıt bulunamadı.": "No playable entries were found in the playlist.",
  "Sunucu yanıt vermedi (zaman aşımı).": "The server didn't respond (timed out).",
  "Kullanıcı adı veya şifre hatalı (sunucu girişi reddetti).": "Wrong username or password (the server rejected the login).",
  "Sunucu bu cihazın isteğini reddetti (HTTP {0}).": "The server rejected this device's request (HTTP {0}).",
  "Sunucudan geçersiz yanıt alındı. Adresin bir Xtream Codes paneli olduğundan emin olun.":
    "Received an invalid response from the server. Make sure the address is an Xtream Codes panel.",
  "Hesap aktif değil (durum: {0}).": "The account is not active (status: {0}).",

  // Toasts
  "Favorilere eklendi": "Added to Favorites",
  "Favorilerden çıkarıldı": "Removed from Favorites",
  "Kategori sabitlendi": "Category pinned",
  "Sabitleme kaldırıldı": "Category unpinned",
  "{0} seçildi": "{0} selected",
  "Yenileniyor…": "Refreshing…",
  "Playlist silindi": "Playlist deleted",
  "Playlist eklendi": "Playlist added",

  // Cards, shelves, counts
  "{0} sezon": ["{0} season", "{0} seasons"],
  "{0} bölüm": ["{0} episode", "{0} episodes"],
  "{0} kanal": ["{0} channel", "{0} channels"],
  "{0} film": ["{0} movie", "{0} movies"],
  "{0} dizi": ["{0} series", "{0} series"],
  "{0} kategori": ["{0} category", "{0} categories"],
  "{0} KANAL": ["{0} CHANNEL", "{0} CHANNELS"],
  "Tümünü Gör": "See All",
  "Tümünü Gör ({0})": "See All ({0})",
  "Sırala: {0}": "Sort: {0}",

  // Sort orders (sorting.ts)
  "Varsayılan": "Default",
  "Eklenme tarihi": "Date added",
  "A → Z": "A → Z",
  "Z → A": "Z → A",
  "Yıl": "Year",
  "Puan": "Rating",

  // Home
  "ÖNE ÇIKAN DİZİ": "FEATURED SERIES",
  "ÖNE ÇIKAN FİLM": "FEATURED MOVIE",
  "Bölümleri Gör": "View Episodes",
  "Detaylar": "Details",
  "Kanalları kategorilere göre keşfedin.": "Explore channels by category.",
  "İzle": "Watch",
  "İzlemeye Devam Et": "Continue Watching",
  "Son İzlenen Kanallar": "Recently Watched Channels",
  "Favori Kanallar": "Favorite Channels",

  // Movies / series pages
  "Film yok": "No movies",
  "Bu playlist'te film bulunmuyor.": "This playlist has no movies.",
  "Dizi yok": "No series",
  "Bu playlist'te dizi bulunmuyor.": "This playlist has no series.",

  // Category browser
  "Kategori ara": "Search categories",
  "Eşleşen kategori yok": "No matching categories",
  "Öne Çıkanlar": "Featured",
  "Tümü": "All",
  "Diğer": "Other",
  "Sabitlenenler": "Pinned",
  "Son Açılanlar": "Recently Opened",
  "Kategoriler · {0}": "Categories · {0}",
  "“{0}” içinde ara": "Search in “{0}”",
  "Kanallarda ara": "Search channels",
  "Filmlerde ara": "Search movies",
  "Dizilerde ara": "Search series",
  "{0} kategori daha var.": ["{0} more category.", "{0} more categories."],
  "Kategori Ara": "Search Categories",
  "Tüm Filmler": "All Movies",
  "Tüm Diziler": "All Series",
  "Sonuç yok": "No results",
  "“{0}” içinde": "In “{0}”",
  "Tüm kategorilerde": "In all categories",
  "Kategoriler": "Categories",

  // Favorites / history / search
  "Henüz favori yok": "No favorites yet",
  "Bir kanala, filme ya da diziye OK tuşuna uzun basarak (veya kırmızı tuşla) favorilere ekleyin.":
    "Long-press OK (or press the red button) on a channel, movie or series to add it to your favorites.",
  "Kanallar": "Channels",
  "Geçmişi Temizle": "Clear History",
  "Henüz bir şey izlenmedi": "Nothing watched yet",
  "Filmler ve Bölümler": "Movies and Episodes",
  "Kanal, film veya dizi adı": "Channel, movie or series name",
  "Film": "Movie",
  "Dizi": "Series",

  // Settings
  "Playlist'ler": "Playlists",
  "Playlist Ekle": "Add Playlist",
  "Seçili": "Selected",
  "Yeni sürümleri denetle": "Check for new versions",
  "Günde bir kez GitHub'daki son sürüm numarasına bakar; kendiliğinden hiçbir şey indirmez.": "Looks up the latest version number on GitHub once a day; never downloads anything by itself.",
  "Yeni sürüm: {0}. İndirmek için: {1}": "New version: {0}. Download it from {1}",
  "Yeni sürüm çıktı: {0} (ayrıntılar Ayarlar'da)": "New version available: {0} (see Settings)",
  "TV Rehberi": "TV Guide",
  "Tüm Kanallar": "All Channels",
  "2 saat geri": "2 h back",
  "2 saat ileri": "2 h ahead",
  "Şimdi": "Now",
  "Bilgi yok": "No information",
  "Rehber alınamadı": "Couldn't load the guide",
  "Kanal yok": "No channels",
  "Sıradaki: {0}": "Next: {0}",
  "Bu listede rehber yok. Ayarlar'da playlist'in saat düğmesiyle bir XMLTV adresi ekleyebilirsiniz.": "This playlist has no guide. You can add an XMLTV address in Settings with the playlist's clock button.",
  "Rehber adresi (XMLTV)": "Guide address (XMLTV)",
  "Boş bırakırsanız panelin kendi rehberi kullanılır.": "Leave empty to use the panel's own guide.",
  "Boş bırakırsanız listede yazan rehber kullanılır.": "Leave empty to use the guide named in the playlist.",
  "Saat kaydırma": "Time shift",
  "Kaydırma yok": "No shift",
  "{0} saat": "{0} h",
  "Programlar yanlış saatte görünüyorsa 30 dakikalık adımlarla düzeltin.": "If programmes appear at the wrong time, correct them in steps of 30 minutes.",
  "Kaydet": "Save",
  "Kaydedildi": "Saved",
  "Hakkında": "About",
  "Sürüm {0}": "Version {0}",
  "Bu uygulama, herkesin kendi HLS ve M3U yayın listelerini sade ve şık bir arayüzle izleyebilmesi için açık kaynak olarak geliştirilmiştir. İyi seyirler yo :)":
    "This app is developed as open source so that everyone can watch their own HLS and M3U playlists with a clean, elegant interface. İyi seyirler yo :)",
  "Bitiş: {0}": "Expires: {0}",
  "Süresiz": "No expiry",
  "Bağlantı: {0}/{1}": "Connections: {0}/{1}",
  "Deneme": "Trial",
  "Sistem": "System",

  // Detail screens
  "Devam Et · {0}": "Resume · {0}",
  "Baştan Başla": "Start Over",
  "Oynat": "Play",
  "Yönetmen ": "Director ",
  "Oyuncular ": "Cast ",
  "Bölümler yükleniyor…": "Loading episodes…",
  "Bölümler yüklenemedi": "Couldn't load episodes",
  "İzlemeye Başla": "Start Watching",
  "Bölüm bulunamadı": "No episodes found",
  "Sezon {0}": "Season {0}",
  "Bölüm {0}": "Episode {0}",
  "BÖLÜM {0}": "EPISODE {0}",
  "{0} dk": "{0} min",
  "S{0}": "S{0}",
  "S{0} · B{1}": "S{0} · E{1}",

  // Welcome & add playlist
  "HLS Stream Player'a Hoş Geldiniz": "Welcome to HLS Stream Player",
  "Başlamak için Xtream Codes hesabınızı ya da M3U playlist adresinizi ekleyin.":
    "To get started, add your Xtream Codes account or your M3U playlist URL.",
  "Canlı yayınlar, filmler ve diziler otomatik olarak ayrılır.": "Live channels, movies and series are sorted automatically.",
  "Ad": "Name",
  "Örn. Ev Listesi": "e.g. Home List",
  "Sunucu": "Server",
  "http://sunucu.com:8080": "http://server.com:8080",
  "Kullanıcı adı": "Username",
  "Şifre": "Password",
  "İsteğe bağlı; sağlayıcınız istiyorsa": "Optional; if your provider requires it",
  "M3U adresi": "M3U URL",
  "http://sunucu:8080/get.php?username=…&type=m3u_plus": "http://server:8080/get.php?username=…&type=m3u_plus",
  "İpucu: Sağlayıcınızın verdiği get.php?username=…&password=… linkini Sunucu alanına yapıştırırsanız bilgiler otomatik dolar.":
    "Tip: paste the get.php?username=…&password=… link from your provider into the Server field and the details fill in automatically.",
  "Yazmak için alanı seçip OK'a basın (veya tıklayın). Klavyede Enter ile sonraki alana geçin; Geri klavyeyi kapatır.":
    "To type, select a field and press OK (or click it). Press Enter on the keyboard to go to the next field; Back closes the keyboard.",
  "Ekle": "Add",
  "Sunucu, kullanıcı adı ve şifre gerekli.": "Server, username and password are required.",
  "Geçerli bir http(s) adresi girin.": "Enter a valid http(s) URL.",
  "Vazgeç": "Cancel",
  "Mac ile Aktar": "Transfer with Mac",
  "Mac'ten Al": "Get from Mac",
  "Mac'e Gönder": "Send to Mac",
  "Mac'in adresi": "Mac's address",
  "Kod": "Code",
  "Aktarılıyor…": "Transferring…",
  "Mac'te gösterilen adresi girin.": "Enter the address shown on the Mac.",
  "Mac'teki HLS Stream Player'da Ayarlar › TV bölümünü açıp aktarımı başlatın, gösterilen adresi ve kodu buraya yazın. Playlist'ler, favoriler ve izleme geçmişi aktarılır; var olanlar silinmez, birleştirilir.": "In HLS Stream Player on your Mac, open Settings › TV, start the transfer and type the address and code shown there. Playlists, favorites and watch history are transferred; nothing is deleted, both sides are merged.",
  "{0} üzerinde aktarılacak playlist yok": "{0} has no playlists to transfer",
  "{0} playlist alındı": "Playlists received: {0}",
  "{0} bilgisayarına gönderildi": "Sent to {0}",
  "Bu TV'nin yazılımı şifreli aktarımı desteklemiyor.": "This TV's software does not support encrypted transfers.",
  "Mac'e ulaşılamadı. Mac'te aktarımın başlatıldığını, iki cihazın aynı ağda olduğunu ve adresi kontrol edin.": "Couldn't reach the Mac. Check that the transfer is started on the Mac, that both devices are on the same network, and the address.",
  "Kod hatalı. Mac'te gösterilen 6 haneli kodu girin.": "Wrong code. Enter the 6-digit code shown on the Mac.",
  "Aktarım tamamlanamadı. Yeniden deneyin.": "The transfer could not be completed. Please try again.",

  // Player
  "Yayın açılamadı.": "Couldn't open the stream.",
  "Yayın açılamadı. Bağlantıyı kontrol edin.": "Couldn't open the stream. Check your connection.",
  "Yayın bağlantısı kesildi.": "The stream connection was lost.",
  "CANLI": "LIVE",
  "Bölümler": "Episodes",
  "Oynatma Listesi": "Playlist",
  "SES": "AUDIO",
  "Ses {0}": "Audio {0}",
  "Varsayılan ses izi": "Default audio track",
  "ALTYAZI": "SUBTITLES",
  "Kapalı": "Off",
  "Altyazı {0}": "Subtitle {0}",
  "GÖRÜNTÜ": "PICTURE",
  "Sığdır": "Fit",
  "Doldur": "Fill",
  "Yakınlaştır": "Zoom",
  "Ses ve Altyazı": "Audio & Subtitles",

  // Advanced Playback
  "Yeniden bağlanılıyor… {0}": "Reconnecting… {0}",
  "Yayın dondu.": "The stream froze.",
  "Oynatma": "Playback",
  "Gelişmiş Oynatma": "Advanced Playback",
  "Değişiklikler bir sonraki yayında geçerli olur.": "Changes apply from the next stream on.",
  "{0} sn": "{0} s",
  "Otomatik yeniden bağlan": "Reconnect automatically",
  "Açık": "On",
  "Yayın kesilirse veya açılamazsa yeniden dener.": "Tries again when a stream drops or fails to open.",
  "Deneme sayısı": "Number of attempts",
  "Sınırsız": "Unlimited",
  "Denemeler arası bekleme": "Delay between attempts",
  "Donan canlı yayını yeniden başlat": "Restart a frozen live stream",
  "Görüntü hata vermeden bu süre kadar donarsa yayına yeniden bağlanır.": "Reconnects when the picture stands still this long without an error.",
  "Oynatma motoru": "Playback engine",
  "Sonraki bölümü otomatik oynat": "Auto-play next episode",
  "Bölüm bitince dizinin sonraki bölümüne, sezon bitince sonraki sezona geçer.": "Continues with the next episode when one ends, and with the next season after the last one.",
  "Sonraki Bölüm butonu": "Next Episode button",
  "Geri sayım süresi": "Countdown duration",
  "Buton, bölümün bitmesine bu kadar kala görünür.": "The button appears this long before the episode ends.",
  "Buton rengi": "Button color",
  "Karanlık odada beyaz parlak geliyorsa koyu bir renk seçin.": "Choose a darker color if white is too bright in a dark room.",
  "Beyaz": "White",
  "Koyu": "Dark",
  "Mavi": "Blue",
  "Yeşil": "Green",
  "Mor": "Purple",
  "Kırmızı": "Red",
  "Sonraki Bölüm": "Next Episode",
  "Yerleşik (TV)": "Built-in (TV)",
  "hls.js": "hls.js",
  "HTML5 Video": "HTML5 Video",
  "TV'nin kendi oynatıcısı; donanımla çözer. Önerilen.": "The TV's own player with hardware decoding. Recommended.",
  "HLS (.m3u8) yayınlarını hls.js ile oynatır; diğer biçimler TV oynatıcısıyla açılır.": "Plays HLS (.m3u8) streams with hls.js; other formats open in the TV's player.",
  "HTML5 video oynatıcısı; AVPlay'in açamadığı yayınlar için deneyin.": "The HTML5 video player; try it for streams AVPlay can't open.",
  "Animasyonlar": "Animations",
  "Ekranlar ve menüler arasındaki geçiş efektleri. TV yavaş kalıyorsa kapatın.": "Transition effects between screens and menus. Turn them off if the TV feels slow.",
  "Varsayılanlara Dön": "Reset to Defaults",
  "Varsayılan ayarlar geri yüklendi": "Defaults restored",
};

let current: Language = "tr";

export function getLanguage(): Language { return current; }
export function setLanguage(language: Language): void { current = language; }

/** BCP 47 tag for number / date formatting in the active language. */
export function locale(): string { return current === "tr" ? "tr-TR" : "en-US"; }

/** A number formatted for the active language (1.234 in Turkish, 1,234 in English). */
export function fmtNum(n: number): string { return n.toLocaleString(locale()); }

/** Marks a string for translation without translating it (see the module comment). */
export function msg(key: string): string { return key; }

/** Translates `key` into the active language and fills `{0}`, `{1}`… with `args`. */
export function t(key: string, ...args: (string | number)[]): string {
  let text = key;
  if (current === "en") {
    const entry = EN[key];
    if (typeof entry === "string") text = entry;
    else if (entry) {
      let n: number | undefined;
      for (const a of args) if (typeof a === "number") { n = a; break; }
      text = n === 1 ? entry[0] : entry[1];
    }
  }
  if (!args.length) return text;
  return text.replace(/\{(\d+)\}/g, (m, i: string) => {
    const a = args[+i];
    return a === undefined ? m : typeof a === "number" ? fmtNum(a) : a;
  });
}

/** Turkish when the locale is Turkish, otherwise English. */
export function languageOf(localeTag: string | null | undefined): Language {
  return (localeTag ?? "").toLowerCase().indexOf("tr") === 0 ? "tr" : "en";
}

/** The language to use for a stored preference ("system" / "tr" / "en"; anything else = system). */
export function resolveLanguage(pref: string | null | undefined, systemLocale: string | null | undefined): Language {
  if (pref === "tr" || pref === "en") return pref;
  return languageOf(systemLocale);
}

/**
 * The TV's UI language. webOS exposes it as `PalmSystem.locale` (and via `webOS.systemInfo` when
 * webOSTV.js is loaded); the web engine also reports it as `navigator.language`.
 */
// `window`, not `globalThis`: globalThis only exists from Chromium 71, so it is a ReferenceError on
// webOS 4.x (Chromium 53) and webOS 5.x (Chromium 68) and stopped the app before its first screen.
export function systemLocale(g: unknown = typeof window !== "undefined" ? window : {}): string | undefined {
  const w = g as {
    PalmSystem?: { locale?: string };
    webOS?: { systemInfo?: { locale?: string } };
    navigator?: { language?: string; languages?: string[] };
  };
  try {
    const candidates = [w.PalmSystem?.locale, w.webOS?.systemInfo?.locale, w.navigator?.language, w.navigator?.languages?.[0]];
    for (const c of candidates) if (typeof c === "string" && c) return c;
  } catch { /* host objects may throw */ }
  return undefined;
}
