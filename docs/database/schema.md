# Database schema

PostgreSQL, 28 tables and 1 view (`public_listing_images`: approved, non-removed photos only). `PK` primary key, `FK` foreign key, `?` nullable. Trigger rules are in `migrations/0001_integrity_rules.sql` and `0004_security_rules.sql`.

## users
Accounts for traders and administrators.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| email | varchar(254) |  |
| password_hash | text |  |
| display_name | varchar(80) |  |
| bio | varchar(500)? |  |
| area | varchar(120)? |  |
| phone | varchar(20)? |  |
| photo_key | text? |  |
| account_type | account_type | default `'user'` |
| status | account_status | default `'active'` |
| email_verified_at | timestamptz? |  |
| failed_login_count | integer | default `0` |
| locked_until | timestamptz? |  |
| created_at | timestamptz | default `now()` |
| updated_at | timestamptz | default `now()` |

Constraints:
- `UNIQUE (id, account_type)`
- Unique index `(lower((email)::text))`

## sessions
Signed-in sessions.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| user_id | uuid | FK → users(id) |
| token_hash | text |  |
| expires_at | timestamptz |  |
| revoked_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |

Constraints:
- `UNIQUE (token_hash)`

## auth_tokens
Email verification and password reset.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| user_id | uuid | FK → users(id) |
| purpose | token_purpose |  |
| token_hash | text |  |
| expires_at | timestamptz |  |
| used_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |

Constraints:
- `UNIQUE (token_hash)`

## admin_roles
Customisable admin roles.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| name | varchar(60) |  |
| description | varchar(300)? |  |
| is_system | boolean | default `false` |
| is_active | boolean | default `true` |
| created_by | uuid? | FK → users(id) |
| created_at | timestamptz | default `now()` |
| updated_at | timestamptz | default `now()` |

Constraints:
- Unique index `(lower((name)::text))`
- Unique index `(is_system) WHERE is_system`

## permissions
Catalogue of admin permissions.

| Column | Type | Notes |
|---|---|---|
| key | varchar(60) | PK |
| description | varchar(200) |  |

## admin_role_permissions
Which permissions a role has.

| Column | Type | Notes |
|---|---|---|
| role_id | uuid | FK → admin_roles(id), PK |
| permission_key | varchar(60) | FK → permissions(key), PK |

Constraints:
- `PRIMARY KEY (role_id, permission_key)`

## admin_role_assignments
Which roles an admin has.

| Column | Type | Notes |
|---|---|---|
| user_id | uuid | PK |
| account_type | account_type | default `'admin'` |
| role_id | uuid | FK → admin_roles(id), PK |
| assigned_by | uuid? | FK → users(id) |
| created_at | timestamptz | default `now()` |

Constraints:
- `CHECK ((account_type = 'admin'::account_type))`
- `CHECK ((assigned_by IS DISTINCT FROM user_id))`
- `FOREIGN KEY (user_id, account_type) REFERENCES users(id, account_type)`
- `PRIMARY KEY (user_id, role_id)`

## categories
Listing categories.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| name | varchar(80) |  |
| is_active | boolean | default `true` |
| created_at | timestamptz | default `now()` |

Constraints:
- Unique index `(lower((name)::text))`

## listings
Items offered for exchange.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| owner_id | uuid | FK → users(id) |
| category_id | uuid | FK → categories(id) |
| title | varchar(120) |  |
| description | text |  |
| condition | item_condition |  |
| location_area | varchar(120)? |  |
| status | listing_status | default `'draft'` |
| subscription_id | uuid? |  |
| published_at | timestamptz? |  |
| removed_by | uuid? | FK → users(id) |
| removal_reason | varchar(300)? |  |
| created_at | timestamptz | default `now()` |
| updated_at | timestamptz | default `now()` |

