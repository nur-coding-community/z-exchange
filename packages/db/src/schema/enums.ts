import { pgEnum } from 'drizzle-orm/pg-core';

export const accountType = pgEnum('account_type', ['user', 'admin']);
export const accountStatus = pgEnum('account_status', ['active', 'suspended', 'deleted']);
export const tokenPurpose = pgEnum('token_purpose', ['email_verification', 'password_reset']);

export const listingStatus = pgEnum('listing_status', ['draft', 'available', 'pending', 'exchanged', 'removed']);
export const itemCondition = pgEnum('item_condition', ['new', 'like_new', 'good', 'fair', 'poor']);

export const imageModerationStatus = pgEnum('image_moderation_status', ['pending', 'approved', 'flagged', 'rejected']);
export const photoView = pgEnum('photo_view', ['front', 'back', 'other']);
export const imageCheckType = pgEnum('image_check_type', ['ai_generated', 'prohibited_content']);
export const imageCheckStatus = pgEnum('image_check_status', ['queued', 'running', 'succeeded', 'failed']);
export const imageVerdict = pgEnum('image_verdict', ['pass', 'review', 'fail']);
export const reviewDecision = pgEnum('review_decision', ['approved', 'rejected']);

/** Offers and revisions share one status list; only revisions use "superseded". */
export const offerStatus = pgEnum('offer_status', ['awaiting_response', 'accepted', 'rejected', 'cancelled', 'failed', 'expired']);
export const revisionStatus = pgEnum('revision_status', ['awaiting_response', 'superseded', 'accepted', 'rejected', 'cancelled', 'failed', 'expired']);
export const offerSide = pgEnum('offer_side', ['initiator', 'counterpart']);
export const failureReason = pgEnum('failure_reason', ['not_available', 'ownership_mismatch', 'already_committed']);

export const exchangeStatus = pgEnum('exchange_status', ['in_progress', 'completed', 'cancelled']);
export const meetingStatus = pgEnum('meeting_status', ['proposed', 'confirmed', 'declined']);

export const subscriptionKind = pgEnum('subscription_kind', ['trial', 'paid']);
export const subscriptionStatus = pgEnum('subscription_status', ['pending_payment', 'active', 'expired', 'cancelled']);
export const paymentStatus = pgEnum('payment_status', ['pending', 'succeeded', 'failed', 'cancelled']);

export const reportStatus = pgEnum('report_status', ['open', 'in_review', 'resolved', 'dismissed']);
