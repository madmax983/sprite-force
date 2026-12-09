#!/usr/bin/env node
// Reads `sf apex run test --result-format json` output. Fails if org-wide coverage is below the minimum.
const fs = require('fs');
const [file, minArg] = process.argv.slice(2);
const min = Number(minArg || 90);
const data = JSON.parse(fs.readFileSync(file, 'utf8'));
const summary = (data.result || data).summary || {};
const failing = Number(summary.failing || 0);
const coverage = parseFloat(String(summary.orgWideCoverage || summary.testRunCoverage || '0').replace('%', ''));
console.log(`Tests: ${summary.testsRan} ran, ${failing} failed. Coverage: ${coverage}% (minimum ${min}%).`);
if (failing > 0) {
    console.error('Some tests failed.');
    process.exit(1);
}
if (!(coverage >= min)) {
    console.error('Coverage is below the minimum.');
    process.exit(1);
}
