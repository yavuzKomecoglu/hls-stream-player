// Programmes for the demo channels in public/demo.m3u: an XMLTV file made in the browser, so something is always on now.
const SHOWS = {
  "City News": [["Morning Desk", "Sabah Masası"], ["News at Noon", "Öğle Haberleri"], ["The Long Interview", "Uzun Röportaj"], ["City Report", "Şehir Raporu"]],
  "Match Day": [["Warm-Up", "Isınma"], ["Harbor United – North End", "Liman SK – Kuzeyspor"], ["Full Time", "Maç Sonu"], ["Classic Finals", "Unutulmaz Finaller"]],
  "Jazz Room": [["Late Set", "Gece Seti"], ["Piano Hour", "Piyano Saati"], ["Live from the Cellar", "Mahzenden Canlı"]],
  "Wild Coast": [["Seal Bay", "Fok Koyu"], ["The Cliff Nesters", "Kayalık Kuşları"], ["Tides", "Gelgit"], ["Night Divers", "Gece Dalışı"]],
  "Kids Corner": [["Paper Boats", "Kâğıttan Gemiler"], ["Count with Otto", "Otto ile Say"], ["The Tiny Garage", "Minik Garaj"], ["Bedtime Bears", "Uykucu Ayılar"]],
  "Old Films": [["The Lighthouse Shift", "Fener Nöbeti"], ["Last Ferry", "Son Vapur"], ["Orchard Road", "Bahçe Yolu"]],
  "Kitchen One": [["One Pot", "Tek Tencere"], ["Bread from Scratch", "Evde Ekmek"], ["Market Day", "Pazar Günü"], ["Five Ingredients", "Beş Malzeme"]],
  "Space Feed": [["Earth from Above", "Yukarıdan Dünya"], ["Launch Window", "Fırlatma Penceresi"], ["Moon Walks", "Ay Yürüyüşleri"]],
};
const LENGTHS = { "Old Films": [100, 90, 110], "Match Day": [30, 120, 30, 60], "Jazz Room": [60, 45, 90] };
const MINUTE = 60_000, DAY = 24 * 60 * MINUTE;
const stamp = (ms) => `${new Date(ms).toISOString().replace(/\D/g, "").slice(0, 14)} +0000`;

export function guideFile(lang, now = Date.now()) {
  const column = lang === "tr" ? 1 : 0, out = ['<?xml version="1.0" encoding="UTF-8"?><tv>'];
  Object.entries(SHOWS).forEach(([channel, shows], n) => {
    out.push(`<channel id="${channel}"><display-name>${channel}</display-name></channel>`);
    const lengths = LENGTHS[channel] ?? [45, 30, 60, 45];
    // Half-hour steps, a little different on each channel.
    let at = Math.floor(now / (30 * MINUTE)) * 30 * MINUTE - DAY / 2 - (n % 3) * 30 * MINUTE;
    for (let i = n; at < now + DAY * 1.5; i++) {
      const end = at + lengths[i % lengths.length] * MINUTE;
      out.push(`<programme start="${stamp(at)}" stop="${stamp(end)}" channel="${channel}"><title>${shows[i % shows.length][column]}</title></programme>`);
      at = end;
    }
  });
  return new Blob([...out, "</tv>"], { type: "application/xml" });
}