Constraints:
- `CHECK (((status <> 'draft'::listing_status) OR (published_at IS NULL)))`
- `CHECK (((status <> ALL (ARRAY['available'::listing_status, 'pending'::listing_status, 'exchanged'::listing_status])) OR ((published_at IS NOT NULL) AND (subscription_id IS NOT NULL))))`
- `CHECK (((status <> 'removed'::listing_status) OR (removed_by IS NOT NULL)))`
- `CHECK ((((title)::text ~ '\S'::text) AND (description ~ '\S'::text)))`
- `FOREIGN KEY (subscription_id, owner_id) REFERENCES subscriptions(id, user_id)`
- `UNIQUE (id, owner_id)`

## exchange_preferences
What the owner wants in return, by priority.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| listing_id | uuid | FK → listings(id) |
| category_id | uuid? | FK → categories(id) |
| item_type | varchar(80)? |  |
| priority | integer |  |

Constraints:
- `CHECK (((item_type IS NULL) OR (length(TRIM(BOTH FROM item_type)) > 0)))`
- `CHECK (((category_id IS NULL) <> (item_type IS NULL)))`
- `CHECK ((priority >= 1))`
- `UNIQUE (listing_id, priority)`
- Unique index `(listing_id, category_id) WHERE (category_id IS NOT NULL)`
- Unique index `(listing_id, lower((item_type)::text)) WHERE (item_type IS NOT NULL)`

## listing_images
Listing photos and their moderation state.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| listing_id | uuid | FK → listings(id) |
| storage_key | text |  |
| mime_type | varchar(40) |  |
| size_bytes | integer |  |
| sha256 | character(64) |  |
| display_order | integer | default `0` |
| moderation_status | image_moderation_status | default `'pending'` |
| removed_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |
| view | photo_view | default `'other'` |

Constraints:
- `CHECK (((mime_type)::text = ANY ((ARRAY['image/jpeg'::character varying, 'image/png'::character varying, 'image/webp'::character varying])::text[])))`
- `CHECK ((size_bytes > 0))`
- `UNIQUE (storage_key)`

## image_checks
Every AI check attempt.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| image_id | uuid | FK → listing_images(id) |
| check_type | image_check_type |  |
| status | image_check_status | default `'queued'` |
| verdict | image_verdict? |  |
| confidence | numeric(5,4)? |  |
| provider | varchar(60) |  |
| model_version | varchar(60)? |  |
| details | jsonb? |  |
| error_message | text? |  |
| created_at | timestamptz | default `now()` |
| completed_at | timestamptz? |  |

Constraints:
- `CHECK (((confidence IS NULL) OR ((confidence >= (0)::numeric) AND (confidence <= (1)::numeric))))`
- `CHECK (((status = 'succeeded'::image_check_status) = (verdict IS NOT NULL)))`

## image_reviews
Human decisions on photos.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| image_id | uuid | FK → listing_images(id) |
| reviewer_id | uuid | FK → users(id) |
| decision | review_decision |  |
| reason | varchar(300) |  |
| created_at | timestamptz | default `now()` |

## exchange_offers
A whole negotiation between two users.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| initiator_id | uuid | FK → users(id) |
| counterpart_id | uuid | FK → users(id) |
| target_listing_id | uuid |  |
| status | offer_status | default `'awaiting_response'` |
| latest_revision_number | integer | default `1` |
| expires_at | timestamptz? |  |
| closed_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |
| updated_at | timestamptz | default `now()` |

Constraints:
- `CHECK ((initiator_id <> counterpart_id))`
- `FOREIGN KEY (id, latest_revision_number) REFERENCES offer_revisions(offer_id, revision_number) DEFERRABLE INITIALLY DEFERRED`
- `FOREIGN KEY (target_listing_id, counterpart_id) REFERENCES listings(id, owner_id)`
- Unique index `(initiator_id, counterpart_id, target_listing_id) WHERE (status = 'awaiting_response'::offer_status)`

## offer_revisions
One complete proposal or counter-offer.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| offer_id | uuid | FK → exchange_offers(id) |
| revision_number | integer |  |
| created_by | uuid | FK → users(id) |
| message | varchar(1000)? |  |
| status | revision_status | default `'awaiting_response'` |
| created_at | timestamptz | default `now()` |

