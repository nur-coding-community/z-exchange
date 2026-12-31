# Design decisions

## Normalization
- **1NF:** no lists in a column. Offered items, preferences, permissions and images each have their own rows.
- **2NF:** in composite-key tables, non-key columns describe the whole key (e.g. `offer_items.side` depends on revision + listing).
- **3NF:** facts are stored once. Exchange participants and items come from the offer and accepted revision; they are not copied.
- **Deliberate exceptions:**
  - `offer_items.owner_id` repeats the listing owner so a foreign key can prove ownership. Owners cannot change, so it cannot drift.
  - `admin_role_assignments.account_type` lets a foreign key block roles on normal users.
  - `exchange_offers.status` and `latest_revision_number` summarise revisions for fast lists.
  - `subscriptions.listing_allowance` is a snapshot of what was bought; `listings_used` is a counter.
  - `listing_images.moderation_status` is the current result of the check and review history.

## Negotiation
- An offer is the conversation; each revision is a complete, immutable proposal.
- One partial unique index allows only one "awaiting response" revision per offer, and another blocks duplicate active offers.
- Triggers enforce alternation, sequential numbers, two non-empty sides and "change only your own items".
- `exchange_commitments` allows one unreleased row per listing, so two exchanges cannot take the same item, even at the same moment.

## Administrators
- Role-based: admin → roles → permissions. Roles are data, so new ones need no code change.
- Permissions are a fixed catalogue, because each one must be checked by backend code.
- `account_type` (user/admin) keeps the SRS's Admin actor; roles only refine what an admin may do.
- Super Admin is protected, and the last one cannot be removed.
- Backend rules the database does not enforce: check the permission on every admin request; only give permissions you hold yourself; never change your own roles; do not suspend the last Super Admin; write an audit log entry for every action.

| Starter role | Permissions |
|---|---|
| Super Admin | all |
| Content Moderator | dashboard.view, listings.view_all, listings.remove, images.review, categories.manage, reports.view, reports.resolve |
| Support Agent | dashboard.view, users.view, users.suspend, reports.view, reports.resolve, offers.view_reported, exchanges.resolve |
| Finance Manager | dashboard.view, plans.manage, payments.view |

A migration that adds a permission must also grant it to Super Admin.

## AI photo check
- A listing stays `draft` until it is ready, so the SRS status list is unchanged.
- **Team decision:** publishing needs an approved **front** and **back** photo (two different files). Every other photo still on the listing must also be approved.
- No photo is approved while a check is `queued` or `running`, or before any check exists.
- Without a review, the latest check of each type must have succeeded with `pass`.
- **Team decision:** an admin with `images.review` may approve a photo whose check finished with `fail` or `review`, or crashed (`failed`). A reason is required and the history is kept.
- If the AI service is down, the backend or worker must mark the check `failed` so an admin can act on it.
- The owner cannot remove the last approved front or back photo of a published listing. An admin can still reject a harmful photo, which hides it; the admin should then decide whether to remove the listing.
- A file or its front/back label cannot be changed. Upload a new photo instead.

## Other
- UUID keys, `timestamptz` everywhere, `numeric` for money.
- History tables and audit logs are append-only. Users are anonymised (`status = deleted`), not hard-deleted.
- Database sessions allow immediate logout and suspension.
- Allowance is counted at publishing, so rejected photos cost nothing.
- Not included (SRS priority "Could"): wishlist, ratings, email preferences, refunds.

## Transactions the backend must write
- **Initial offer:** insert offer, revision 1, items, history, notification.
- **Counter-offer:** lock the offer, mark the old revision `superseded`, insert the new revision and items, update `latest_revision_number`, history, notification.
- **Accept:** lock offer and listings (in id order), revalidate, set revision and offer `accepted`, create the exchange and commitments, set listings `pending`, history, notifications. If validation fails, instead mark it `failed` and record `offer_acceptance_failures`.

## Payments and publishing
- A paid subscription copies price, currency and allowance from the plan when it is bought.
- A payment must match them. A successful payment is final, and a paid plan cannot be active without one.
- The **database** counts the allowance when a listing is published. Backend code must not increment `listings_used` itself.
- `NULL` allowance means unlimited; `NULL` expiry means no expiry.
- Telebirr verification must happen in the backend. It is not built yet, and the database cannot prove a payment is real.

## Still the backend's job
- Admins may only give permissions they hold, and may not change their own roles. The database only blocks `assigned_by = user_id`.
- Set `assigned_by` when assigning roles, and write an audit entry with the actor for removals and role permission changes.
- Keep notification types and payloads consistent.

## Reports
**Team decision:** one report targets exactly one thing: a listing, a user or an exchange.

## To confirm
1. What should the AI detect: AI-generated photos, prohibited content, or both?
2. Message limit (SRS OI-1): 1000 characters is a placeholder.
3. May an admin account also list and trade? Recommended: no.
4. May allowance be counted at publishing (FR-3.9.3 mentions checking before creation)?
