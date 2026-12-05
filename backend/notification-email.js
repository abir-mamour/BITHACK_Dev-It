const { createClient } = require('@supabase/supabase-js');
const nodemailer = require('nodemailer');

function startNotificationEmailWorker() {
    const { SMTP_HOST: host, SMTP_FROM: from, SUPABASE_SERVICE_ROLE_KEY: serviceKey } = process.env;
    if (!host || !from || !serviceKey) return;

    const port = Number(process.env.SMTP_PORT || 1025);
    const site = new URL(process.env.PUBLIC_ORIGIN || `http://localhost:${process.env.PORT || 3000}`);
    const transporter = nodemailer.createTransport({
        host, port,
        secure: port === 465,
        auth: process.env.SMTP_USER ? { user: process.env.SMTP_USER, pass: process.env.SMTP_PASSWORD } : undefined,
        connectionTimeout: 10000,
        greetingTimeout: 10000,
        socketTimeout: 20000
    });
    const db = createClient(process.env.SUPABASE_URL, serviceKey, {
        auth: { persistSession: false, autoRefreshToken: false }
    });
    let busy = false;

    async function deliver() {
        if (busy) return;
        busy = true;
        try {
            const { data, error } = await db.rpc('claim_notification_emails');
            if (error) throw error;
            await Promise.all(data.map(async message => {
                let sent = false;
                try {
                    const target = new URL(message.target_path || '/shared/notifications.html', site);
                    const link = target.origin === site.origin ? target.href : site.href;
                    await transporter.sendMail({
                        from,
                        to: message.email,
                        subject: message.title,
                        text: `${message.message}\n\n${link}`,
                        messageId: `<${message.id}@${site.hostname}>`
                    });
                    sent = true;
                } catch (error) {
                    console.error('Notification SMTP:', error.code || error.name);
                }
                const { error: finishError } = await db.rpc('finish_notification_email', {
                    p_id: message.id,
                    p_lease: message.lease,
                    p_sent: sent
                });
                if (finishError) throw finishError;
            }));
        } catch (error) {
            console.error('Notification email queue:', error.code || error.name);
        } finally {
            busy = false;
        }
    }

    setInterval(deliver, 30000).unref();
    deliver();
}

module.exports = startNotificationEmailWorker;
