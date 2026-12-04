require('dotenv').config();

const { createClient } = require('@supabase/supabase-js');

const url = process.env.SUPABASE_URL;
const key = process.env.SUPABASE_ANON_KEY;


// =====================================================
// ENVIRONMENT CONFIGURATION
// =====================================================

if (!url || !key) {
    throw new Error(
        'SUPABASE_URL or SUPABASE_ANON_KEY is missing.'
    );
}


// =====================================================
// PUBLIC SUPABASE CLIENT
// =====================================================

const supabase = createClient(url, key, {
    auth: {
        persistSession: false,
        autoRefreshToken: false
    }
});


// =====================================================
// REQUEST-SPECIFIC SUPABASE CLIENT
// =====================================================

function createUserClient(token) {

    // Public requests do not require a user token.

    if (!token) {
        return supabase;
    }

    // Authenticated requests use the user's access token.

    return createClient(url, key, {
        global: {
            headers: {
                Authorization: `Bearer ${token}`
            }
        },
        auth: {
            persistSession: false,
            autoRefreshToken: false
        }
    });

}


// =====================================================
// EXPORTS
// =====================================================

module.exports = supabase;
module.exports.createUserClient = createUserClient;