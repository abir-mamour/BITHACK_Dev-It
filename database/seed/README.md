# University data seed

Run these files in order in the Supabase SQL Editor on the existing schema. Each file has its own transaction and can be rerun. Faculty names, entity names and types within a faculty, room names within an entity, calendar periods, and event slugs identify records across runs.

1. [University structure](university_01_structure.sql) loads eight sample faculties with one department, one lab, and one faculty-level organizing entity each. It also ensures the rectorat exists.
2. [Profile mappings](university_02_profiles.sql) requires you to replace the six `NULL::text` email values with distinct existing `@demo.dz` logins. Use emails that already have both an Auth user and a profile. A missing profile or incompatible existing role aborts the transaction. The rectorat role has a populated entity and affiliation, with no faculty because its remit is university-wide.
3. [Rooms and calendar](university_03_rooms_calendar.sql) adds 24 rooms with capacities and five sample calendar periods in 2027. Calendar entries apply campus-wide and are fictional.
4. [Completed events](university_04_completed_events.sql) adds seven one-day, in-person national conferences under the technology faculty’s electrical engineering department. It expects one existing internal demo organizer in that department after step 2. The room lookup and the existing venue trigger check the historical bookings. Each event has eight budget lines in DA and a total derived from those lines.

For a budget test, use the mapped organizer and create a one-day, in-person national conference draft for 120 attendees. Enter a comparable item named `Restauration` at 100,000 DA. The seven seed records give a median of 76,500 DA and a saving of 23,500 DA for that item. Create any public catalogue events through the website.

## Schema inventory

The inventory reflects the repository’s ordered migrations. A `?` indicates a nullable column. Fields without a stated default have no default. Primary keys are unique and required.

| Table | Columns, types, defaults | Keys, checks, and insert triggers |
| --- | --- | --- |
| `faculties` | `id uuid = gen_random_uuid()`, `name text` | PK `id`, unique `name`. No checks or insert triggers. |
| `organizing_entities` | `id uuid = gen_random_uuid()`, `name text`, `type text`, `faculty_id uuid?` | PK `id`. `faculty_id → faculties.id`. Types are `department`, `laboratory`, `faculty`, and `rectorat`. Faculty required except for rectorat. No secondary unique index or insert trigger. |
| `profiles` | `id uuid`, `full_name text`, `email text`, `affiliation text?`, `global_role text = participant`, `is_external boolean? = false`, `created_at timestamptz? = now()`, `faculty_id uuid?`, `entity_id uuid?` | PK `id` references `auth.users.id` with cascade delete. Unique `email`. Faculty and entity reference their respective tables. Roles are `organizer`, `department`, `lab_director`, `dean`, `rectorat`, `ats`, and `participant`. After insert, `trg_link_member` and `attach_external_event_roles` link committee and external event roles. The script updates existing profiles. |
| `event_rooms` | `id uuid = gen_random_uuid()`, `entity_id uuid`, `name text`, `capacity integer?` | PK `id`. `entity_id → organizing_entities.id` with cascade delete. Unique expression index on `(entity_id, lower(trim(name)))`. Trimmed name length 1–200 and capacity positive when supplied. No insert trigger. |
| `academic_calendar_periods` | `id bigint GENERATED ALWAYS AS IDENTITY`, `label text`, `kind text`, `starts_on date`, `ends_on date` | PK `id`. Unique `(label, kind, starts_on, ends_on)`. Kind is `holiday`, `vacation`, or `exam`. End must be on or after start. No insert trigger. |
| `events` | `id uuid = gen_random_uuid()`, `type text`, `title text`, `organizer_id uuid`, `entity text?`, `start_date date`, `end_date date`, `location text`, `objectives text?`, `budget_forecast numeric?`, `budget_code text?`, `status text = draft`, `call_deadline date?`, `review_deadline date?`, `reviewers_per_submission integer = 2`, `slug text?`, `created_at timestamptz? = now()`, `updated_at timestamptz? = now()`, `program text?`, `scope text`, `format text = in_person`, `organizing_entity_id uuid?`, `submitted_at timestamptz?`, `capacity integer?`, `author_registration_deadline date?`, `call_opens_on date?`, `budget_items jsonb?` | PK `id`. Unique `slug`. FKs from `type` to `event_types.code`, `scope` to `event_scope_rules.scope`, `organizer_id` to `profiles.id`, and `organizing_entity_id` to `organizing_entities.id`. The checks and trigger are detailed below. |

### Event rules

- Status values are `draft`, `pending_N1`, `pending_N4`, `pending_N2`, `pending_N3`, `published`, `rejected`, and `completed`. Formats are `in_person`, `hybrid`, and `online`.
- Reference scopes are `local`, `national`, and `international` with lead times of 30, 60, and 90 days. Local types are `study_day`, `seminar`, `workshop`, `doctoral_day`, and `round_table`. National types are `national_conference` and `national_colloquium`. International types are `international_conference` and `international_colloquium`. `thematic_school` supports national and international scopes.
- End date must be on or after start date. If present, the call opening date must be on or before the start and the call deadline. Capacity must be positive when present, forecast budget nonnegative when present, and reviewers per submission at least one. Budget items must be a JSON array when provided.
- `check_event_venue` runs before insert. For an in-person or hybrid event whose entity has a room inventory, the location must resolve to an inventory room. Once beyond draft or rejection, a booking cannot overlap another active booking for that room in the same entity. Event transition validation and logging run on update.
- Paper numbering and call-window triggers run on submission inserts. These scripts leave submissions, committee memberships, and reviews to the application workflow.
