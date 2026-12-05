# R6 demo database

Use a dedicated Supabase demo project. The fixture creates public demo events, fictional accounts, and simulated payment records.

1. Run [check_migrations.sql](check_migrations.sql) in the Supabase SQL Editor. On a fresh project, apply the 42 files in the order listed in the [README](../README.md). On an existing project, use the checker to identify missing migrations before applying them. Step 17 checks for initial reference data.
2. In the repository root, run `npm.cmd ci` if dependencies are missing. Configure your local `.env` with the demo project's `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY`. Keep the service key in the local server environment. Set `PUBLIC_ORIGIN=http://localhost:3000` for testing on this computer.
3. Paste [seed_demo.sql](seed_demo.sql) into the project's SQL Editor. Set `demo_password` near the top to a private demo password and run the whole query. It creates 13 confirmed Auth accounts and loads the fixture. Existing marked demo accounts keep their passwords. A second run skips the fixture if it already exists.
4. For the reviewer PDF test, create a private Storage bucket named `submissions` if needed. Upload a sample PDF there as `demo-paper.pdf` under the author UUID folder shown in the query's `sample_pdf_path` result. Alternatively, `node database/create-demo-users.cjs` creates the private bucket when needed and uploads a sample PDF.
5. Restart the server with `npm.cmd start`, then run `npm.cmd test` in a second terminal.

## Accounts and checks

Use `@example.com` after each username below. Sign out between roles or use separate browser profiles.

| Username | Workflow |
| --- | --- |
| `demo-organizer` | Open the draft, test suggested dates and rooms, and review the conference programme |
| `demo-lab-organizer` | Create a new dossier and submit it through the laboratory circuit |
| `demo-department` | Review the department dossier |
| `demo-lab-director` | Review the laboratory dossier |
| `demo-dean` | Open the notification bell and review the faculty dossier |
| `demo-rectorat` | Review the rectorat dossier |
| `demo-ats` | Check in the participant for **Accueil et QR R6 Demo** on the day the seed runs |
| `demo-president` | Open the scientific committee and check the review assignments |
| `demo-reviewer` | Open the accepted assignment, review the demo PDF, and submit scores |
| `demo-reviewer-2` | Accept or decline the pending review assignment |
| `demo-author` | View the example submission and submit another paper while the call is open |
| `demo-participant` | Simulate payment for the conference registration, download a confirmed badge, and verify the historical attestation |
| `demo-visitor` | Browse public events and check that another user's dashboard records are inaccessible |

For the budget optimizer, use the organizer's national, in-person, one-day draft with 120 participants. Enter an audiovisual item named `Audiovisuel` at 50,000 DZD and mark it comparable. Three historical events supply a 30,000 DZD benchmark. For room suggestions, try 120 people and check that the 60-seat room is excluded.

- [Public catalogue](http://localhost:3000/submissions/index.html)
- [Valid badge verification](http://localhost:3000/participation/verify.html?code=R6-DEMO-BADGE-CHECKIN)
- [Valid attestation verification](http://localhost:3000/participation/verify.html?code=R6-DEMO-ATTESTATION)
- [Invalid-code check](http://localhost:3000/participation/verify.html?code=DEMO-NONEXISTENT)

For a phone scan, set `PUBLIC_ORIGIN` to a site address reachable from the phone before generating the PDF. For the dean reminder test, open the dean's notifications before validating the dossier. In a dedicated demo project, run `SELECT public.process_dean_validation_reminders();` in the SQL Editor to process the already overdue fixture. Automatic delivery requires the scheduled job, and email delivery requires SMTP and reachable recipient addresses. The included accounts use example addresses.

Real payment-provider callbacks, real university schedules, and email delivery require separate configuration and data. The calendar and room inventory here are fictional.
