-- Fixes from the database review and the team's decisions. Earlier migrations are unchanged.

CREATE FUNCTION has_permission(uid uuid, perm text) RETURNS boolean LANGUAGE sql STABLE AS $$
  SELECT EXISTS (SELECT 1 FROM users u
    JOIN admin_role_assignments a ON a.user_id = u.id
    JOIN admin_roles r ON r.id = a.role_id AND r.is_active
    JOIN admin_role_permissions p ON p.role_id = r.id
    WHERE u.id = uid AND u.status = 'active' AND p.permission_key = perm)
$$;
--> statement-breakpoint

-- Last Super Admin -------------------------------------------------------------
CREATE FUNCTION require_other_super_admin(leaving uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    PERFORM fail('change Super Admins in a READ COMMITTED transaction');
  END IF;
  PERFORM 1 FROM admin_roles WHERE is_system FOR UPDATE; -- one Super Admin change at a time
  IF NOT EXISTS (SELECT 1 FROM admin_role_assignments a
      JOIN admin_roles r ON r.id = a.role_id AND r.is_system
      JOIN users u ON u.id = a.user_id AND u.status = 'active'
      WHERE a.user_id <> leaving) THEN
    PERFORM fail('the last Super Admin cannot be removed or suspended');
  END IF;
END $$;
--> statement-breakpoint
CREATE FUNCTION guard_super_admin_status() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status = 'active' AND NEW.status <> 'active' AND EXISTS (
       SELECT 1 FROM admin_role_assignments a JOIN admin_roles r ON r.id = a.role_id AND r.is_system WHERE a.user_id = OLD.id) THEN
    PERFORM require_other_super_admin(OLD.id);
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard_super_admin BEFORE UPDATE OF status ON users FOR EACH ROW EXECUTE FUNCTION guard_super_admin_status();
--> statement-breakpoint
CREATE OR REPLACE FUNCTION guard_system_role() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_TABLE_NAME = 'admin_roles' THEN
    IF OLD.is_system THEN PERFORM fail('the system role cannot be changed or deleted'); END IF;
  ELSIF TG_TABLE_NAME = 'admin_role_permissions' THEN
    IF EXISTS (SELECT 1 FROM admin_roles WHERE id = OLD.role_id AND is_system) THEN
      PERFORM fail('system role permissions cannot be removed');
    END IF;
  ELSIF EXISTS (SELECT 1 FROM admin_roles WHERE id = OLD.role_id AND is_system)
    AND EXISTS (SELECT 1 FROM users WHERE id = OLD.user_id AND status = 'active') THEN
    IF TG_OP = 'DELETE' THEN
      PERFORM require_other_super_admin(OLD.user_id);
    ELSIF (NEW.user_id, NEW.role_id) IS DISTINCT FROM (OLD.user_id, OLD.role_id) THEN
      PERFORM require_other_super_admin(OLD.user_id);
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE FUNCTION audit_role_change() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE d jsonb;
BEGIN
  IF TG_OP = 'DELETE' THEN d := to_jsonb(OLD); ELSE d := to_jsonb(NEW); END IF;
  -- assigned_by names the actor of a new assignment; the backend logs the actor of other changes
  INSERT INTO audit_logs (actor_id, action, target_type, target_id, context) VALUES (
    CASE WHEN TG_OP = 'INSERT' THEN (d->>'assigned_by')::uuid END,
    TG_TABLE_NAME || '.' || lower(TG_OP),
    CASE WHEN d ? 'user_id' THEN 'user' ELSE 'admin_role' END,
    COALESCE(d->>'user_id', d->>'role_id')::uuid, d);
  RETURN NULL;
END $$;
--> statement-breakpoint
CREATE TRIGGER audit AFTER INSERT OR UPDATE OR DELETE ON admin_role_assignments FOR EACH ROW EXECUTE FUNCTION audit_role_change();
--> statement-breakpoint
CREATE TRIGGER audit AFTER INSERT OR UPDATE OR DELETE ON admin_role_permissions FOR EACH ROW EXECUTE FUNCTION audit_role_change();
--> statement-breakpoint

-- Photos -----------------------------------------------------------------------
-- Team decision: an admin may override a failed or doubtful AI result, never an unfinished one.
CREATE OR REPLACE FUNCTION guard_image() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE decision review_decision; ok boolean;
BEGIN
  IF TG_OP = 'DELETE' THEN PERFORM fail('set removed_at instead of deleting images'); END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.moderation_status <> 'pending' THEN PERFORM fail('new images start as pending'); END IF;
    RETURN NEW;
  END IF;
  IF (NEW.listing_id, NEW.storage_key, NEW.sha256, NEW.view) IS DISTINCT FROM (OLD.listing_id, OLD.storage_key, OLD.sha256, OLD.view) THEN
    PERFORM fail('image file cannot be swapped; upload a new image');
  END IF;
  IF NEW.moderation_status = 'approved' AND OLD.moderation_status <> 'approved' THEN
    IF EXISTS (SELECT 1 FROM image_checks WHERE image_id = NEW.id AND status IN ('queued', 'running'))
       OR NOT EXISTS (SELECT 1 FROM image_checks WHERE image_id = NEW.id) THEN
      PERFORM fail('the AI check has not finished');
    END IF;
    SELECT r.decision INTO decision FROM image_reviews r WHERE r.image_id = NEW.id ORDER BY r.created_at DESC LIMIT 1;
    IF decision = 'rejected' THEN PERFORM fail('image was rejected by a reviewer'); END IF;
    IF decision IS NULL THEN
      SELECT bool_and(latest.status = 'succeeded' AND latest.verdict = 'pass') INTO ok FROM (
        SELECT DISTINCT ON (check_type) status, verdict FROM image_checks
        WHERE image_id = NEW.id ORDER BY check_type, created_at DESC) latest;
      IF ok IS NOT TRUE THEN PERFORM fail('image has not passed the AI check'); END IF;
    END IF;
  END IF;
  IF OLD.removed_at IS NULL AND NEW.removed_at IS NOT NULL AND OLD.view IN ('front', 'back') AND OLD.moderation_status = 'approved'
     AND EXISTS (SELECT 1 FROM listings WHERE id = OLD.listing_id AND status IN ('available', 'pending', 'exchanged') FOR UPDATE)
     AND NOT EXISTS (SELECT 1 FROM listing_images WHERE listing_id = OLD.listing_id AND id <> OLD.id
                     AND view = OLD.view AND moderation_status = 'approved' AND removed_at IS NULL) THEN
    PERFORM fail('a published listing must keep its front and back photos');
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE FUNCTION guard_image_reviewer() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NOT has_permission(NEW.reviewer_id, 'images.review') THEN PERFORM fail('reviewer lacks images.review'); END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER reviewer BEFORE INSERT ON image_reviews FOR EACH ROW EXECUTE FUNCTION guard_image_reviewer();
--> statement-breakpoint

-- Publishing: photos, valid subscription, allowance counted exactly once --------
CREATE FUNCTION guard_publication() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (TG_OP = 'INSERT' OR NEW.category_id <> OLD.category_id)
     AND NOT EXISTS (SELECT 1 FROM categories WHERE id = NEW.category_id AND is_active) THEN
    PERFORM fail('category is inactive');
  END IF;
  IF NEW.status = 'available' AND (TG_OP = 'INSERT' OR OLD.status = 'draft') THEN
    IF NOT EXISTS (SELECT 1 FROM listing_images f JOIN listing_images b ON b.listing_id = f.listing_id AND b.sha256 <> f.sha256
        WHERE f.listing_id = NEW.id AND f.view = 'front' AND b.view = 'back'
          AND f.moderation_status = 'approved' AND b.moderation_status = 'approved'
          AND f.removed_at IS NULL AND b.removed_at IS NULL) THEN
      PERFORM fail('publishing needs an approved front photo and a different approved back photo');
    END IF;
    UPDATE subscriptions SET listings_used = listings_used + 1
      WHERE id = NEW.subscription_id AND user_id = NEW.owner_id AND status = 'active'
        AND (starts_at IS NULL OR starts_at <= now()) AND (expires_at IS NULL OR expires_at > now())
        AND (listing_allowance IS NULL OR listings_used < listing_allowance);
    IF NOT FOUND THEN PERFORM fail('no active subscription with listings left'); END IF;
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
-- named to run after the existing "guard" trigger
CREATE TRIGGER publication BEFORE INSERT OR UPDATE ON listings FOR EACH ROW EXECUTE FUNCTION guard_publication();
--> statement-breakpoint

-- Payments ----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION guard_subscription() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NEW.kind = 'paid' THEN -- copy the purchase terms from the plan
    SELECT price, currency, listing_allowance INTO NEW.price, NEW.currency, NEW.listing_allowance
      FROM listing_plans WHERE id = NEW.plan_id AND is_active;
    IF NOT FOUND THEN PERFORM fail('plan is not available'); END IF;
  ELSIF TG_OP = 'UPDATE' THEN
    IF (NEW.user_id, NEW.kind, NEW.plan_id, NEW.price, NEW.currency)
         IS DISTINCT FROM (OLD.user_id, OLD.kind, OLD.plan_id, OLD.price, OLD.currency)
       OR (OLD.kind = 'paid' AND NEW.listing_allowance IS DISTINCT FROM OLD.listing_allowance) THEN
      PERFORM fail('purchase terms cannot change');
    END IF;
  END IF;
  IF NEW.kind = 'paid' AND NEW.status = 'active' AND NOT EXISTS (
       SELECT 1 FROM payment_transactions WHERE subscription_id = NEW.id AND status = 'succeeded'
         AND amount = NEW.price AND currency = NEW.currency) THEN
    PERFORM fail('a paid plan needs a verified payment');
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE FUNCTION guard_payment() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN PERFORM fail('payments cannot be deleted'); END IF;
  IF TG_OP = 'UPDATE' THEN
    IF OLD.status = 'succeeded' THEN PERFORM fail('a successful payment is final'); END IF;
    IF (NEW.subscription_id, NEW.amount, NEW.currency, NEW.provider, NEW.provider_reference)
       IS DISTINCT FROM (OLD.subscription_id, OLD.amount, OLD.currency, OLD.provider, OLD.provider_reference) THEN
      PERFORM fail('payment details cannot change');
    END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM subscriptions WHERE id = NEW.subscription_id AND price = NEW.amount AND currency = NEW.currency) THEN
    PERFORM fail('amount and currency must match the purchased plan');
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE INSERT OR UPDATE OR DELETE ON payment_transactions FOR EACH ROW EXECUTE FUNCTION guard_payment();
--> statement-breakpoint

