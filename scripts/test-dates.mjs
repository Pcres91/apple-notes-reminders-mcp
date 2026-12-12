#!/usr/bin/env node
// Deterministic unit tests for src/dates.ts. Run after `npm run build`: node scripts/test-dates.mjs
process.env.TZ = "Europe/London";
const { parseNaturalDate, requireDate, formatDate } = await import("../dist/dates.js");

const ref = new Date(2026, 11, 12, 15, 40); // Sat 12 Dec 2026, 15:40
let passed = 0, failed = 0;
function test(name, actual, expected) {
  if (actual === expected) { console.log(`  PASS  ${name}`); passed++; }
  else { console.log(`  FAIL  ${name}\n    expected: ${expected}\n    actual:   ${actual}`); failed++; }
}
const due = (s) => { const d = parseNaturalDate(s, { ref, forward: true }); return d ? formatDate(d) : null; };

console.log("\n=== Due dates ===");
for (const [input, expected] of [
  ["March 11, 2027 9:00", "Thu 11 Mar 2027, 09:00"],
  ["11 March 2027 at 9:00", "Thu 11 Mar 2027, 09:00"],
  ["11 March 2027 9am", "Thu 11 Mar 2027, 09:00"],
  ["at 9am on 11 March 2027", "Thu 11 Mar 2027, 09:00"],
  ["Thursday 11 March 2027 at 9:00 AM", "Thu 11 Mar 2027, 09:00"],
  ["December 25 9:00", "Fri 25 Dec 2026, 09:00"],
  ["tomorrow at 10am", "Sun 13 Dec 2026, 10:00"],
  ["next Friday", "Fri 18 Dec 2026, 12:00"],
  ["Friday", "Fri 18 Dec 2026, 12:00"],
  ["on Friday at 5pm", "Fri 18 Dec 2026, 17:00"],
  ["in 2 weeks", "Sat 26 Dec 2026, 15:40"],
  ["2027-03-11T09:00:00", "Thu 11 Mar 2027, 09:00"],
  ["2027-03-11 09:00", "Thu 11 Mar 2027, 09:00"],
  ["2027-03-11T09:00:00.000Z", "Thu 11 Mar 2027, 09:00"],
  ["2027-07-11T09:00:00", "Sun 11 Jul 2027, 09:00"],
  ["2027-07-11T09:00:00Z", "Sun 11 Jul 2027, 10:00"],
  ["11/03/2027 09:00", "Thu 11 Mar 2027, 09:00"],
  ["25/12/2026 9am", "Fri 25 Dec 2026, 09:00"],
  ["11.03.2027 09:00", "Thu 11 Mar 2027, 09:00"],
  ["11-03-27 09:00", "Thu 11 Mar 2027, 09:00"],
]) test(input, due(input), expected);

console.log("\n=== Rejected rather than half-read ===");
for (const input of ["11 maart 2027 9:00", "morgen 9:00", "the 3rd of Blah 9:00", "31 February 2027", "31/02/2027 9:00", "soon", ""])
  test(JSON.stringify(input), due(input), null);
let message = "";
try { requireDate("soon", "due_date"); } catch (e) { message = e.message; }
test("requireDate names the field and input", message.startsWith('Could not understand due_date "soon"'), true);

console.log("\n=== Filters don't roll weekdays forward ===");
test("Friday", formatDate(parseNaturalDate("Friday", { ref })), "Fri 11 Dec 2026, 12:00");

console.log(`\n${"─".repeat(50)}`);
console.log(`Result: ${passed} passed, ${failed} failed`);
if (failed > 0) process.exit(1);
