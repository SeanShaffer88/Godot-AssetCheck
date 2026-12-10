// Dependency-free HTML report check. Run: node tests/check_html.js <report.html>
// It runs the report script with a small fake page. It then checks
// that the headline and the summary were filled in.
"use strict";
const fs = require("fs");
const vm = require("vm");
const file = process.argv[2];
if (!file) { console.error("usage: node tests/check_html.js <report.html>"); process.exit(2); }
const html = fs.readFileSync(file, "utf8");
if (html.includes("JSON.parse(__AC_DATA__)")) { console.error("FAIL: startup still parses the data object as text"); process.exit(1); }
if (!html.includes("const DATA =")) { console.error("FAIL: no DATA assignment"); process.exit(1); }
const start = html.lastIndexOf("<script>");
const end = html.lastIndexOf("</script>");
if (start < 0 || end < 0) { console.error("FAIL: no script block"); process.exit(1); }
const script = html.slice(start + "<script>".length, end);
function makeEl() {
  return { textContent: "", innerHTML: "", className: "", value: "", checked: false,
    children: [], appendChild(c) { this.children.push(c); } };
}
const els = {};
const documentStub = {
  getElementById(id) { if (!els[id]) els[id] = makeEl(); return els[id]; },
  createElement() { return makeEl(); },
};
try {
  vm.runInNewContext(script, { document: documentStub, console });
} catch (e) {
  console.error("FAIL: report script raised: " + e.message);
  process.exit(1);
}
const headline = (els["headline"] || {}).textContent || "";
if (!/CLEAN|PROBLEMS|INCOMPLETE/.test(headline)) { console.error("FAIL: headline not rendered: " + headline); process.exit(1); }
const summary = (els["summary"] || {}).innerHTML || "";
if (!summary.includes("files")) { console.error("FAIL: summary not rendered"); process.exit(1); }
const list = els["list"] || { children: [] };
console.log("HTML CHECK PASSED: headline=" + headline + " list_items=" + list.children.length);