-- Offers and exchanges -----------------------------------------------------------
CREATE OR REPLACE FUNCTION guard_offer() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (NEW.initiator_id, NEW.counterpart_id, NEW.target_listing_id)
     IS DISTINCT FROM (OLD.initiator_id, OLD.counterpart_id, OLD.target_listing_id) THEN
    PERFORM fail('offer participants and target cannot change');
  END IF;
  IF OLD.status <> 'awaiting_response' THEN PERFORM fail('closed offers cannot change'); END IF;
  IF NEW.status = 'accepted' AND OLD.expires_at <= now() THEN PERFORM fail('the offer has expired'); END IF;
  IF NEW.status = 'awaiting_response' THEN NEW.closed_at := NULL; ELSE NEW.closed_at := now(); END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE FUNCTION check_latest_revision() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (SELECT latest_revision_number FROM exchange_offers WHERE id = NEW.id)
     <> (SELECT max(revision_number) FROM offer_revisions WHERE offer_id = NEW.id) THEN
    PERFORM fail('latest_revision_number does not match the newest revision');
  END IF;
  RETURN NULL;
END $$;
--> statement-breakpoint
CREATE CONSTRAINT TRIGGER latest AFTER UPDATE ON exchange_offers
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_latest_revision();
--> statement-breakpoint
CREATE FUNCTION guard_exchange() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN PERFORM fail('exchanges cannot be deleted'); END IF;
  IF (NEW.offer_id, NEW.accepted_revision_id) IS DISTINCT FROM (OLD.offer_id, OLD.accepted_revision_id) THEN
    PERFORM fail('an exchange cannot be moved to another offer or revision');
  END IF;
  IF OLD.status <> 'in_progress' AND NEW.status <> OLD.status THEN PERFORM fail('exchange status is final'); END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE UPDATE OR DELETE ON exchanges FOR EACH ROW EXECUTE FUNCTION guard_exchange();
--> statement-breakpoint

-- Reports and timestamps ---------------------------------------------------------
CREATE FUNCTION guard_report_resolver() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.resolved_by IS NOT NULL AND NOT has_permission(NEW.resolved_by, 'reports.resolve') THEN
    PERFORM fail('resolver lacks reports.resolve');
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER resolver BEFORE INSERT OR UPDATE OF resolved_by ON user_reports FOR EACH ROW EXECUTE FUNCTION guard_report_resolver();
--> statement-breakpoint
CREATE FUNCTION touch_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN NEW.updated_at := now(); RETURN NEW; END $$;
--> statement-breakpoint
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['users','admin_roles','listing_plans','listings','payment_transactions','exchange_offers','exchanges'] LOOP
    EXECUTE format('CREATE TRIGGER touch BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION touch_updated_at()', t);
  END LOOP;
END $$;
