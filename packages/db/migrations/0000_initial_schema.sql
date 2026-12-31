CREATE TYPE "public"."account_status" AS ENUM('active', 'suspended', 'deleted');--> statement-breakpoint
CREATE TYPE "public"."account_type" AS ENUM('user', 'admin');--> statement-breakpoint
CREATE TYPE "public"."exchange_status" AS ENUM('in_progress', 'completed', 'cancelled');--> statement-breakpoint
CREATE TYPE "public"."failure_reason" AS ENUM('not_available', 'ownership_mismatch', 'already_committed');--> statement-breakpoint
CREATE TYPE "public"."image_check_status" AS ENUM('queued', 'running', 'succeeded', 'failed');--> statement-breakpoint
CREATE TYPE "public"."image_check_type" AS ENUM('ai_generated', 'prohibited_content');--> statement-breakpoint
CREATE TYPE "public"."image_moderation_status" AS ENUM('pending', 'approved', 'flagged', 'rejected');--> statement-breakpoint
CREATE TYPE "public"."image_verdict" AS ENUM('pass', 'review', 'fail');--> statement-breakpoint
CREATE TYPE "public"."item_condition" AS ENUM('new', 'like_new', 'good', 'fair', 'poor');--> statement-breakpoint
CREATE TYPE "public"."listing_status" AS ENUM('draft', 'available', 'pending', 'exchanged', 'removed');--> statement-breakpoint
CREATE TYPE "public"."meeting_status" AS ENUM('proposed', 'confirmed', 'declined');--> statement-breakpoint
CREATE TYPE "public"."offer_side" AS ENUM('initiator', 'counterpart');--> statement-breakpoint
CREATE TYPE "public"."offer_status" AS ENUM('awaiting_response', 'accepted', 'rejected', 'cancelled', 'failed', 'expired');--> statement-breakpoint
CREATE TYPE "public"."payment_status" AS ENUM('pending', 'succeeded', 'failed', 'cancelled');--> statement-breakpoint
CREATE TYPE "public"."report_status" AS ENUM('open', 'in_review', 'resolved', 'dismissed');--> statement-breakpoint
CREATE TYPE "public"."review_decision" AS ENUM('approved', 'rejected');--> statement-breakpoint
CREATE TYPE "public"."revision_status" AS ENUM('awaiting_response', 'superseded', 'accepted', 'rejected', 'cancelled', 'failed', 'expired');--> statement-breakpoint
CREATE TYPE "public"."subscription_kind" AS ENUM('trial', 'paid');--> statement-breakpoint
CREATE TYPE "public"."subscription_status" AS ENUM('pending_payment', 'active', 'expired', 'cancelled');--> statement-breakpoint
CREATE TYPE "public"."token_purpose" AS ENUM('email_verification', 'password_reset');--> statement-breakpoint
CREATE TABLE "auth_tokens" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"user_id" uuid NOT NULL,
	"purpose" "token_purpose" NOT NULL,
	"token_hash" text NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"used_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "auth_tokens_token_hash_unique" UNIQUE("token_hash")
);
--> statement-breakpoint
CREATE TABLE "sessions" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"user_id" uuid NOT NULL,
	"token_hash" text NOT NULL,
	"expires_at" timestamp with time zone NOT NULL,
	"revoked_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "sessions_token_hash_unique" UNIQUE("token_hash")
);
--> statement-breakpoint
CREATE TABLE "users" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"email" varchar(254) NOT NULL,
	"password_hash" text NOT NULL,
	"display_name" varchar(80) NOT NULL,
	"bio" varchar(500),
	"area" varchar(120),
	"phone" varchar(20),
	"photo_key" text,
	"account_type" "account_type" DEFAULT 'user' NOT NULL,
	"status" "account_status" DEFAULT 'active' NOT NULL,
	"email_verified_at" timestamp with time zone,
	"failed_login_count" integer DEFAULT 0 NOT NULL,
	"locked_until" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "users_id_account_type_uq" UNIQUE("id","account_type")
);
--> statement-breakpoint
CREATE TABLE "admin_role_assignments" (
	"user_id" uuid NOT NULL,
	"account_type" "account_type" DEFAULT 'admin' NOT NULL,
	"role_id" uuid NOT NULL,
	"assigned_by" uuid,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "admin_role_assignments_user_id_role_id_pk" PRIMARY KEY("user_id","role_id"),
	CONSTRAINT "assignments_admin_only" CHECK ("admin_role_assignments"."account_type" = 'admin')
);
--> statement-breakpoint
CREATE TABLE "admin_role_permissions" (
	"role_id" uuid NOT NULL,
	"permission_key" varchar(60) NOT NULL,
	CONSTRAINT "admin_role_permissions_role_id_permission_key_pk" PRIMARY KEY("role_id","permission_key")
);
--> statement-breakpoint
CREATE TABLE "admin_roles" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"name" varchar(60) NOT NULL,
	"description" varchar(300),
	"is_system" boolean DEFAULT false NOT NULL,
	"is_active" boolean DEFAULT true NOT NULL,
	"created_by" uuid,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "permissions" (
	"key" varchar(60) PRIMARY KEY NOT NULL,
	"description" varchar(200) NOT NULL
);
--> statement-breakpoint
CREATE TABLE "listing_plans" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"name" varchar(80) NOT NULL,
	"price" numeric(12, 2) NOT NULL,
	"currency" char(3) DEFAULT 'ETB' NOT NULL,
	"duration_days" integer NOT NULL,
	"listing_allowance" integer NOT NULL,
	"is_active" boolean DEFAULT true NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "listing_plans_name_unique" UNIQUE("name"),
	CONSTRAINT "plans_values" CHECK ("listing_plans"."price" >= 0 AND "listing_plans"."duration_days" > 0 AND "listing_plans"."listing_allowance" >= 0)
);
--> statement-breakpoint
CREATE TABLE "payment_transactions" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"subscription_id" uuid NOT NULL,
	"provider" varchar(30) DEFAULT 'telebirr' NOT NULL,
	"provider_reference" varchar(120) NOT NULL,
	"amount" numeric(12, 2) NOT NULL,
	"currency" char(3) DEFAULT 'ETB' NOT NULL,
	"status" "payment_status" DEFAULT 'pending' NOT NULL,
	"verification_details" jsonb,
	"verified_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "payments_provider_reference_uq" UNIQUE("provider","provider_reference"),
	CONSTRAINT "payments_amount" CHECK ("payment_transactions"."amount" > 0),
	CONSTRAINT "payments_verified" CHECK ("payment_transactions"."status" <> 'succeeded' OR "payment_transactions"."verified_at" IS NOT NULL)
);
--> statement-breakpoint
CREATE TABLE "subscriptions" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"user_id" uuid NOT NULL,
	"plan_id" uuid,
	"kind" "subscription_kind" NOT NULL,
	"status" "subscription_status" NOT NULL,
	"listing_allowance" integer,
	"listings_used" integer DEFAULT 0 NOT NULL,
	"starts_at" timestamp with time zone,
	"expires_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "subscriptions_id_user_uq" UNIQUE("id","user_id"),
	CONSTRAINT "subscriptions_plan" CHECK (("subscriptions"."kind" = 'paid') = ("subscriptions"."plan_id" IS NOT NULL)),
	CONSTRAINT "subscriptions_usage" CHECK ("subscriptions"."listings_used" >= 0 AND ("subscriptions"."listing_allowance" IS NULL OR "subscriptions"."listings_used" <= "subscriptions"."listing_allowance")),
	CONSTRAINT "subscriptions_dates" CHECK ("subscriptions"."expires_at" IS NULL OR "subscriptions"."starts_at" IS NULL OR "subscriptions"."expires_at" > "subscriptions"."starts_at")
);
--> statement-breakpoint
CREATE TABLE "categories" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"name" varchar(80) NOT NULL,
	"is_active" boolean DEFAULT true NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "exchange_preferences" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"listing_id" uuid NOT NULL,
	"category_id" uuid,
	"item_type" varchar(80),
	"priority" integer NOT NULL,
	CONSTRAINT "preferences_priority_uq" UNIQUE("listing_id","priority"),
	CONSTRAINT "preferences_one_target" CHECK (("exchange_preferences"."category_id" IS NULL) <> ("exchange_preferences"."item_type" IS NULL)),
	CONSTRAINT "preferences_item_type" CHECK ("exchange_preferences"."item_type" IS NULL OR length(trim("exchange_preferences"."item_type")) > 0),
	CONSTRAINT "preferences_priority" CHECK ("exchange_preferences"."priority" >= 1)
);
--> statement-breakpoint
CREATE TABLE "listings" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"owner_id" uuid NOT NULL,
	"category_id" uuid NOT NULL,
	"title" varchar(120) NOT NULL,
	"description" text NOT NULL,
	"condition" "item_condition" NOT NULL,
	"location_area" varchar(120),
	"status" "listing_status" DEFAULT 'draft' NOT NULL,
	"subscription_id" uuid,
	"published_at" timestamp with time zone,
	"removed_by" uuid,
	"removal_reason" varchar(300),
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "listings_id_owner_uq" UNIQUE("id","owner_id"),
	CONSTRAINT "listings_published" CHECK ("listings"."status" NOT IN ('available', 'pending', 'exchanged') OR ("listings"."published_at" IS NOT NULL AND "listings"."subscription_id" IS NOT NULL)),
	CONSTRAINT "listings_removed" CHECK ("listings"."status" <> 'removed' OR "listings"."removed_by" IS NOT NULL)
);
--> statement-breakpoint
CREATE TABLE "image_checks" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"image_id" uuid NOT NULL,
	"check_type" "image_check_type" NOT NULL,
	"status" "image_check_status" DEFAULT 'queued' NOT NULL,
	"verdict" "image_verdict",
	"confidence" numeric(5, 4),
	"provider" varchar(60) NOT NULL,
	"model_version" varchar(60),
	"details" jsonb,
	"error_message" text,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"completed_at" timestamp with time zone,
	CONSTRAINT "checks_verdict" CHECK (("image_checks"."status" = 'succeeded') = ("image_checks"."verdict" IS NOT NULL)),
	CONSTRAINT "checks_confidence" CHECK ("image_checks"."confidence" IS NULL OR "image_checks"."confidence" BETWEEN 0 AND 1)
);
--> statement-breakpoint
CREATE TABLE "image_reviews" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"image_id" uuid NOT NULL,
	"reviewer_id" uuid NOT NULL,
	"decision" "review_decision" NOT NULL,
	"reason" varchar(300) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "listing_images" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"listing_id" uuid NOT NULL,
	"storage_key" text NOT NULL,
	"mime_type" varchar(40) NOT NULL,
	"size_bytes" integer NOT NULL,
	"sha256" char(64) NOT NULL,
	"display_order" integer DEFAULT 0 NOT NULL,
	"moderation_status" "image_moderation_status" DEFAULT 'pending' NOT NULL,
	"removed_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "listing_images_storage_key_unique" UNIQUE("storage_key"),
	CONSTRAINT "images_size" CHECK ("listing_images"."size_bytes" > 0),
	CONSTRAINT "images_mime" CHECK ("listing_images"."mime_type" IN ('image/jpeg', 'image/png', 'image/webp'))
);
--> statement-breakpoint
CREATE TABLE "exchange_offers" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"initiator_id" uuid NOT NULL,
	"counterpart_id" uuid NOT NULL,
	"target_listing_id" uuid NOT NULL,
	"status" "offer_status" DEFAULT 'awaiting_response' NOT NULL,
	"latest_revision_number" integer DEFAULT 1 NOT NULL,
	"expires_at" timestamp with time zone,
	"closed_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "offers_no_self" CHECK ("exchange_offers"."initiator_id" <> "exchange_offers"."counterpart_id")
);
--> statement-breakpoint
CREATE TABLE "offer_acceptance_failures" (
	"revision_id" uuid NOT NULL,
	"listing_id" uuid NOT NULL,
	"reason" "failure_reason" NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "offer_acceptance_failures_revision_id_listing_id_pk" PRIMARY KEY("revision_id","listing_id")
);
--> statement-breakpoint
CREATE TABLE "offer_items" (
	"revision_id" uuid NOT NULL,
	"listing_id" uuid NOT NULL,
	"owner_id" uuid NOT NULL,
	"side" "offer_side" NOT NULL,
	CONSTRAINT "offer_items_revision_id_listing_id_pk" PRIMARY KEY("revision_id","listing_id")
);
--> statement-breakpoint
CREATE TABLE "offer_revisions" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"offer_id" uuid NOT NULL,
	"revision_number" integer NOT NULL,
	"created_by" uuid NOT NULL,
	"message" varchar(1000),
	"status" "revision_status" DEFAULT 'awaiting_response' NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "revisions_offer_number_uq" UNIQUE("offer_id","revision_number"),
	CONSTRAINT "revisions_id_offer_uq" UNIQUE("id","offer_id"),
	CONSTRAINT "revisions_number" CHECK ("offer_revisions"."revision_number" >= 1)
);
--> statement-breakpoint
CREATE TABLE "offer_status_history" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"offer_id" uuid NOT NULL,
	"revision_id" uuid,
	"old_status" "revision_status",
	"new_status" "revision_status" NOT NULL,
	"actor_id" uuid,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "exchange_commitments" (
	"exchange_id" uuid NOT NULL,
	"listing_id" uuid NOT NULL,
	"released_at" timestamp with time zone,
	CONSTRAINT "exchange_commitments_exchange_id_listing_id_pk" PRIMARY KEY("exchange_id","listing_id")
);
--> statement-breakpoint
CREATE TABLE "exchange_status_history" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"exchange_id" uuid NOT NULL,
	"old_status" "exchange_status",
	"new_status" "exchange_status" NOT NULL,
	"actor_id" uuid,
	"note" varchar(500),
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "exchanges" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"offer_id" uuid NOT NULL,
	"accepted_revision_id" uuid NOT NULL,
	"status" "exchange_status" DEFAULT 'in_progress' NOT NULL,
	"initiator_confirmed_at" timestamp with time zone,
	"counterpart_confirmed_at" timestamp with time zone,
	"completed_at" timestamp with time zone,
	"cancelled_by" uuid,
	"cancellation_reason" varchar(500),
	"cancelled_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	"updated_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "exchanges_offer_id_unique" UNIQUE("offer_id"),
	CONSTRAINT "exchanges_accepted_revision_id_unique" UNIQUE("accepted_revision_id"),
	CONSTRAINT "exchanges_completed" CHECK ("exchanges"."status" <> 'completed' OR ("exchanges"."initiator_confirmed_at" IS NOT NULL AND "exchanges"."counterpart_confirmed_at" IS NOT NULL AND "exchanges"."completed_at" IS NOT NULL)),
	CONSTRAINT "exchanges_cancelled" CHECK ("exchanges"."status" <> 'cancelled' OR ("exchanges"."cancelled_by" IS NOT NULL AND "exchanges"."cancellation_reason" IS NOT NULL AND "exchanges"."cancelled_at" IS NOT NULL))
);
--> statement-breakpoint
CREATE TABLE "meeting_proposals" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"exchange_id" uuid NOT NULL,
	"proposed_by" uuid NOT NULL,
	"meet_at" timestamp with time zone NOT NULL,
	"location" varchar(200) NOT NULL,
	"status" "meeting_status" DEFAULT 'proposed' NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "audit_logs" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"actor_id" uuid,
	"action" varchar(80) NOT NULL,
	"permission_key" varchar(60),
	"target_type" varchar(40) NOT NULL,
	"target_id" uuid,
	"reason" varchar(500),
	"context" jsonb,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "notifications" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"recipient_id" uuid NOT NULL,
	"type" varchar(60) NOT NULL,
	"payload" jsonb DEFAULT '{}'::jsonb NOT NULL,
	"offer_id" uuid,
	"exchange_id" uuid,
	"listing_id" uuid,
	"read_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "user_reports" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"reporter_id" uuid NOT NULL,
	"listing_id" uuid,
	"reported_user_id" uuid,
	"exchange_id" uuid,
	"category" varchar(60) NOT NULL,
	"description" text NOT NULL,
	"status" "report_status" DEFAULT 'open' NOT NULL,
	"resolution" text,
	"resolved_by" uuid,
	"resolved_at" timestamp with time zone,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "reports_target" CHECK (num_nonnulls("user_reports"."listing_id", "user_reports"."reported_user_id", "user_reports"."exchange_id") >= 1)
);
--> statement-breakpoint
ALTER TABLE "auth_tokens" ADD CONSTRAINT "auth_tokens_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sessions" ADD CONSTRAINT "sessions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "admin_role_assignments" ADD CONSTRAINT "admin_role_assignments_role_id_admin_roles_id_fk" FOREIGN KEY ("role_id") REFERENCES "public"."admin_roles"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "admin_role_assignments" ADD CONSTRAINT "admin_role_assignments_assigned_by_users_id_fk" FOREIGN KEY ("assigned_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "admin_role_assignments" ADD CONSTRAINT "assignments_admin_user_fk" FOREIGN KEY ("user_id","account_type") REFERENCES "public"."users"("id","account_type") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "admin_role_permissions" ADD CONSTRAINT "admin_role_permissions_role_id_admin_roles_id_fk" FOREIGN KEY ("role_id") REFERENCES "public"."admin_roles"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "admin_role_permissions" ADD CONSTRAINT "admin_role_permissions_permission_key_permissions_key_fk" FOREIGN KEY ("permission_key") REFERENCES "public"."permissions"("key") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "admin_roles" ADD CONSTRAINT "admin_roles_created_by_users_id_fk" FOREIGN KEY ("created_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "payment_transactions" ADD CONSTRAINT "payment_transactions_subscription_id_subscriptions_id_fk" FOREIGN KEY ("subscription_id") REFERENCES "public"."subscriptions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscriptions" ADD CONSTRAINT "subscriptions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "subscriptions" ADD CONSTRAINT "subscriptions_plan_id_listing_plans_id_fk" FOREIGN KEY ("plan_id") REFERENCES "public"."listing_plans"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_preferences" ADD CONSTRAINT "exchange_preferences_listing_id_listings_id_fk" FOREIGN KEY ("listing_id") REFERENCES "public"."listings"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_preferences" ADD CONSTRAINT "exchange_preferences_category_id_categories_id_fk" FOREIGN KEY ("category_id") REFERENCES "public"."categories"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "listings" ADD CONSTRAINT "listings_owner_id_users_id_fk" FOREIGN KEY ("owner_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "listings" ADD CONSTRAINT "listings_category_id_categories_id_fk" FOREIGN KEY ("category_id") REFERENCES "public"."categories"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "listings" ADD CONSTRAINT "listings_removed_by_users_id_fk" FOREIGN KEY ("removed_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "listings" ADD CONSTRAINT "listings_own_subscription_fk" FOREIGN KEY ("subscription_id","owner_id") REFERENCES "public"."subscriptions"("id","user_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "image_checks" ADD CONSTRAINT "image_checks_image_id_listing_images_id_fk" FOREIGN KEY ("image_id") REFERENCES "public"."listing_images"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "image_reviews" ADD CONSTRAINT "image_reviews_image_id_listing_images_id_fk" FOREIGN KEY ("image_id") REFERENCES "public"."listing_images"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "image_reviews" ADD CONSTRAINT "image_reviews_reviewer_id_users_id_fk" FOREIGN KEY ("reviewer_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "listing_images" ADD CONSTRAINT "listing_images_listing_id_listings_id_fk" FOREIGN KEY ("listing_id") REFERENCES "public"."listings"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_offers" ADD CONSTRAINT "exchange_offers_initiator_id_users_id_fk" FOREIGN KEY ("initiator_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_offers" ADD CONSTRAINT "exchange_offers_counterpart_id_users_id_fk" FOREIGN KEY ("counterpart_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_offers" ADD CONSTRAINT "offers_target_owned_by_counterpart_fk" FOREIGN KEY ("target_listing_id","counterpart_id") REFERENCES "public"."listings"("id","owner_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_acceptance_failures" ADD CONSTRAINT "failures_offer_item_fk" FOREIGN KEY ("revision_id","listing_id") REFERENCES "public"."offer_items"("revision_id","listing_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_items" ADD CONSTRAINT "offer_items_revision_id_offer_revisions_id_fk" FOREIGN KEY ("revision_id") REFERENCES "public"."offer_revisions"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_items" ADD CONSTRAINT "offer_items_listing_owner_fk" FOREIGN KEY ("listing_id","owner_id") REFERENCES "public"."listings"("id","owner_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_revisions" ADD CONSTRAINT "offer_revisions_offer_id_exchange_offers_id_fk" FOREIGN KEY ("offer_id") REFERENCES "public"."exchange_offers"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_revisions" ADD CONSTRAINT "offer_revisions_created_by_users_id_fk" FOREIGN KEY ("created_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_status_history" ADD CONSTRAINT "offer_status_history_offer_id_exchange_offers_id_fk" FOREIGN KEY ("offer_id") REFERENCES "public"."exchange_offers"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_status_history" ADD CONSTRAINT "offer_status_history_actor_id_users_id_fk" FOREIGN KEY ("actor_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "offer_status_history" ADD CONSTRAINT "offer_history_revision_fk" FOREIGN KEY ("revision_id","offer_id") REFERENCES "public"."offer_revisions"("id","offer_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_commitments" ADD CONSTRAINT "exchange_commitments_exchange_id_exchanges_id_fk" FOREIGN KEY ("exchange_id") REFERENCES "public"."exchanges"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_commitments" ADD CONSTRAINT "exchange_commitments_listing_id_listings_id_fk" FOREIGN KEY ("listing_id") REFERENCES "public"."listings"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_status_history" ADD CONSTRAINT "exchange_status_history_exchange_id_exchanges_id_fk" FOREIGN KEY ("exchange_id") REFERENCES "public"."exchanges"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchange_status_history" ADD CONSTRAINT "exchange_status_history_actor_id_users_id_fk" FOREIGN KEY ("actor_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchanges" ADD CONSTRAINT "exchanges_offer_id_exchange_offers_id_fk" FOREIGN KEY ("offer_id") REFERENCES "public"."exchange_offers"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchanges" ADD CONSTRAINT "exchanges_cancelled_by_users_id_fk" FOREIGN KEY ("cancelled_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "exchanges" ADD CONSTRAINT "exchanges_revision_of_offer_fk" FOREIGN KEY ("accepted_revision_id","offer_id") REFERENCES "public"."offer_revisions"("id","offer_id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "meeting_proposals" ADD CONSTRAINT "meeting_proposals_exchange_id_exchanges_id_fk" FOREIGN KEY ("exchange_id") REFERENCES "public"."exchanges"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "meeting_proposals" ADD CONSTRAINT "meeting_proposals_proposed_by_users_id_fk" FOREIGN KEY ("proposed_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "audit_logs" ADD CONSTRAINT "audit_logs_actor_id_users_id_fk" FOREIGN KEY ("actor_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "notifications" ADD CONSTRAINT "notifications_recipient_id_users_id_fk" FOREIGN KEY ("recipient_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "notifications" ADD CONSTRAINT "notifications_offer_id_exchange_offers_id_fk" FOREIGN KEY ("offer_id") REFERENCES "public"."exchange_offers"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "notifications" ADD CONSTRAINT "notifications_exchange_id_exchanges_id_fk" FOREIGN KEY ("exchange_id") REFERENCES "public"."exchanges"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "notifications" ADD CONSTRAINT "notifications_listing_id_listings_id_fk" FOREIGN KEY ("listing_id") REFERENCES "public"."listings"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_reports" ADD CONSTRAINT "user_reports_reporter_id_users_id_fk" FOREIGN KEY ("reporter_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_reports" ADD CONSTRAINT "user_reports_listing_id_listings_id_fk" FOREIGN KEY ("listing_id") REFERENCES "public"."listings"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_reports" ADD CONSTRAINT "user_reports_reported_user_id_users_id_fk" FOREIGN KEY ("reported_user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_reports" ADD CONSTRAINT "user_reports_exchange_id_exchanges_id_fk" FOREIGN KEY ("exchange_id") REFERENCES "public"."exchanges"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_reports" ADD CONSTRAINT "user_reports_resolved_by_users_id_fk" FOREIGN KEY ("resolved_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "auth_tokens_user_idx" ON "auth_tokens" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "sessions_user_idx" ON "sessions" USING btree ("user_id");--> statement-breakpoint
CREATE UNIQUE INDEX "users_email_lower_uq" ON "users" USING btree (lower("email"));--> statement-breakpoint
CREATE INDEX "assignments_role_idx" ON "admin_role_assignments" USING btree ("role_id");--> statement-breakpoint
CREATE UNIQUE INDEX "admin_roles_name_lower_uq" ON "admin_roles" USING btree (lower("name"));--> statement-breakpoint
CREATE UNIQUE INDEX "payments_one_success_uq" ON "payment_transactions" USING btree ("subscription_id") WHERE "payment_transactions"."status" = 'succeeded';--> statement-breakpoint
CREATE UNIQUE INDEX "subscriptions_one_trial_uq" ON "subscriptions" USING btree ("user_id") WHERE "subscriptions"."kind" = 'trial';--> statement-breakpoint
CREATE INDEX "subscriptions_user_idx" ON "subscriptions" USING btree ("user_id","status");--> statement-breakpoint
CREATE UNIQUE INDEX "categories_name_lower_uq" ON "categories" USING btree (lower("name"));--> statement-breakpoint
CREATE UNIQUE INDEX "preferences_category_uq" ON "exchange_preferences" USING btree ("listing_id","category_id") WHERE "exchange_preferences"."category_id" IS NOT NULL;--> statement-breakpoint
CREATE UNIQUE INDEX "preferences_item_type_uq" ON "exchange_preferences" USING btree ("listing_id",lower("item_type")) WHERE "exchange_preferences"."item_type" IS NOT NULL;--> statement-breakpoint
CREATE INDEX "listings_owner_idx" ON "listings" USING btree ("owner_id","status");--> statement-breakpoint
CREATE INDEX "listings_browse_idx" ON "listings" USING btree ("status","category_id","published_at");--> statement-breakpoint
CREATE INDEX "listings_search_idx" ON "listings" USING gin (to_tsvector('simple', "title" || ' ' || "description"));--> statement-breakpoint
CREATE INDEX "checks_image_idx" ON "image_checks" USING btree ("image_id","created_at");--> statement-breakpoint
CREATE INDEX "checks_queue_idx" ON "image_checks" USING btree ("created_at") WHERE "image_checks"."status" = 'queued';--> statement-breakpoint
CREATE INDEX "reviews_image_idx" ON "image_reviews" USING btree ("image_id");--> statement-breakpoint
CREATE INDEX "images_listing_idx" ON "listing_images" USING btree ("listing_id","display_order");--> statement-breakpoint
CREATE INDEX "images_hash_idx" ON "listing_images" USING btree ("sha256");--> statement-breakpoint
CREATE UNIQUE INDEX "offers_one_active_uq" ON "exchange_offers" USING btree ("initiator_id","counterpart_id","target_listing_id") WHERE "exchange_offers"."status" = 'awaiting_response';--> statement-breakpoint
CREATE INDEX "offers_initiator_idx" ON "exchange_offers" USING btree ("initiator_id","status");--> statement-breakpoint
CREATE INDEX "offers_counterpart_idx" ON "exchange_offers" USING btree ("counterpart_id","status");--> statement-breakpoint
CREATE INDEX "offer_items_listing_idx" ON "offer_items" USING btree ("listing_id");--> statement-breakpoint
CREATE UNIQUE INDEX "revisions_one_awaiting_uq" ON "offer_revisions" USING btree ("offer_id") WHERE "offer_revisions"."status" = 'awaiting_response';--> statement-breakpoint
CREATE INDEX "offer_history_offer_idx" ON "offer_status_history" USING btree ("offer_id","created_at");--> statement-breakpoint
CREATE UNIQUE INDEX "commitments_active_listing_uq" ON "exchange_commitments" USING btree ("listing_id") WHERE "exchange_commitments"."released_at" IS NULL;--> statement-breakpoint
CREATE INDEX "exchange_history_idx" ON "exchange_status_history" USING btree ("exchange_id","created_at");--> statement-breakpoint
CREATE INDEX "meetings_exchange_idx" ON "meeting_proposals" USING btree ("exchange_id");--> statement-breakpoint
CREATE INDEX "audit_actor_idx" ON "audit_logs" USING btree ("actor_id","created_at");--> statement-breakpoint
CREATE INDEX "audit_target_idx" ON "audit_logs" USING btree ("target_type","target_id");--> statement-breakpoint
CREATE INDEX "notifications_recipient_idx" ON "notifications" USING btree ("recipient_id","created_at");--> statement-breakpoint
CREATE INDEX "notifications_unread_idx" ON "notifications" USING btree ("recipient_id") WHERE "notifications"."read_at" IS NULL;--> statement-breakpoint
CREATE INDEX "reports_status_idx" ON "user_reports" USING btree ("status","created_at");--> statement-breakpoint
CREATE VIEW "public"."public_listing_images" AS (select "id", "listing_id", "storage_key", "display_order" from "listing_images" where ("listing_images"."moderation_status" = 'approved' and "listing_images"."removed_at" is null));