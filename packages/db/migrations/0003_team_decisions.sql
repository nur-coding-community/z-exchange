CREATE TYPE "public"."photo_view" AS ENUM('front', 'back', 'other');--> statement-breakpoint
ALTER TABLE "user_reports" DROP CONSTRAINT "reports_target";--> statement-breakpoint
ALTER TABLE "subscriptions" ADD COLUMN "price" numeric(12, 2);--> statement-breakpoint
ALTER TABLE "subscriptions" ADD COLUMN "currency" char(3);--> statement-breakpoint
ALTER TABLE "listing_images" ADD COLUMN "view" "photo_view" DEFAULT 'other' NOT NULL;--> statement-breakpoint
ALTER TABLE "admin_role_assignments" ADD CONSTRAINT "assignments_not_self" CHECK ("admin_role_assignments"."assigned_by" IS DISTINCT FROM "admin_role_assignments"."user_id");--> statement-breakpoint
UPDATE "subscriptions" s SET "price" = p."price", "currency" = p."currency" FROM "listing_plans" p WHERE s."plan_id" = p."id";--> statement-breakpoint
ALTER TABLE "subscriptions" ADD CONSTRAINT "subscriptions_price" CHECK (("subscriptions"."kind" = 'paid') = ("subscriptions"."price" IS NOT NULL AND "subscriptions"."currency" IS NOT NULL));--> statement-breakpoint
ALTER TABLE "listings" ADD CONSTRAINT "listings_text" CHECK ("listings"."title" ~ '\S' AND "listings"."description" ~ '\S');--> statement-breakpoint
ALTER TABLE "listings" ADD CONSTRAINT "listings_draft_unpublished" CHECK ("listings"."status" <> 'draft' OR "listings"."published_at" IS NULL);--> statement-breakpoint
ALTER TABLE "offer_status_history" ADD CONSTRAINT "offer_history_superseded" CHECK ("offer_status_history"."revision_id" IS NOT NULL OR ("offer_status_history"."new_status" <> 'superseded' AND "offer_status_history"."old_status" IS DISTINCT FROM 'superseded'));--> statement-breakpoint
ALTER TABLE "user_reports" ADD CONSTRAINT "reports_resolution" CHECK (("user_reports"."status" IN ('resolved', 'dismissed')) = ("user_reports"."resolved_by" IS NOT NULL AND "user_reports"."resolved_at" IS NOT NULL));--> statement-breakpoint
ALTER TABLE "user_reports" ADD CONSTRAINT "reports_target" CHECK (num_nonnulls("user_reports"."listing_id", "user_reports"."reported_user_id", "user_reports"."exchange_id") = 1);