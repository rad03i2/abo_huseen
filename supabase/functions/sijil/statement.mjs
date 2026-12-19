import PDFDocument from "pdfkit";
import { readFileSync } from "node:fs";
import { categories, check, today } from "./rules.mjs";
import { Buffer } from "node:buffer";
const labels = {
  work: "إنجاز",
  payment: "دفعة للعامل",
  return: "إعادة للمدير",
  receipt: "قبض",
  refund: "رد للمقاول",
  attendance: "دوام",
  allocation: "تخصيص",
  adjust: "تسوية",
  opening: "افتتاح",
  reverse: "عكس",
  plan: "مخطط",
};
export function report(data, worker) {
  const w = worker && data.workers.find((w) => w.id === worker),
    s = worker ? w : data.contract;
  check(s, "كشف غير متاح");
  const p = data.project,
    party = w ? w.name : p.contractor;
  const title = w ? "كشف العامل" : "كشف " + p.label;
  const doc = new PDFDocument({
    font: null,
    size: "A4",
    margin: 0,
    autoFirstPage: false,
    info: { Title: title },
  });
  const chunks = [];
  const finished = new Promise((resolve, reject) => {
    doc.on("data", (c) => chunks.push(c));
    doc.on("error", reject);
    doc.on("end", () => resolve(Buffer.concat(chunks).toString("base64")));
  });
  doc.font(readFileSync(new URL("./Plex.ttf", import.meta.url)));
  const money = (n) => n.toLocaleString("en-US");
  function write(value, right, y, size = 13, width = 155) {
    const text = String(value);
    doc.fontSize(size);
    while (doc.widthOfString(text) > width && size > 6) doc.fontSize(--size);
    doc.text(text, right - doc.widthOfString(text), y, { lineBreak: false });
  }
  const close = data.closures.find(
    (c) => !c.old && c.from === data.from && c.date === data.to,
  );
  const rows = [["رصيد سابق", "", money(s.opening), ""]];
  if (w && s.missing) rows.push(["أيام غير مسجلة", s.missing, "", ""]);
  if (!w) {
    data.categories.forEach((c, i) =>
      rows.push([
        categories[i],
        c.qty + " / " + c.full + " / " + c.partial,
        money(c.remaining),
        "منجز / مسدد / جزئي",
      ]),
    );
    if (s.unmatched) rows.push(["افتتاح مختصر", "قيد المطابقة", "", ""]);
    rows.push(["غير موزع", "", money(data.free), ""]);
  }
  for (const e of [...s.history].reverse()) {
    rows.push([
      e.state ?? labels[e.kind],
      e.date,
      e.pending ? "غير مسعّر" : money(e.value ?? e.amount),
      money(e.balance),
    ]);
    if (e.kind === "attendance") {
      rows.push(["دقائق عادية", e.minutes, "دقائق إضافية", e.overtime]);
      const clock = (m) =>
        String(Math.floor(m / 60)).padStart(2, "0") +
        ":" +
        String(m % 60).padStart(2, "0");
      for (const seg of e.segments)
        rows.push([seg.location, clock(seg.start), clock(seg.end), seg.pause]);
    }
    if (e.kind === "work")
      rows.push([
        categories[e.cat],
        e.qty,
        e.price == null ? "غير مسعّر" : money(e.price),
        "",
      ]);
  }
  rows.push([
    "الرصيد النهائي",
    "",
    s.pending ? "غير مكتمل" : money(s.balance),
    "",
  ]);
  const pages = Math.ceil(rows.length / 22);
  for (let i = 0; i < pages; i++) {
    doc.addPage();
    doc.fillColor("#151619");
    write(title, 550, 36, 23, 240);
    write(p.name, 550, 74, 16, 225);
    write(party, 275, 74, 16, 235);
    write(data.from + "  —  " + data.to, 550, 105, 13, 260);
    write(p.currency, 280, 105);
    write(close ? "معتمد " + close.version : "مسودة", 120, 105);
    doc.rect(36, 140, 523, 32).fill("#edf4f3");
    const row = (values, y) =>
      values.forEach((v, j) =>
        write(v, [545, 375, 250, 140][j], y, 12, [160, 116, 100, 104][j]),
      );
    doc.fillColor("#006d73");
    row(["الحركة", "التاريخ", "القيمة", "الرصيد"], 146);
    rows.slice(i * 22, (i + 1) * 22).forEach((r, j) => {
      const y = 182 + j * 27;
      doc.fillColor("#151619");
      row(r, y);
      doc
        .moveTo(36, y + 23)
        .lineTo(559, y + 23)
        .strokeColor("#e8eaed")
        .stroke();
    });
    write(i + 1 + " / " + pages, 100, 799);
    write("الإصدار", 550, 799);
    write(today(), 465, 799);
  }
  doc.end();
  return finished;
}