Constraints:
- `CHECK ((revision_number >= 1))`
- `UNIQUE (id, offer_id)`
- `UNIQUE (offer_id, revision_number)`
- Unique index `(offer_id) WHERE (status = 'awaiting_response'::revision_status)`

## offer_items
Listings on each side of a revision.

| Column | Type | Notes |
|---|---|---|
| revision_id | uuid | FK → offer_revisions(id), PK |
| listing_id | uuid | PK |
| owner_id | uuid |  |
| side | offer_side |  |

Constraints:
- `FOREIGN KEY (listing_id, owner_id) REFERENCES listings(id, owner_id)`
- `PRIMARY KEY (revision_id, listing_id)`

## offer_acceptance_failures
Why an acceptance failed.

| Column | Type | Notes |
|---|---|---|
| revision_id | uuid | PK |
| listing_id | uuid | PK |
| reason | failure_reason |  |
| created_at | timestamptz | default `now()` |

Constraints:
- `FOREIGN KEY (revision_id, listing_id) REFERENCES offer_items(revision_id, listing_id)`
- `PRIMARY KEY (revision_id, listing_id)`

## offer_status_history
Offer and revision status changes.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| offer_id | uuid | FK → exchange_offers(id) |
| revision_id | uuid? |  |
| old_status | revision_status? |  |
| new_status | revision_status |  |
| actor_id | uuid? | FK → users(id) |
| created_at | timestamptz | default `now()` |

Constraints:
- `CHECK (((revision_id IS NOT NULL) OR ((new_status <> 'superseded'::revision_status) AND (old_status IS DISTINCT FROM 'superseded'::revision_status))))`
- `FOREIGN KEY (revision_id, offer_id) REFERENCES offer_revisions(id, offer_id)`

## exchanges
Accepted agreements.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| offer_id | uuid | FK → exchange_offers(id) |
| accepted_revision_id | uuid |  |
| status | exchange_status | default `'in_progress'` |
| initiator_confirmed_at | timestamptz? |  |
| counterpart_confirmed_at | timestamptz? |  |
| completed_at | timestamptz? |  |
| cancelled_by | uuid? | FK → users(id) |
| cancellation_reason | varchar(500)? |  |
| cancelled_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |
| updated_at | timestamptz | default `now()` |

Constraints:
- `CHECK (((status <> 'cancelled'::exchange_status) OR ((cancelled_by IS NOT NULL) AND (cancellation_reason IS NOT NULL) AND (cancelled_at IS NOT NULL))))`
- `CHECK (((status <> 'completed'::exchange_status) OR ((initiator_confirmed_at IS NOT NULL) AND (counterpart_confirmed_at IS NOT NULL) AND (completed_at IS NOT NULL))))`
- `FOREIGN KEY (accepted_revision_id, offer_id) REFERENCES offer_revisions(id, offer_id)`
- `UNIQUE (accepted_revision_id)`
- `UNIQUE (offer_id)`

## exchange_commitments
Listings locked to an exchange.

| Column | Type | Notes |
|---|---|---|
| exchange_id | uuid | FK → exchanges(id), PK |
| listing_id | uuid | FK → listings(id), PK |
| released_at | timestamptz? |  |

Constraints:
- `PRIMARY KEY (exchange_id, listing_id)`
- Unique index `(listing_id) WHERE (released_at IS NULL)`

## meeting_proposals
Proposed handover meetings.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| exchange_id | uuid | FK → exchanges(id) |
| proposed_by | uuid | FK → users(id) |
| meet_at | timestamptz |  |
| location | varchar(200) |  |
| status | meeting_status | default `'proposed'` |
| created_at | timestamptz | default `now()` |

## exchange_status_history
Exchange status changes.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| exchange_id | uuid | FK → exchanges(id) |
| old_status | exchange_status? |  |
| new_status | exchange_status |  |
| actor_id | uuid? | FK → users(id) |
| note | varchar(500)? |  |
| created_at | timestamptz | default `now()` |

