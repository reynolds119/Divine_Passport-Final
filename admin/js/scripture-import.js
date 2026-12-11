const books = [
  "1 Samuel", "2 Samuel", "1 Kings", "2 Kings", "1 Chronicles", "2 Chronicles",
  "1 Corinthians", "2 Corinthians", "1 Thessalonians", "2 Thessalonians",
  "1 Timothy", "2 Timothy", "1 Peter", "2 Peter", "1 John", "2 John", "3 John",
  "Song of Solomon", "Song of Songs", "Genesis", "Exodus", "Leviticus", "Numbers",
  "Deuteronomy", "Joshua", "Judges", "Ruth", "Ezra", "Nehemiah", "Esther", "Job",
  "Psalms", "Psalm", "Proverbs", "Ecclesiastes", "Isaiah", "Jeremiah", "Lamentations",
  "Ezekiel", "Daniel", "Hosea", "Joel", "Amos", "Obadiah", "Jonah", "Micah", "Nahum",
  "Habakkuk", "Zephaniah", "Haggai", "Zechariah", "Malachi", "Matthew", "Mark", "Luke",
  "John", "Acts", "Romans", "Galatians", "Ephesians", "Philippians", "Colossians",
  "Philemon", "Hebrews", "James", "Jude", "Revelation",
].sort((a, b) => b.length - a.length);

const referencePattern = new RegExp(
  `^((?:${books.map(book => book.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|")})\\s+\\d+:\\d+(?:[-–]\\d+)?(?:\\s*,\\s*\\d+(?:[-–]\\d+)?)*)\\s*(KJV|ASV|BSB)?\\s*(.*)$`,
  "i",
);

const cleanLine = line => line.replace(/[\u200B\u202A-\u202E\u2066-\u2069\uFEFF]/g, "").trim();
const cleanVerseText = text => text.replace(/^\[\d+\]\s*/, "").trim();

/**
 * Accepts both one-passage-per-line pipe input and pasted Bible text with a reference
 * heading followed by one or more numbered verse lines.
 */
export function parseScriptureBulk(text) {
  const rows = [];
  let current = null;
  const flush = () => {
    if (!current) return;
    const body = current.body.join("\n").trim();
    if (current.reference || body) rows.push({ reference: current.reference, body, note: current.note || null });
    current = null;
  };

  for (const rawLine of String(text).split(/\r?\n/)) {
    const line = cleanLine(rawLine);
    if (!line) continue;

    if (line.includes("|")) {
      flush();
      const [reference = "", body = "", note = ""] = line.split("|").map(value => value.trim());
      rows.push({ reference, body, note: note || null });
      continue;
    }

    const match = line.match(referencePattern);
    if (match) {
      flush();
      current = {
        reference: `${match[1]}${match[2] ? ` ${match[2].toUpperCase()}` : ""}`,
        body: [],
        note: null,
      };
      const trailingText = cleanVerseText(match[3]);
      if (trailingText) current.body.push(trailingText);
      continue;
    }

    if (current) {
      const verseText = cleanVerseText(line);
      if (verseText) current.body.push(verseText);
    }
  }
  flush();
  return rows;
}

const pdfReferencePattern = new RegExp(
  `(?:^|\\s)((?:${books.map(book => book.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|")})\\s+\\d+:\\d+(?:[-–]\\d+)?(?:\\s*,\\s*\\d+(?:[-–]\\d+)?)?)\\s*$`,
  "i",
);

export function parseScripturePdfPageText(text) {
  const cleaned = cleanLine(String(text).replace(/\s+/g, " "));
  if (!cleaned) return null;
  const match = cleaned.match(pdfReferencePattern);
  if (!match) return null;
  const reference = match[1].replace(/\s+/g, " ").trim();
  const body = cleaned.slice(0, match.index).replace(/\s+/g, " ").trim();
  if (!body) return null;
  return { reference, body, note: null };
}
