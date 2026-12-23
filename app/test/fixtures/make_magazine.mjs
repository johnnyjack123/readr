// Generates a magazine-like test PDF. Page 1: two columns, quotes, a tinted
// info box, a chart across both columns with labels, a photo in one column
// and a column rule. Page 2: an article ending beside a pale contact box with
// icons. Page 3: three columns of letters; a two-line title at the foot of a
// column, and a contact box with close rules that interrupts a letter.
// Usage: node make_magazine.mjs magazine.pdf
import { writeFileSync } from 'node:fs';

const W = 595, H = 842, M = 50, GUT = 18;
const COLW = (W - 2 * M - GUT) / 2;
const win = { 'ä': 0xe4, 'ö': 0xf6, 'ü': 0xfc, 'ß': 0xdf, 'Ä': 0xc4, 'Ö': 0xd6, 'Ü': 0xdc, '„': 0x84, '“': 0x93, '’': 0x92, '–': 0x96 };
const enc = (s) => {
  const out = [];
  for (const ch of s) {
    let b = win[ch] ?? ch.charCodeAt(0);
    if (b === 0x28 || b === 0x29 || b === 0x5c) out.push(0x5c);
    out.push(b);
  }
  return Buffer.from(out).toString('latin1');
};

let ops = '';
const text = (font, size, x, top, s) => {
  ops += `BT /${font} ${size} Tf ${x.toFixed(2)} ${(H - top - size * 0.8).toFixed(2)} Td (${enc(s)}) Tj ET\n`;
};
const rect = (rgb, x, top, w, h) => {
  ops += `${rgb.join(' ')} rg ${x} ${H - top - h} ${w} ${h} re f 0 0 0 rg\n`;
};

// Courier: every glyph is 0.6 em wide, so wrapping is exact.
function wrap(words, size, width) {
  const max = Math.floor(width / (size * 0.6));
  const lines = [];
  let cur = '';
  for (let w of words) {
    while (true) {
      const cand = cur ? `${cur} ${w}` : w;
      if (cand.length <= max) { cur = cand; break; }
      const room = max - (cur ? cur.length + 1 : 0) - 1;
      if (w.length > 8 && room >= 4) {
        lines.push(`${cur ? cur + ' ' : ''}${w.slice(0, room)}-`);
        w = w.slice(room);
        cur = '';
        continue;
      }
      lines.push(cur);
      cur = '';
    }
  }
  if (cur) lines.push(cur);
  return lines;
}

// Flows paragraphs into a column between [top, bottom]; returns the rest.
function flow(paras, x, top, bottom, size = 9, lead = 11) {
  let y = top;
  while (paras.length) {
    const lines = wrap(paras[0].split(' '), size, COLW);
    while (lines.length) {
      if (y + lead > bottom) {
        paras[0] = lines.join(' ').replace(/- /g, '');
        return paras;
      }
      text('F1', size, x, y, lines.shift());
      y += lead;
    }
    paras.shift();
    y += lead * 0.6;
  }
  return paras;
}

const body = [
  'Die Fritzbox kann mehr als Internet: Seit einigen Versionen steuert sie auch Steckdosen, Thermostate und Lampen. Wir wollten wissen, wie gut das im Alltag funktioniert und ob man dafür noch eine eigene Zentrale braucht.',
  'Für den Test haben wir mehrere Geräte angeschlossen und die Smart-Home-Funktionen über Wochen genutzt. Auch wenn die Komponenten heute weniger heiß werden, ist der Unterschied zu 1G immer noch bemerkenswert – vor allem 10GBase-T ist da immer noch heftig, nur SFP+, DAC und Fiber sind mittlerweile erträglich.',
  'Die Einrichtung gelingt schnell. Die Oberfläche nennt das Ganze „Smart Home“ und zeigt jedes Gerät mit seinem Zustand. Regeln lassen sich nach Uhrzeit, Temperatur oder Anwesenheit anlegen, wobei die Auswahl an Bedingungen überschaubar bleibt.',
  'Wer mehr will, landet schnell bei Home Assistant. Dort laufen die Geräte der Fritzbox ebenfalls, sodass man klein anfangen und später umsteigen kann. Die Fritzbox bleibt dann einfach das Gateway für die DECT-Geräte im Haus.',
  'Im Dauerbetrieb fiel auf, dass Schaltbefehle manchmal mehrere Sekunden brauchen. Bei Lampen stört das, bei Heizkörpern merkt man es kaum. Die Messwerte der Steckdosen sind dagegen genau und lassen sich als Verlauf exportieren.',
  'Unterm Strich ist die Hardware gut, die Software aber schwach. Für einfache Aufgaben reicht sie, für Automatisierungen mit mehreren Bedingungen nicht. Mehr dazu steht in der nächsten Ausgabe der c’t 15/2026 ab Seite 40.',
  'Die Stromaufnahme der Steckdosen liegt im Leerlauf unter einem Watt. Mehr als 3 Watt für 10GBase-T verlangt eigentlich nach einem extra Lüfter. Der wird aber oft gespart und dann heizen sich die Gehäuse auf.',
  'Fazit: Wer schon eine Fritzbox hat, bekommt ein solides Einstiegssystem ohne Zusatzkosten. Wer viel automatisieren will, sollte gleich zu einer offenen Lösung greifen und die Fritzbox nur als Funkbrücke nutzen.',
];

