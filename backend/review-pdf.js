const { PDFDocument, PDFName } = require('pdf-lib');

async function copyReviewPages(file) {
    const source = await PDFDocument.load(file, { updateMetadata: false });
    const review = await PDFDocument.create({ updateMetadata: false });
    for (const page of source.getPages()) {
        for (const field of ['Annots', 'AA', 'Metadata', 'PieceInfo', 'Thumb', 'StructParents', 'B']) {
            page.node.delete(PDFName.of(field));
        }
    }
    const pages = await review.copyPages(source, source.getPageIndices());
    for (const page of pages) review.addPage(page);
    return review.save({ addDefaultPage: false, updateFieldAppearances: false });
}

module.exports = copyReviewPages;
