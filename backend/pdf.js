const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { jsPDF } = require('jspdf');

const fontName = 'Amiri-Regular.ttf';
const font = readFileSync(join(__dirname, 'fonts', fontName), 'base64');

function createPdf(options) {
    const pdf = new jsPDF({ putOnlyUsedFonts: true, ...options });
    pdf.addFileToVFS(fontName, font);
    pdf.addFont(fontName, 'Amiri', 'normal');
    pdf.setFont('Amiri');
    return pdf;
}

module.exports = createPdf;