## listing_plans
Paid plans.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| name | varchar(80) |  |
| price | numeric(12,2) |  |
| currency | character(3) | default `'ETB'` |
| duration_days | integer |  |
| listing_allowance | integer |  |
| is_active | boolean | default `true` |
| created_at | timestamptz | default `now()` |
| updated_at | timestamptz | default `now()` |

Constraints:
- `CHECK (((price >= (0)::numeric) AND (duration_days > 0) AND (listing_allowance >= 0)))`
- `UNIQUE (name)`

## subscriptions
Trial or paid listing entitlement.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| user_id | uuid | FK → users(id) |
| plan_id | uuid? | FK → listing_plans(id) |
| kind | subscription_kind |  |
| status | subscription_status |  |
| listing_allowance | integer? |  |
| listings_used | integer | default `0` |
| starts_at | timestamptz? |  |
| expires_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |
| price | numeric(12,2)? |  |
| currency | character(3)? |  |

Constraints:
- `CHECK (((expires_at IS NULL) OR (starts_at IS NULL) OR (expires_at > starts_at)))`
- `CHECK (((kind = 'paid'::subscription_kind) = (plan_id IS NOT NULL)))`
- `CHECK (((kind = 'paid'::subscription_kind) = ((price IS NOT NULL) AND (currency IS NOT NULL))))`
- `CHECK (((listings_used >= 0) AND ((listing_allowance IS NULL) OR (listings_used <= listing_allowance))))`
- `UNIQUE (id, user_id)`
- Unique index `(user_id) WHERE (kind = 'trial'::subscription_kind)`

## payment_transactions
Telebirr payment attempts.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| subscription_id | uuid | FK → subscriptions(id) |
| provider | varchar(30) | default `'telebirr'` |
| provider_reference | varchar(120) |  |
| amount | numeric(12,2) |  |
| currency | character(3) | default `'ETB'` |
| status | payment_status | default `'pending'` |
| verification_details | jsonb? |  |
| verified_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |
| updated_at | timestamptz | default `now()` |

Constraints:
- `CHECK ((amount > (0)::numeric))`
- `CHECK (((status <> 'succeeded'::payment_status) OR (verified_at IS NOT NULL)))`
- `UNIQUE (provider, provider_reference)`
- Unique index `(subscription_id) WHERE (status = 'succeeded'::payment_status)`

## notifications
In-app notifications.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| recipient_id | uuid | FK → users(id) |
| type | varchar(60) |  |
| payload | jsonb | default `'{}'` |
| offer_id | uuid? | FK → exchange_offers(id) |
| exchange_id | uuid? | FK → exchanges(id) |
| listing_id | uuid? | FK → listings(id) |
| read_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |

## user_reports
Reports from users.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| reporter_id | uuid | FK → users(id) |
| listing_id | uuid? | FK → listings(id) |
| reported_user_id | uuid? | FK → users(id) |
| exchange_id | uuid? | FK → exchanges(id) |
| category | varchar(60) |  |
| description | text |  |
| status | report_status | default `'open'` |
| resolution | text? |  |
| resolved_by | uuid? | FK → users(id) |
| resolved_at | timestamptz? |  |
| created_at | timestamptz | default `now()` |

Constraints:
- `CHECK (((status = ANY (ARRAY['resolved'::report_status, 'dismissed'::report_status])) = ((resolved_by IS NOT NULL) AND (resolved_at IS NOT NULL))))`
- `CHECK ((num_nonnulls(listing_id, reported_user_id, exchange_id) = 1))`

## audit_logs
Administrative and security events.

| Column | Type | Notes |
|---|---|---|
| id | uuid | PK, default `gen_random_uuid()` |
| actor_id | uuid? | FK → users(id) |
| action | varchar(80) |  |
| permission_key | varchar(60)? |  |
| target_type | varchar(40) |  |
| target_id | uuid? |  |
| reason | varchar(500)? |  |
| context | jsonb? |  |
| created_at | timestamptz | default `now()` |
