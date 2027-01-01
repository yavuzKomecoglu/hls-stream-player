import { getPref, setPref } from "../core/store.ts";
import { receiveFromMac, sendToMac, transferAddress, TransferError, type TransferFailure } from "../core/transfer.ts";
import { msg, t } from "../core/i18n.ts";
import { h } from "./dom.ts";
import { focusFirst, glassButton, layers, popLayer, primaryButton, pushLayer, toast, type Layer } from "./pages.ts";
import { app } from "./state.ts";

const FAILURES: Record<TransferFailure, string> = {
  unsupported: msg("Bu TV'nin yazılımı şifreli aktarımı desteklemiyor."),
  unreachable: msg("Mac'e ulaşılamadı. Mac'te aktarımın başlatıldığını, iki cihazın aynı ağda olduğunu ve adresi kontrol edin."),
  code: msg("Kod hatalı. Mac'te gösterilen 6 haneli kodu girin."),
  failed: msg("Aktarım tamamlanamadı. Yeniden deneyin."),
};

/** Takes the playlists of the Mac app, or adds this TV's to them (Mac: Settings › TV). */
export function pushTransfer(): void {
  const field = (label: string, placeholder: string, value = "", inputmode = "text") => {
    const input = h("input", { class: "text-input focusable", type: "text", inputmode, placeholder }) as HTMLInputElement;
    input.value = value;
    return { input, el: h("label", { class: "field", "data-reveal": true }, h("span", null, label), input) };
  };
  const address = field(t("Mac'in adresi"), "192.168.1.20", getPref("transfer.address") ?? "");
  const code = field(t("Kod"), "123456", "", "numeric");
  const error = h("div", { class: "error" });
  const layer: Layer = { el: h("div", { class: "layer" }) };
  let busy = false;

  const run = (button: () => HTMLElement, work: (base: string, code: string) => Promise<string>) => async () => {
    if (busy) return;
    const base = transferAddress(address.input.value);
    const digits = code.input.value.replace(/\D/g, "");
    if (!base) { error.textContent = t("Mac'te gösterilen adresi girin."); return; }
    if (digits.length !== 6) { error.textContent = t(FAILURES.code); return; }
    error.textContent = "";
    busy = true;
    const label = button().querySelector("span") as HTMLElement, text = label.textContent;
    label.textContent = t("Aktarılıyor…");
    try {
      const done = await work(base, digits);
      setPref("transfer.address", address.input.value.trim());
      // The first playlist swaps the welcome screen for the tabs (see main.ts), which already removed this form.
      if (layers[layers.length - 1] === layer) popLayer();
      toast(done);
    } catch (e) {
      error.textContent = t(FAILURES[e instanceof TransferError ? e.reason : "failed"]);
    }
    label.textContent = text;
    busy = false;
  };

  const receive: HTMLElement = primaryButton(t("Mac'ten Al"), "tv", run(() => receive, async (base, digits) => {
    const { device, entries } = await receiveFromMac(base, digits);
    if (!entries.length) return t("{0} üzerinde aktarılacak playlist yok", device);
    app.applyTransfer(entries);
    return t("{0} playlist alındı", String(entries.length));
  }));
  const send: HTMLElement = glassButton(t("Mac'e Gönder"), null, run(() => send, async (base, digits) =>
    t("{0} bilgisayarına gönderildi", await sendToMac(base, digits, app.transferEntries(), "TV"))));

  layer.el.appendChild(h("div", { class: "page form", "data-vscroll": true, "data-pad-top": "60" },
    h("h1", null, t("Mac ile Aktar")),
    h("p", { class: "muted help" }, t("Mac'teki HLS Stream Player'da Ayarlar › TV bölümünü açıp aktarımı başlatın, gösterilen adresi ve kodu buraya yazın. Playlist'ler, favoriler ve izleme geçmişi aktarılır; var olanlar silinmez, birleştirilir.")),
    address.el, code.el, error,
    h("div", { class: "actions", "data-row": true, "data-reveal": true }, receive, app.sources.length ? send : null, glassButton(t("Vazgeç"), null, () => popLayer())),
  ));
  pushLayer(layer);
  requestAnimationFrame(() => focusFirst(layer.el));
}
