const assert = require('node:assert/strict');
const { once } = require('node:events');
const { createServer } = require('node:http');
const { test } = require('node:test');
const { PDFDocument, PDFName, PDFDict } = require('pdf-lib');
const copyReviewPages = require('../backend/review-pdf');

test('review copy keeps the pages and removes source document metadata', async () => {
    const source = await PDFDocument.create();
    source.setAuthor('Original author');
    source.setTitle('Confidential metadata');
    source.addPage().drawText('Scientific content');
    const input = await source.save();
    const output = await copyReviewPages(input);
    const review = await PDFDocument.load(output, { updateMetadata: false });
    assert.equal(review.getPageCount(), 1);
    assert.equal(review.getAuthor(), undefined);
    assert.equal(review.getTitle(), undefined);
    assert.equal(review.getPages()[0].getWidth(), source.getPages()[0].getWidth());
});

test('public program editions serve PDF and private routes require authentication', async t => {
    const eventId = '20000000-0000-0000-0000-000000000001';
    const assignment = '30000000-0000-0000-0000-000000000001';
    const reviewer = '40000000-0000-0000-0000-000000000001';
    const paper = await PDFDocument.create();
    paper.setAuthor('Confidential author');
    paper.addPage();
    const original = Buffer.from(await paper.save());

    const supabase = createServer((req, res) => {
        const path = new URL(req.url, 'http://localhost').pathname;
        if (path.startsWith('/storage/v1/object/')) {
            assert.match(req.url, /submissions\/private-author\/paper.pdf$/);
            res.setHeader('Content-Type', 'application/pdf');
            res.end(original);
            return;
        }
        res.setHeader('Content-Type', 'application/json');
        if (path === '/auth/v1/user') {
            res.end(JSON.stringify({ id: reviewer, email: 'reviewer@example.test' }));
            return;
        }
        if (path === '/rest/v1/profiles') {
            res.end(JSON.stringify([{ id: reviewer, global_role: 'participant' }]));
            return;
        }
        if (path === '/rest/v1/rpc/reviewer_document_path') {
            assert.equal(req.headers.authorization, 'Bearer server-test-key');
            res.end(JSON.stringify('private-author/paper.pdf'));
            return;
        }
        if (path === '/rest/v1/rpc/generate_participation_document') {
            assert.equal(req.headers.authorization, 'Bearer reviewer-test-token');
            res.end(JSON.stringify({
                type: 'badge', full_name: 'Participant Démo', event_title: 'Manifestation',
                registration_code: '10000000-0000-4000-8000-000000000001',
                verification_code: 'DEMO-BADGE', category: 'listener', participation_mode: 'in_person',
                start_date: '2030-05-01', end_date: '2030-05-02', issued_at: '2030-04-20T09:00:00Z'
            }));
            return;
        }
        assert.equal(req.url, '/rest/v1/rpc/get_event_program');
        res.end(JSON.stringify({
            title: 'Manifestation',
            sessions: [
                {
                    title: 'Session orale', starts_at: '2030-05-01T09:00:00Z', ends_at: '2030-05-01T10:00:00Z',
                    room: 'A', chair: 'Présidence', has_video: false,
                    communications: [
                        { title: 'Communication', authors: [{ name: 'Auteur' }], abstract: 'Résumé scientifique. ملخص البحث العلمي.' }
                    ]
                }
            ]
        }));
    }).listen(0, '127.0.0.1');
    await once(supabase, 'listening');
    t.after(() => supabase.close());

    process.env.SUPABASE_URL = `http://127.0.0.1:${supabase.address().port}`;
    process.env.SUPABASE_ANON_KEY = 'test-key';
    process.env.SUPABASE_SERVICE_ROLE_KEY = 'server-test-key';
    const app = require('../backend/server').listen(0, '127.0.0.1');
    await once(app, 'listening');
    t.after(() => app.close());

    const origin = `http://127.0.0.1:${app.address().port}`;
    const home = await fetch(origin + '/', { redirect: 'manual' });
    assert.equal(home.status, 302);
    assert.equal(home.headers.get('location'), '/submissions/');
    const badgeUrl = `${origin}/api/participation/registrations/${eventId}/documents/badge/pdf`;
    assert.equal((await fetch(badgeUrl, { method: 'POST' })).status, 401);
    const badgeResponse = await fetch(badgeUrl, {
        method: 'POST', headers: { Authorization: 'Bearer reviewer-test-token' }
    });
    assert.equal(badgeResponse.status, 200);
    assert.match(badgeResponse.headers.get('content-type'), /application\/pdf/);
    assert.match(badgeResponse.headers.get('content-disposition'), /badge-.*\.pdf/);
    assert.equal(badgeResponse.headers.get('cache-control'), 'no-store');
    const badge = await PDFDocument.load(await badgeResponse.arrayBuffer());
    assert.equal(badge.getPages().reduce((count, page) => {
        const images = page.node.Resources()?.lookupMaybe(PDFName.of('XObject'), PDFDict);
        return count + (images?.keys().length || 0);
    }, 0), 2);
    for (const edition of ['program', 'abstracts']) {
        const response = await fetch(`${origin}/api/program/${eventId}/documents/${edition}`);
        assert.equal(response.status, 200);
        assert.match(response.headers.get('content-type'), /application\/pdf/);
        const pdf = await PDFDocument.load(await response.arrayBuffer());
        assert.ok(pdf.getPageCount() > 0);
    }

    for (const pathname of [
        '/api/notifications', `/api/program/${eventId}/manage`,
        `/api/participation/events/${eventId}/participants/export?format=csv`,
        '/api/participation/certificates/eligible'
    ]) {
        const response = await fetch(origin + pathname);
        assert.equal(response.status, 401, pathname);
    }
    assert.equal((await fetch(origin + '/api/program/invalid')).status, 400);
    assert.equal((await fetch(origin + '/shared/signup.html')).status, 200);
    assert.equal((await fetch(origin + '/api/auth/signup', {
        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}'
    })).status, 400);

    const linkResponse = await fetch(`${origin}/api/evaluation/assignments/${assignment}/document-link`, {
        headers: { Authorization: 'Bearer reviewer-test-token' }
    });
    assert.equal(linkResponse.status, 200);
    const { url } = await linkResponse.json();
    assert.ok(!url.includes('private-author'));
    const access = await fetch(origin + url);
    assert.equal(access.status, 200);
    const reviewerPdf = await PDFDocument.load(await access.arrayBuffer(), { updateMetadata: false });
    assert.equal(reviewerPdf.getAuthor(), undefined);
    const modified = new URL(url, origin);
    modified.searchParams.set('reviewer', assignment);
    assert.equal((await fetch(modified)).status, 403);
});