// Running header and footer.
text('F1', 7, M, 28, 'c’t 14/2026');
text('F1', 7, W - M - 20, 28, 'Test');
text('F1', 7, M, 812, '96');
text('F1', 7, W - M - 70, 812, 'c’t 14/2026');

// Headline and deck across both columns.
text('F2', 22, M, 60, 'Fritzbox im Praxistest');
text('F3', 11, M, 92, 'Einfache Smart-Home-Funktionen, die erstaunlich weit tragen');

// Column rule.
ops += `0.5 w ${W / 2} ${H - 790} m ${W / 2} ${H - 125} l S\n`;

const X1 = M, X2 = M + COLW + GUT;
let rest = [...body];
// Upper part: left column has a tinted info box in the middle.
rest = flow(rest, X1, 125, 250);
rect([0.78, 0.78, 0.78], X1 - 4, 256, COLW + 8, 70);
text('F1', 9, X1, 262, 'Info: Die Fritzbox 7690 kann');
text('F1', 9, X1, 273, 'Zigbee und DECT. Thread folgt');
text('F1', 9, X1, 284, 'mit einem Update. Matter wird');
text('F1', 9, X1, 295, 'bereits unterstützt, aber nur');
text('F1', 9, X1, 306, 'als Controller.');
rest = flow(rest, X1, 335, 385);
rest = flow(rest, X2, 125, 385);

// Chart across both columns: bars, a photo strip and labels inside.
const CT = 400, CH = 150;
rect([0.93, 0.95, 0.98], M, CT, W - 2 * M, CH);
const bars = [[0.85, 0.3, 0.2], [0.2, 0.5, 0.85], [0.25, 0.7, 0.35]];
for (let i = 0; i < 9; i++) {
  const h = 30 + ((i * 37) % 90);
  rect(bars[i % 3], M + 30 + i * 50, CT + CH - 20 - h, 30, h);
}
ops += `q 90 0 0 60 ${W - M - 100} ${H - CT - 70} cm /Im1 Do Q\n`;
text('F3', 7, M + 30, CT + CH - 14, '2024');
text('F3', 7, M + 180, CT + CH - 14, '2025');
text('F3', 7, M + 330, CT + CH - 14, '2026');
text('F3', 7, M + 8, CT + 8, 'Watt');
text('F1', 7.5, X1, CT + CH + 8, 'Bild: Stromaufnahme im Vergleich der Jahre');

// Lower part: right column holds a photo, text continues under it.
rest = flow(rest, X1, 580, 790);
ops += `q ${COLW} 0 0 110 ${X2} ${H - 690} cm /Im1 Do Q\n`;
text('F1', 7.5, X2, 694, 'Foto: Die Fritzbox im Testlabor');
rest = flow(rest, X2, 710, 790);

const page1 = ops;
ops = '';

// Page 2: the end of an article beside a pale contact box. The left column
// closes with a signature and a small end mark (a drawing); the box holds
// icons (drawings) with short labels and rules, then running text. Nothing
// here may be cut out as a picture together with the article text.
const more = [
  'Die Messwerte zeigen, dass sich die Unterschiede zwischen den Modellen vor allem im Leerlauf bemerkbar machen. Unter Last liegen alle Geräte nah beieinander und die Lüfter bleiben leise.',
  'Mittlerweile ergibt der Umstieg auf 2,5 Gigabit auch zu Hause einen Mehrwert für alle, die große Dateien zwischen Rechner und NAS kopieren. Mehr als 3 Watt für einen Port verlangt aber nach einem Lüfter, der oft gespart wird, und dann heizen sich die Geräte auf.',
];
text('F1', 7, M, 28, 'c’t 14/2026');
rest = flow(more, X1, 70, 300);
// Signature with its end mark at the end of the column.
text('F1', 9, X1 + COLW - 16 - 8 * 5.4, 306, 'Zeitkind');
rect([0, 0, 0], X1 + COLW - 13, 306, 11, 7);
ops += `0 0 0 rg ${X1 + COLW - 11} ${H - 313} m ${X1 + COLW - 8} ${H - 317} l ${X1 + COLW - 6} ${H - 313} l f\n`;
text('F2', 9, X1, 340, 'Mehr zur Fritzbox im Heft');

