# Test accounts

These logins belong to the optional full demo fixture in [seed_demo.sql](seed_demo.sql). They are available after that fixture creates the accounts. The four university seed scripts in [seed/](seed/README.md) use existing `@demo.dz` profiles and leave their login credentials in place.

## Password

If you created the accounts with the SQL seed, use the value you entered for `demo_password`. If you used the account creation script, use the password it printed when it created the accounts. Existing accounts retain their passwords on reruns. If you no longer have the password, reset it in Supabase Auth for the demo account you want to use.

| Email | Role in the demo | Password | What to test |
| --- | --- | --- | --- |
| `demo-organizer@example.com` | Department organizer | Demo password above | Event draft, room suggestions, budget optimizer |
| `demo-lab-organizer@example.com` | Laboratory organizer | Demo password above | Submit an event through the laboratory approval circuit |
| `demo-department@example.com` | Department head | Demo password above | Review a departmental event dossier |
| `demo-lab-director@example.com` | Laboratory director | Demo password above | Review a laboratory event dossier |
| `demo-dean@example.com` | Dean | Demo password above | Review a faculty dossier and open notifications |
| `demo-rectorat@example.com` | Rectorat staff | Demo password above | Review the rectorat dossier |
| `demo-ats@example.com` | Attendance staff | Demo password above | Check in attendees for the demo check-in event on the seed date |
| `demo-president@example.com` | Scientific committee president | Demo password above | Manage paper review assignments for the demo conference |
| `demo-reviewer@example.com` | Scientific reviewer | Demo password above | Open an accepted assignment and enter scores |
| `demo-reviewer-2@example.com` | Scientific reviewer | Demo password above | Accept or decline a pending assignment |
| `demo-author@example.com` | Paper author | Demo password above | Open the submitted paper and check its status |
| `demo-participant@example.com` | Registered participant | 22222222 | Open registrations, simulate payment, and download a QR badge |
| `demo-visitor@example.com` | Visitor with a participant login | Demo password above | Browse events and check the empty participant dashboard |

Use the [participant dashboard](http://localhost:3000/participation/participant.html) with the registered participant to find **Badge QR** on a confirmed registration. Sign out before switching accounts.
