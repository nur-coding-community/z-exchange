# Judges' feedback: impact on SRS v1.1

The requirement IDs below are **proposals**; the team should approve them before they enter the SRS.

## Proposed new requirements
| ID | Requirement | Priority |
|---|---|---|
| FR-3.8.8 | Each admin action requires a specific permission, checked by the backend | Must |
| FR-3.8.9 | Authorised admins can create, edit and deactivate roles and choose their permissions | Must |
| FR-3.8.10 | Admins can have one or more roles; permissions are the union of active roles | Must |
| FR-3.8.11 | Admins cannot grant permissions they lack or change their own roles; the last Super Admin is protected | Must |
| FR-3.8.12 | Role and assignment changes are written to the audit log | Must |
| FR-3.3.8 | Every listing photo is checked by AI before it can be shown publicly | Must |
| FR-3.3.9 | A listing is published only with an approved front and back photo, and no unapproved photo | Must |
| FR-3.3.10 | Admins with `images.review` can approve or reject photos, with a reason | Must |
| FR-3.3.11 | If the check is unavailable, the photo stays pending and is retried | Must |
| FR-3.3.12 | The owner sees each photo's state and can replace a rejected one | Should |

## Proposed acceptance criteria
| ID | Criterion | Trace |
|---|---|---|
| AC-32 | An admin without the needed permission receives 403 and nothing changes | FR-3.8.8 |
| AC-33 | A new role takes effect for assigned admins on their next request | FR-3.8.9, 3.8.10 |
| AC-34 | A listing with an unapproved photo cannot be published | FR-3.3.9 |
| AC-35 | With the AI service down, no photo becomes approved automatically | FR-3.3.11 |
| AC-36 | A listing with only a front photo cannot be published | FR-3.3.9 |

## Team decisions
- An admin may override a failed or unavailable AI check, after the check has finished.
- At least two photos (front and back) are required to publish.
- A report targets exactly one thing.

## Affected parts
| Area | Change |
|---|---|
| §2.3, §6.2 roles | "Administrator" is one actor with permissions set by roles |
| FR-3.1.8, FR-3.8.1–3.8.7 | Check permissions, not only the Admin account type |
| FR-3.3.1, 3.3.3, 3.4.5; UC-02 | Add the photo check; show only approved photos |
| §7.2 and Figure 3 | Upload → pending → AI check → approved / flagged / rejected → publish |
| §7.6 and UC-08 | Add permission check, photo review queue and role management |
| Figure 1 | Add "Manage Admin Roles" and "Review Flagged Photos"; add the AI service as external actor |
| §4.1 UI | Photo state on the listing form; admin role and review screens |
| §4.2 API | e.g. `/admin/roles`, `/admin/users/{id}/roles`, `/admin/images/{id}/review`; `POST /listings/{id}/publish` |
| §5.2, §5.4 | Least privilege; fail-closed moderation |
| §8.1, §8.2 | New: admin_roles, permissions, two link tables, image_checks, image_reviews. Changed: users, listing_images |
| OI-8 | Proposed answer: only with `offers.view_reported`, and only for an offer linked to a report |
| Architecture | Add an AI moderation service and a background worker |

## Architecture

```mermaid
flowchart LR
  Web[Browser frontend] --> API[Backend API]
  API --> DB[(PostgreSQL)]
  API --> Files[Image storage]
  API --> Pay[Telebirr]
  API --> Mail[Email service]
  Worker[Image check worker] --> DB
  Worker --> Files
  Worker --> AI[AI detection service]
```

The worker takes `queued` rows from `image_checks` (`FOR UPDATE SKIP LOCKED`), so no separate queue server is needed at this scale.

The negotiation rules of v1.1 are unchanged.
