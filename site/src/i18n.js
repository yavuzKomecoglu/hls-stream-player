// English lives in index.html; this is the Turkish text for each data-t key.
const TR = {
  soundOn: "Sesi aç", soundOff: "Sesi kapat",
  lead: "Kendi M3U listenizi ya da Xtream Codes hesabınızı Canlı TV, Filmler ve Diziler'e dönüştüren ücretsiz, açık kaynak oynatıcı.",
  get: "Uygulamayı indirin", try: "Bu TV'de deneyin",
  listTitle: "Listeniz aslında bir metin dosyası",
  listText: "Sağlayıcınızın yazdığı sırayla dizilmiş binlerce satır. Uygulama her satırı okur, S01E02 gibi bölümleri tanır ve her şeyi doğru rafa koyar.",
  remoteTitle: "Kumanda sizde",
  remoteText: "Ekrandaki, LG TV uygulamasının kendisi; demo bir liste oynatıyor. Kumandaya tıklayın, ekranı işaret edin ya da ok tuşlarını, Enter ve Esc'yi kullanın.",
  remoteTouch: "Ekrandaki, LG TV uygulamasının kendisi; demo bir liste oynatıyor. Aşağıdaki tuşları kullanın ya da doğrudan ekrana dokunun.",
  remoteFlat: "LG Magic Remote, Samsung Smart Remote ve standart kumandalar için tasarlandı; yazılar büyük, uzun kanal listeleri akıcı.",
  back: "Geri",
  darkTitle: "Karanlıkta izlemek için",
  darkText: "Bölümün sonuna doğru Sonraki Bölüm düğmesi geri saymaya başlar. Beyaz parlak geliyorsa başka bir renk seçin ve odaya bakın.",
  color: "Buton rengi", white: "Beyaz", dark: "Koyu", blue: "Mavi", green: "Yeşil", purple: "Mor", red: "Kırmızı",
  devTitle: "TV'de ve Mac'te aynı kitaplık",
  devText: "LG, Samsung ve Mac uygulamaları aynı tasarımı paylaşır; film ve bölümler kaldığınız yerden devam eder.",
  devMac: "Mac'te ayrıca yüzen mini oynatıcı, yan yana dört kanala kadar izleme, ⌘K ile hızlı arama ve araç takımları var.",
  lg: "webOS 4.0 ve üstü, 2018 ve sonrası", samsung: "Tizen 4.0 ve üstü, 2018 ve sonrası", mac: "macOS 14 ve üstü, Apple silicon ve Intel",
  dl: "İndir", how: "Nasıl kurulur",
  private: "Hesap yok, reklam yok, analitik yok. Listeleriniz ve geçmişiniz cihazınızda kalır.",
  legal: "HLS Stream Player yalnızca bir oynatıcıdır. Kanal, film ya da liste içermez; izleme hakkınız olan kaynakları siz eklersiniz.",
  source: "Kaynak kodu (MIT)", guide: "Kullanım kılavuzu", issues: "Sorun bildirin", films: "TV'deki filmler:", version: "Sürüm",
};
const EN = { soundOff: "Sound off", white: "White", dark: "Dark", blue: "Blue", green: "Green", purple: "Purple", red: "Red", color: "Button color" };
for (const el of document.querySelectorAll("[data-t]")) EN[el.dataset.t] ??= el.textContent;

export let lang = "en";
export const t = (key) => (lang === "tr" ? TR : EN)[key] ?? key;

export function setLang(next) {
  lang = next;
  document.documentElement.lang = lang;
  for (const el of document.querySelectorAll("[data-t]")) el.textContent = t(el.dataset.t);
  for (const el of document.querySelectorAll("[data-t-label]")) el.setAttribute("aria-label", t(el.dataset.tLabel));
  for (const el of document.querySelectorAll("[data-img]")) el.src = `img/${el.dataset.img}-${lang}.jpg`;
  const button = document.getElementById("lang");
  button.textContent = lang === "tr" ? "English" : "Türkçe";
  button.lang = lang === "tr" ? "en" : "tr";
}
export function firstLang() {
  let saved = null;
  try { saved = localStorage.getItem("site.lang"); } catch { /* storage blocked */ }
  return saved ?? (navigator.language?.toLowerCase().startsWith("tr") ? "tr" : "en");
}
