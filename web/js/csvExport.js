/**
 * CSV export for the cockpit tables.
 *
 * Every cell is quoted, and a cell that starts with a formula lead-in (`=`, `+`, `-`, `@`, tab or
 * carriage return) gets a leading apostrophe: item and vendor names come from an untrusted
 * SavedVariables file, and Excel/LibreOffice/Sheets would otherwise evaluate `=cmd|'/c calc'!A0` or
 * `=HYPERLINK(...)` on open. The byte-order mark in front keeps German umlauts intact in Excel.
 */

export const UTF8_BOM = '\uFEFF';

const FORMULA_LEAD = /^[=+\-@\t\r]/;

/**
 * Formats one value as a quoted CSV cell, defusing spreadsheet formulas.
 * @param {unknown} value
 * @returns {string}
 */
export function escapeCsvCell(value) {
  let str = value === null || value === undefined ? '' : String(value);
  if (FORMULA_LEAD.test(str)) str = `'${str}`;
  return `"${str.replace(/"/g, '""')}"`;
}

/**
 * Builds a complete CSV document (CRLF line endings, UTF-8 BOM first).
 * @param {Array<string>} headers
 * @param {Array<Array<unknown>>} rows
 * @returns {string}
 */
export function buildCsvText(headers, rows) {
  const lines = [headers.map(escapeCsvCell).join(',')];
  for (const row of rows) lines.push(row.map(escapeCsvCell).join(','));
  return `${UTF8_BOM}${lines.join('\r\n')}`;
}