const BX = X2 - 6, BT = 70, BW = COLW + 12;
rect([0.9, 0.9, 0.91], BX, BT, BW, 380);
text('F2', 12, X2, BT + 10, 'Leserforum');
const contacts = ['redaktion@ct.de', 'c’t Forum', 'c’t Magazin', 'ct_magazin', '@ct_Magazin', 'c’t magazin'];
contacts.forEach((label, i) => {
  const top = BT + 40 + i * 34;
  rect([0, 0, 0], X2 + 2, top, 14, 12);
  text('F2', 11, X2 + 40, top, label);
  ops += `0.6 w ${X2} ${H - top - 22} m ${X2 + COLW} ${H - top - 22} l S\n`;
});
flow(
  ['Ausgewählte Zuschriften veröffentlichen wir ohne weitere Angaben und behalten uns Kürzungen vor. Antworten der Redaktion sind kursiv gesetzt.'],
  X2, BT + 40 + 6 * 34 + 4, BT + 375,
);
flow(
  [
    'Unter dem Kasten geht es mit dem nächsten Beitrag weiter. Er beginnt in der linken Spalte und läuft über die ganze Seite, ohne Bilder oder Kästen dazwischen.',
    'Auch hier bleibt der Text in zwei Spalten, damit die Seite wie ein Magazin aussieht und die Erkennung echte Spalten sieht.',
  ],
  X1, 470, 790,
);
flow(
  ['Die rechte Spalte schließt die Seite ab. Sie enthält nur Fließtext, damit der Kasten darüber das einzige Element mit Fläche bleibt.'],
  X2, 470, 790,
);
const page2 = ops;
ops = '';

// Page 3: three columns, rows of the contact box 25 pt apart and rules
// shorter than a quarter of the page, as in a c't letters page.
const M3 = 40, GUT3 = 12, COL3 = (W - 2 * M3 - 2 * GUT3) / 3;
const C1 = M3, C2 = M3 + COL3 + GUT3, C3 = M3 + 2 * (COL3 + GUT3);
// Courier 8 pt: 34 characters fill a column.
const lines3 = (x, top, rows, lead = 10) => rows.forEach((row, i) => text('F1', 8, x, top + i * lead, row));
lines3(C1, 65, [
  'Ich habe ein Gateway, drei Boxen',
  'und vier Thermostate im Haus ver-',
  'teilt. Warum kann ich keinen Off-',
  'set für den Temperatursensor ein-',
  'stellen, so wie bei den Steckdo-',
  'sen? Es macht einen erheblichen',
  'Unterschied, ob die an einer Au-',
  'ßenwand oder einer Innenwand mon-',
  'tiert sind. Außerdem weichen alle',
  'meine Thermostate um ein Grad ab.',
]);
text('F1', 8, C1 + COL3 - 4.8 * 4 - 14, 173, 'Typ0');
rect([0, 0, 0], C1 + COL3 - 11, 173, 10, 7);
text('F2', 12.5, C1, 197, 'Zeitkristall vs.');
text('F2', 12.5, C1, 213, 'Schwingungsquarz');
text('F3', 6.5, C1, 232, 'Zeitkristalle: Materie, die nie zur Ruhe kommt,');
text('F3', 6.5, C1, 240, 'c’t 14/2026, S. 112');
lines3(C1, 257, [
  'Wie muss ich mir den grundlegen-',
  'den Unterschied zwischen einem',
  'Zeitkristall und einem Quarzos-',
  'zillator vorstellen, der ja ein',
  'Kristall ist (beziehungsweise die',
]);

