import { test } from "node:test";
import assert from "node:assert/strict";
import { gzipSync } from "node:zlib";
import { channelKey, decodeXml, fetchGuide, nowNext, parseXmltvDate, programmesOf, XmltvReader } from "../src/core/xmltv.ts";
import { parseShortEpg, xtreamStreamId } from "../src/core/xtream.ts";

const H = 3600_000;
const NOW = Date.UTC(2027, 0, 1, 18, 0);
const WINDOW = { from: NOW - 3 * H, to: NOW + 36 * H };
const wanted = [{ tvgId: "TRT1.tr", name: "TRT 1" }, { name: "TR: Kanal Bir FHD" }, { tvgId: "yok", name: "Haber" }];
const XML = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE tv SYSTEM "xmltv.dtd"><tv>
<channel id="trt1.tr"><display-name lang="tr">TRT 1</display-name></channel>
<channel id="k1"><display-name>Başka</display-name><display-name>Kanal Bir HD</display-name></channel>
<channel id="haber"><icon src="x"/></channel>
<channel id="other"><display-name>Other</display-name></channel>
<programme start="20270101200000 +0300" stop="20270101213000 +0300" channel="trt1.tr"><title lang="tr">Ana Haber &amp; Hava</title><desc>…</desc></programme>
<programme start="20270101213000 +0300" stop="20270101230000 +0300" channel="trt1.tr"><title><![CDATA[Dizi <1>]]></title></programme>
<programme start="20261225200000 +0300" stop="20261225213000 +0300" channel="trt1.tr"><title>Geçen hafta</title></programme>
<programme channel='k1' start='202701011700'><title>Sonu yok</title></programme>
<programme channel='k1' start='202701011900'><title>Son</title></programme>
<programme start="20270101170000" stop="20270101190000" channel="haber"><title>Kimlikten</title></programme>
<programme start="20270101170000" stop="20270101190000" channel="other"><title>İstenmeyen</title></programme>
</tv>`;

const read = (xml: string, size: number) => {
  const r = new XmltvReader(wanted, WINDOW);
  for (let i = 0; i < xml.length; i += size) r.push(xml.substring(i, i + size));
  return r.finish();
};

test("keeps the playlist's channels near now, by id or by name", () => {
  const g = read(XML, 1e9);
  assert.deepEqual(programmesOf(g, wanted[0]).map((p) => p.title), ["Ana Haber & Hava", "Dizi <1>"]);
  assert.deepEqual(programmesOf(g, wanted[1]), [
    { title: "Sonu yok", start: NOW - H, end: NOW + H }, { title: "Son", start: NOW + H, end: NOW + 2 * H }]);
  assert.deepEqual(programmesOf(g, wanted[2]).map((p) => p.title), ["Kimlikten"]);
  assert.deepEqual(Object.keys(g.channels).sort(), ["haber", "k1", "trt1.tr"]);
  assert.deepEqual(programmesOf(g, { name: "Bilinmeyen" }), []);
});

test("the result does not depend on where the download is cut", () => {
  const whole = JSON.stringify(read(XML, 1e9));
  for (const size of [1, 7, 64, 500]) assert.equal(JSON.stringify(read(XML, size)), whole);
});

test("repeated and overlapping programmes", () => {
  const p = (start: string, stop: string, title: string) => `<programme start="${start}" stop="${stop}" channel="TRT1.tr"><title>${title}</title></programme>`;
  const g = read(p("20270101180000", "20270101200000", "A") + p("20270101190000", "20270101210000", "B") + p("20270101190000", "20270101210000", "B2"), 1e9);
  assert.deepEqual(programmesOf(g, wanted[0]), [{ title: "A", start: NOW, end: NOW + H }, { title: "B2", start: NOW + H, end: NOW + 3 * H }]);
});

test("dates, entities and names", () => {
  assert.equal(parseXmltvDate("20270101210000 +0300"), NOW);
  assert.equal(parseXmltvDate("20270101133000 -0430"), NOW);
  assert.equal(parseXmltvDate("202701011800"), NOW);
  assert.ok(isNaN(parseXmltvDate("dün")));
  assert.equal(decodeXml("A &#252;&#x15F; &quot;B&quot; &bilinmez;"), 'A üş "B" &bilinmez;');
  assert.equal(channelKey("TR: Kanal-D [Yedek] HD"), "kanald");
  assert.equal(channelKey("KANAL D"), "kanald");
  assert.notEqual(channelKey("TRT 1"), channelKey("TRT 2"));
  assert.notEqual(channelKey("Canal+"), channelKey("Canal"));
  assert.equal(channelKey("Матч ТВ HD"), channelKey("матч тв"));
});

test("now and next", () => {
  const list = [{ title: "A", start: NOW - H, end: NOW }, { title: "B", start: NOW, end: NOW + H }, { title: "C", start: NOW + 2 * H, end: NOW + 3 * H }];
  assert.equal(nowNext(list, NOW).now?.title, "B");
  assert.equal(nowNext(list, NOW).next?.title, "C");
  assert.deepEqual([nowNext(list, NOW + H).now, nowNext(list, NOW + H).next?.title], [undefined, "C"]);
  assert.deepEqual(nowNext(list, NOW + 5 * H), {});
});

test("downloads plain, gzipped and Turkish-encoded guides", async () => {
  const get = (bytes: Uint8Array) => fetchGuide("http://x/guide", wanted, WINDOW, async () => new Response(bytes as any));
  const expected = JSON.stringify(read(XML, 1e9));
  assert.equal(JSON.stringify(await get(Buffer.from(XML))), expected);
  assert.equal(JSON.stringify(await get(gzipSync(XML))), expected);
  const latin = XML.replace("UTF-8", "ISO-8859-9").replace("Ana Haber", "Şimdi");
  const bytes = Uint8Array.from(latin, (c) => ({ "Ş": 0xde, "ş": 0xfe, "İ": 0xdd, "…": 0x2e } as Record<string, number>)[c] ?? c.charCodeAt(0));
  assert.equal(programmesOf(await get(bytes), wanted[0])[0].title, "Şimdi & Hava");
  await assert.rejects(fetchGuide("http://x", wanted, WINDOW, async () => new Response("", { status: 404 })));
});

test("a large gzipped guide is read in reasonable time", async () => {
  const many: string[] = [];
  for (let c = 0; c < 1000; c++) for (let i = 0; i < 100; i++) {
    many.push(`<programme start="202701${10 + (i % 4)}${10 + (i % 10)}0000" stop="202701${10 + (i % 4)}${11 + (i % 10)}0000" channel="c${c}"><title>Program ${i}</title><desc>Uzun bir açıklama metni</desc></programme>\n`);
  }
  const start = performance.now();
  await fetchGuide("http://x", wanted, WINDOW, async () => new Response(gzipSync(many.join("")) as any));
  assert.ok(performance.now() - start < 3000);
});

test("Xtream short guide: base64 or plain titles, string or number times", () => {
  const b = (s: string) => Buffer.from(s).toString("base64");
  const list = parseShortEpg(JSON.stringify({ epg_listings: [
    { title: b("Gece Kuşağı"), description: "", start_timestamp: "7200", stop_timestamp: "9000" },
    { title: "Düz metin", start_timestamp: 3600, end_timestamp: 7200 },
    { title: b("Bozuk"), start_timestamp: "x" }, null ] }));
  assert.deepEqual(list.map((p) => [p.title, p.start, p.end]), [["Düz metin", 3_600_000, 7_200_000], ["Gece Kuşağı", 7_200_000, 9_000_000]]);
  for (const raw of ["", "[]", "{}", "<html>"]) assert.deepEqual(parseShortEpg(raw), []);
  assert.equal(xtreamStreamId("http://h/live/u/p/123.ts"), "123");
  assert.equal(xtreamStreamId("http://h/u/p/123"), "123");
  assert.equal(xtreamStreamId("http://h/list/index.m3u8"), undefined);
});
