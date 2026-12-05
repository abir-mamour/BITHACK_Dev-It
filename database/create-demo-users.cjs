require('dotenv').config();
const { createClient } = require('@supabase/supabase-js');
const { PDFDocument } = require('pdf-lib');
const { randomBytes } = require('node:crypto');

const roles = ['organizer', 'lab-organizer', 'department', 'lab-director', 'dean',
    'rectorat', 'ats', 'president', 'reviewer', 'reviewer-2', 'author', 'participant', 'visitor'];

async function main() {
    const url = process.env.SUPABASE_URL;
    const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
    if (!url || !key) throw new Error('Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY for the demo project.');
    const password = 'Demo-' + randomBytes(18).toString('base64url') + '7!';
    const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
    const emails = roles.map(role => `demo-${role}@example.com`);
    const users = new Map();
    for (let page = 1; ; page++) {
        const { data, error } = await db.auth.admin.listUsers({ page, perPage: 100 });
        if (error) throw error;
        for (const user of data.users) {
            if (emails.includes(user.email)) users.set(user.email, user);
        }
        if (data.users.length < 100) break;
    }
    console.log('Password for newly created accounts only:', password);
    for (const [index, email] of emails.entries()) {
        if (users.has(email)) {
            if (users.get(email).app_metadata?.bithack_demo !== true) {
                throw new Error(`Existing account ${email} lacks the demo marker.`);
            }
            continue;
        }
        const { data, error } = await db.auth.admin.createUser({
            email, password, email_confirm: true,
            user_metadata: { full_name: `Demo ${roles[index]}` },
            app_metadata: { bithack_demo: true }
        });
        if (error) throw error;
        users.set(email, data.user);
        console.log('Created', email);
    }
    const bucket = await db.storage.getBucket('submissions');
    if (bucket.error) {
        const created = await db.storage.createBucket('submissions', {
            public: false, allowedMimeTypes: ['application/pdf'], fileSizeLimit: 10485760
        });
        if (created.error) throw created.error;
    } else if (bucket.data.public) {
        throw new Error('Set the submissions bucket to private before running this script.');
    }
    const pdf = await PDFDocument.create();
    pdf.addPage().drawText('Anonymous demo submission', { x: 72, y: 700, size: 18 });
    const contents = await pdf.save();
    const authorId = users.get('demo-author@example.com').id;
    const { error } = await db.storage.from('submissions').upload(
        `${authorId}/demo-paper.pdf`, contents, { contentType: 'application/pdf', upsert: true }
    );
    if (error) throw error;
    console.log('Demo PDF uploaded. Run database/seed_demo.sql in the SQL Editor.');
}

main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
});
