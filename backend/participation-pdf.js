const QRCode = require('qrcode');
const createPdf = require('./pdf');

const titles = {
    receipt: 'Reçu de paiement',
    badge: 'Badge participant',
    attestation: 'Attestation de participation'
};

const categories = {
    presenter: 'Communicant', listener: 'Auditeur', student: 'Étudiant',
    invited: 'Invité', volunteer: 'Bénévole'
};
const modes = { in_person: 'Présentiel', online: 'En ligne', hybrid: 'Hybride' };
const date = new Intl.DateTimeFormat('fr-FR', { dateStyle: 'long', timeZone: 'Africa/Algiers' });
const timestamp = new Intl.DateTimeFormat('fr-FR', {
    dateStyle: 'short', timeStyle: 'short', timeZone: 'Africa/Algiers'
});
const amount = new Intl.NumberFormat('fr-DZ', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

async function createParticipationPdf(data, origin) {
    const verificationUrl = new URL('/participation/verify.html', origin);
    verificationUrl.searchParams.set('code', data.verification_code);
    const codes = [{ value: verificationUrl.href, label: 'Vérification du document' }];
    if (data.type === 'badge' && data.registration_code) {
        codes.push({ value: data.registration_code, label: 'Contrôle de présence' });
    }
    const qrImages = await Promise.all(codes.map(code => QRCode.toDataURL(code.value)));

    const pdf = createPdf();
    pdf.setFillColor('#12345a');
    pdf.rect(0, 0, 210, 39, 'F');
    pdf.setTextColor('#ffffff');
    pdf.setFontSize(11);
    pdf.text('Université Badji Mokhtar – Annaba', 105, 14, { align: 'center' });
    pdf.setFontSize(19);
    pdf.text(titles[data.type], 105, 28, { align: 'center' });

    pdf.setTextColor('#12345a');
    pdf.setFontSize(16);
    const eventTitle = pdf.splitTextToSize(data.event_title, 174);
    pdf.text(eventTitle, 18, 53);
    let y = 57 + eventTitle.length * 7;

    const eventDates = [data.start_date, data.end_date].filter(Boolean);
    const dates = [...new Set(eventDates)].map(value => date.format(new Date(value))).join(' – ');
    const fields = [
        ['Titulaire', data.full_name],
        ['Établissement / Organisme', data.affiliation],
        ['Dates', dates],
        ['Lieu', data.location],
        ['Catégorie', categories[data.category] || data.category],
        ['Mode de participation', modes[data.participation_mode] || data.participation_mode]
    ];
    if (data.type === 'receipt') {
        fields.push(
            ['Montant', `${amount.format(data.amount)} DA`],
            ['Référence de transaction', data.transaction_ref],
            ['Nature du paiement', 'Simulation CIB – aucun débit bancaire réel']
        );
    } else if (data.type === 'attestation') {
        fields.push(['Participation', 'Présence confirmée par la plateforme']);
    }
    fields.push(
        ['Date de délivrance', data.issued_at && timestamp.format(new Date(data.issued_at))],
        ['Code de vérification', data.verification_code]
    );
    if (codes.length === 2) {
        fields.push(['Code personnel de contrôle de présence', data.registration_code]);
    }

    for (const [label, value] of fields) {
        if (value == null || value === '') continue;
        pdf.setFontSize(11);
        const lines = pdf.splitTextToSize(String(value), 174);
        if (y + 9 + lines.length * 5 > 274) {
            pdf.addPage();
            y = 20;
        }
        pdf.setFontSize(9);
        pdf.setTextColor('#50677b');
        pdf.text(label, 18, y);
        pdf.setFontSize(11);
        pdf.setTextColor('#12345a');
        pdf.text(lines, 18, y + 5);
        y += 9 + lines.length * 5;
    }

    if (y + 51 > 274) {
        pdf.addPage();
        y = 20;
    }
    qrImages.forEach((image, index) => {
        const x = 24 + index * 94;
        pdf.addImage(image, 'PNG', x, y, 37, 37);
        pdf.setFontSize(10);
        pdf.text(codes[index].label, x + 18.5, y + 43, { align: 'center' });
    });
    return Buffer.from(pdf.output('arraybuffer'));
}

module.exports = createParticipationPdf;
