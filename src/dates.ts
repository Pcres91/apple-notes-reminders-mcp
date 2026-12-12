import * as chrono from "chrono-node";

// Words that may surround a date without changing its meaning.
const FILLER = /\b(?:due|on|at|by|before|after|the|from)\b|[\s,.;:()-]/gi;

// chrono's default parser reads 11/03/2027 month-first. Rewrite numeric dates
// day-first, as used in the UK, into ISO. chrono.en.GB isn't used for this
// because it misreads other input: "December 25 9:00" loses its date.
function dayFirstToIso(input: string): string {
  return input.replace(/(?<![\d/.-])(\d{1,2})([/.-])(\d{1,2})\2(\d{4}|\d{2})(?![\d/.-])/g, (_m, d, _sep, m, y) => {
    const year = y.length === 2 ? `20${y}` : y;
    return `${year}-${m.padStart(2, "0")}-${d.padStart(2, "0")}`;
  });
}

/**
 * Parses an English or ISO date in local time; returns null if it can't be
 * understood in full. chrono matches fragments, so "11 maart 2027 9:00" would
 * otherwise come back as today at 9:00. Anything left over is a failure.
 *
 * Don't use `chrono.nl` here: that is the Dutch locale, not "natural language".
 */
export function parseNaturalDate(
  input: string,
  options: { ref?: Date; forward?: boolean } = {}
): Date | null {
  const text = dayFirstToIso(input.trim());
  const results = chrono.parse(text, options.ref ?? new Date(), { forwardDate: options.forward ?? false });
  if (results.length !== 1) return null;
  const { index, text: matched, start, end } = results[0];
  if (end) return null; // a range, not a single moment
  const leftover = text.slice(0, index) + " " + text.slice(index + matched.length);
  if (leftover.replace(FILLER, "") !== "") return null;
  return start.date();
}

/** Like parseNaturalDate, but throws a message the caller can act on. */
export function requireDate(input: string, field: string, options: { ref?: Date; forward?: boolean } = {}): Date {
  const d = parseNaturalDate(input, options);
  if (!d) {
    throw new Error(
      `Could not understand ${field} "${input}". Use a format like 2027-03-11T09:00:00, "11 March 2027 9:00" or "tomorrow at 10am".`
    );
  }
  return d;
}

/** Unambiguous local date and time, e.g. "Thu 11 Mar 2027, 09:00". */
export function formatDate(d: Date): string {
  const day = d.toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", year: "numeric" });
  const time = d.toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" });
  return `${day.replace(",", "")}, ${time}`;
}