const B3 = 65;
rect([0.91, 0.92, 0.94], C2, B3, COL3, 236);
ops += '0.1 0.3 0.55 rg\n';
ops += `BT /F2 11 Tf ${C2 + 6} ${H - B3 - 8 - 9.6} Td (${enc('Wir freuen uns über Post')}) Tj ET\n0 0 0 rg\n`;
['redaktion@ct.de', 'c’t Forum', 'c’t Magazin', 'ct_magazin', '@ct_Magazin', 'c’t magazin'].forEach((label, i) => {
  const top = B3 + 32 + i * 25;
  rect([0, 0, 0], C2 + 8, top, 11, 9);
  text('F2', 9, C2 + 38, top, label);
  ops += `0.6 w ${C2 + 8} ${H - top - 16} m ${C2 + COL3 - 12} ${H - top - 16} l S\n`;
});
text('F3', 8, C2 + 6, B3 + 186, 'Ausgewählte Zuschriften drucken');
text('F3', 8, C2 + 6, B3 + 196, 'wir ab. Bei Bedarf kürzen wir sinn-');
text('F3', 8, C2 + 6, B3 + 206, 'wahrend.');
text('F3', 8, C2 + 6, B3 + 216, 'Antworten sind kursiv gesetzt.');
lines3(C2, 315, [
  'Kombination einer Quarzkristall-',
  'scheibe mit einem Piezokristall),',
  'der durch Anregen mit einer Span-',
  'nung mechanisch schwingt? Nach',
  'meinem Verständnis sind das auch',
  'über die Zeit wechselnde Zustän-',
  'de. Was macht also einen Zeitkri-',
  'stall anders?',
]);
text('F1', 8, C2 + COL3 - 4.8 * 14 - 14, 399, 'Psychatroniker');
rect([0, 0, 0], C2 + COL3 - 11, 399, 10, 7);
lines3(C2, 421, [
  'Ein Quarzoszillator schwingt, weil',
  'Quarz ein piezoelektrisches Mate-',
  'rial ist: Legt man eine Spannung',
  'an den Kristall, verformt er sich.',
  'Ein Zeitkristall hingegen schwingt',
  'von allein, in einem Takt, den es',
  'im Antrieb nicht gibt.',
]);
text('F2', 12.5, C3, 65, 'DSGVO einhegen');
lines3(C3, 89, [
  'Aus den letzten Standpunkten zum',
  'Datenschutzrecht spricht eine ge-',
  'wisse Glorifizierung der DSGVO,',
  'die diese aus rechtswissenschaft-',
  'licher Sicht nicht verdient. Schon',
  'angesichts der handwerklichen',
  'Qualitätsmängel handelt es sich',
  'dabei um ein schlecht gemachtes',
  'Gesetz, das an diversen Stellen',
  'Nachbesserungen verdient.',
]);
const page3 = ops;

// 48x32 RGB gradient image.
const IW = 48, IH = 32;
const px = Buffer.alloc(IW * IH * 3);
for (let y = 0; y < IH; y++) for (let x = 0; x < IW; x++) {
  const o = (y * IW + x) * 3;
  px[o] = 40 + x * 4; px[o + 1] = 60 + y * 5; px[o + 2] = 160 - x * 2;
}

const resources = '/Resources << /Font << /F1 5 0 R /F2 6 0 R /F3 7 0 R >> /XObject << /Im1 8 0 R >> >>';
const streams = { 4: Buffer.from(page1, 'latin1'), 10: Buffer.from(page2, 'latin1'), 12: Buffer.from(page3, 'latin1') };
const objs = [
  '<< /Type /Catalog /Pages 2 0 R >>',
  '<< /Type /Pages /Kids [3 0 R 9 0 R 11 0 R] /Count 3 >>',
  `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${W} ${H}] ${resources} /Contents 4 0 R >>`,
  null,
  '<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>',
  '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
  '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
  null,
  `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${W} ${H}] ${resources} /Contents 10 0 R >>`,
  null,
  `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${W} ${H}] ${resources} /Contents 12 0 R >>`,
  null,
];
const parts = [Buffer.from('%PDF-1.4\n', 'latin1')];
const offsets = [];
let len = parts[0].length;
const push = (b) => { parts.push(b); len += b.length; };
objs.forEach((o, i) => {
  offsets.push(len);
  const n = i + 1;
  if (streams[n]) {
    push(Buffer.from(`${n} 0 obj\n<< /Length ${streams[n].length} >>\nstream\n`, 'latin1'));
    push(streams[n]);
    push(Buffer.from('\nendstream\nendobj\n', 'latin1'));
  } else if (n === 8) {
    push(Buffer.from(`8 0 obj\n<< /Type /XObject /Subtype /Image /Width ${IW} /Height ${IH} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Length ${px.length} >>\nstream\n`, 'latin1'));
    push(px);
    push(Buffer.from('\nendstream\nendobj\n', 'latin1'));
  } else {
    push(Buffer.from(`${n} 0 obj\n${o}\nendobj\n`, 'latin1'));
  }
});
const xref = len;
let x = `xref\n0 ${objs.length + 1}\n0000000000 65535 f \n`;
for (const o of offsets) x += `${String(o).padStart(10, '0')} 00000 n \n`;
x += `trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`;
push(Buffer.from(x, 'latin1'));
writeFileSync(process.argv[2], Buffer.concat(parts));
console.log('wrote', process.argv[2]);
