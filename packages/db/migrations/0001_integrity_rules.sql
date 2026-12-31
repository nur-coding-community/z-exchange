-- Rules that keys and CHECK constraints cannot express. The backend still enforces
-- them first (with friendly errors); these triggers are the last line of defence.

-- Circular reference, so it must be checked at COMMIT.
ALTER TABLE exchange_offers ADD CONSTRAINT offers_latest_revision_fk
  FOREIGN KEY (id, latest_revision_number) REFERENCES offer_revisions (offer_id, revision_number)
  DEFERRABLE INITIALLY DEFERRED;
--> statement-breakpoint
CREATE UNIQUE INDEX admin_roles_single_system_uq ON admin_roles (is_system) WHERE is_system;
--> statement-breakpoint
CREATE FUNCTION fail(msg text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION '%', msg USING ERRCODE = 'check_violation'; END $$;
--> statement-breakpoint
CREATE FUNCTION forbid_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN PERFORM fail(TG_TABLE_NAME || ' records cannot be changed or deleted'); RETURN NULL; END $$;
--> statement-breakpoint
CREATE TRIGGER append_only BEFORE UPDATE OR DELETE ON audit_logs FOR EACH ROW EXECUTE FUNCTION forbid_change();
--> statement-breakpoint
CREATE TRIGGER append_only BEFORE UPDATE OR DELETE ON offer_status_history FOR EACH ROW EXECUTE FUNCTION forbid_change();
--> statement-breakpoint
CREATE TRIGGER append_only BEFORE UPDATE OR DELETE ON exchange_status_history FOR EACH ROW EXECUTE FUNCTION forbid_change();
--> statement-breakpoint
CREATE TRIGGER append_only BEFORE UPDATE OR DELETE ON image_reviews FOR EACH ROW EXECUTE FUNCTION forbid_change();
--> statement-breakpoint
CREATE TRIGGER append_only BEFORE UPDATE OR DELETE ON offer_items FOR EACH ROW EXECUTE FUNCTION forbid_change();
--> statement-breakpoint

-- Offers ---------------------------------------------------------------------
CREATE FUNCTION guard_offer() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (NEW.initiator_id, NEW.counterpart_id, NEW.target_listing_id)
     IS DISTINCT FROM (OLD.initiator_id, OLD.counterpart_id, OLD.target_listing_id) THEN
    PERFORM fail('offer participants and target cannot change');
  END IF;
  IF OLD.status <> 'awaiting_response' THEN PERFORM fail('closed offers cannot change'); END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE UPDATE ON exchange_offers FOR EACH ROW EXECUTE FUNCTION guard_offer();
--> statement-breakpoint
CREATE FUNCTION guard_revision() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE o exchange_offers; prev offer_revisions;
BEGIN
  IF TG_OP = 'DELETE' THEN PERFORM fail('revisions cannot be deleted'); END IF;
  IF TG_OP = 'UPDATE' THEN
    IF (to_jsonb(NEW) - 'status') <> (to_jsonb(OLD) - 'status') THEN PERFORM fail('revision content is immutable'); END IF;
    IF OLD.status <> 'awaiting_response' THEN PERFORM fail('revision status is final'); END IF;
    RETURN NEW;
  END IF;
  SELECT * INTO o FROM exchange_offers WHERE id = NEW.offer_id FOR UPDATE; -- serialises concurrent counters
  IF o.status <> 'awaiting_response' THEN PERFORM fail('offer is closed'); END IF;
  SELECT * INTO prev FROM offer_revisions WHERE offer_id = NEW.offer_id ORDER BY revision_number DESC LIMIT 1;
  IF NEW.revision_number <> COALESCE(prev.revision_number, 0) + 1 THEN PERFORM fail('revision numbers must be sequential'); END IF;
  IF prev.id IS NULL THEN
    IF NEW.created_by <> o.initiator_id THEN PERFORM fail('revision 1 must be created by the initiator'); END IF;
  ELSIF NEW.created_by NOT IN (o.initiator_id, o.counterpart_id) OR NEW.created_by = prev.created_by THEN
    PERFORM fail('only the current recipient can counter');
  END IF;
  IF NEW.status <> 'awaiting_response' THEN PERFORM fail('a new revision starts as awaiting_response'); END IF;
  NEW.created_at := now(); -- server time; also marks the creating transaction
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE INSERT OR UPDATE OR DELETE ON offer_revisions FOR EACH ROW EXECUTE FUNCTION guard_revision();
--> statement-breakpoint
CREATE FUNCTION guard_offer_item() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r offer_revisions; o exchange_offers; s listing_status;
BEGIN
  SELECT * INTO r FROM offer_revisions WHERE id = NEW.revision_id;
  SELECT * INTO o FROM exchange_offers WHERE id = r.offer_id;
  IF r.created_at <> now() THEN PERFORM fail('items cannot be added to a saved revision'); END IF;
  IF NEW.owner_id <> (CASE NEW.side WHEN 'initiator' THEN o.initiator_id ELSE o.counterpart_id END) THEN
    PERFORM fail('item owner does not match its side');
  END IF;
  SELECT status INTO s FROM listings WHERE id = NEW.listing_id FOR SHARE;
  IF s <> 'available' THEN PERFORM fail('listing ' || NEW.listing_id || ' is not available'); END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE INSERT ON offer_items FOR EACH ROW EXECUTE FUNCTION guard_offer_item();
--> statement-breakpoint
-- Checked at COMMIT, when all items of the revision exist.
CREATE FUNCTION check_revision_complete() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE o exchange_offers; other offer_side; prev_id uuid;
BEGIN
  SELECT * INTO o FROM exchange_offers WHERE id = NEW.offer_id;
  IF o.latest_revision_number < NEW.revision_number THEN PERFORM fail('latest_revision_number was not updated'); END IF;
  IF (SELECT count(DISTINCT side) FROM offer_items WHERE revision_id = NEW.id) <> 2 THEN
    PERFORM fail('each side needs at least one item');
  END IF;
  IF NEW.revision_number = 1 THEN
    IF NOT EXISTS (SELECT 1 FROM offer_items WHERE revision_id = NEW.id AND listing_id = o.target_listing_id) THEN
      PERFORM fail('the initial proposal must include the target listing');
    END IF;
  ELSE
    other := CASE WHEN NEW.created_by = o.initiator_id THEN 'counterpart' ELSE 'initiator' END;
    SELECT id INTO prev_id FROM offer_revisions WHERE offer_id = NEW.offer_id AND revision_number = NEW.revision_number - 1;
    IF EXISTS (
      SELECT 1 FROM (SELECT listing_id FROM offer_items WHERE revision_id = prev_id AND side = other) a
      FULL JOIN (SELECT listing_id FROM offer_items WHERE revision_id = NEW.id AND side = other) b USING (listing_id)
      WHERE a.listing_id IS NULL OR b.listing_id IS NULL
    ) THEN PERFORM fail('you cannot change the other participant''s items'); END IF;
  END IF;
  RETURN NULL;
END $$;
--> statement-breakpoint
CREATE CONSTRAINT TRIGGER complete AFTER INSERT ON offer_revisions
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_revision_complete();
--> statement-breakpoint
CREATE FUNCTION check_exchange_source() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM offer_revisions r JOIN exchange_offers o ON o.id = r.offer_id
                 WHERE r.id = NEW.accepted_revision_id AND r.status = 'accepted' AND o.status = 'accepted') THEN
    PERFORM fail('an exchange needs an accepted offer and revision');
  END IF;
  RETURN NULL;
END $$;
--> statement-breakpoint
CREATE CONSTRAINT TRIGGER source AFTER INSERT ON exchanges
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION check_exchange_source();
--> statement-breakpoint

-- Listings and AI photo checks ------------------------------------------------
CREATE FUNCTION guard_listing() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.owner_id <> OLD.owner_id THEN PERFORM fail('listing owner cannot change'); END IF;
    IF NEW.status <> OLD.status AND NOT (
         (OLD.status = 'draft' AND NEW.status IN ('available', 'removed')) OR
         (OLD.status = 'available' AND NEW.status IN ('pending', 'removed')) OR
         (OLD.status = 'pending' AND NEW.status IN ('exchanged', 'available'))) THEN
      PERFORM fail('listing status cannot go from ' || OLD.status || ' to ' || NEW.status);
    END IF;
    IF OLD.status IN ('pending', 'exchanged') AND
       (NEW.title, NEW.description, NEW.category_id, NEW.condition, NEW.location_area)
       IS DISTINCT FROM (OLD.title, OLD.description, OLD.category_id, OLD.condition, OLD.location_area) THEN
      PERFORM fail('committed listings cannot be edited');
    END IF;
  END IF;
  IF NEW.status = 'available' AND (TG_OP = 'INSERT' OR OLD.status = 'draft') AND EXISTS (
       SELECT 1 FROM listing_images WHERE listing_id = NEW.id AND removed_at IS NULL AND moderation_status <> 'approved') THEN
    PERFORM fail('every photo must pass the image check before publishing');
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE INSERT OR UPDATE ON listings FOR EACH ROW EXECUTE FUNCTION guard_listing();
--> statement-breakpoint
CREATE FUNCTION guard_image() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE decision review_decision; ok boolean;
BEGIN
  IF TG_OP = 'DELETE' THEN PERFORM fail('set removed_at instead of deleting images'); END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.moderation_status <> 'pending' THEN PERFORM fail('new images start as pending'); END IF;
    RETURN NEW;
  END IF;
  IF (NEW.listing_id, NEW.storage_key, NEW.sha256) IS DISTINCT FROM (OLD.listing_id, OLD.storage_key, OLD.sha256) THEN
    PERFORM fail('image file cannot be swapped; upload a new image');
  END IF;
  IF NEW.moderation_status = 'approved' AND OLD.moderation_status <> 'approved' THEN
    SELECT r.decision INTO decision FROM image_reviews r WHERE r.image_id = NEW.id ORDER BY r.created_at DESC LIMIT 1;
    IF decision IS NULL THEN
      -- every check finished, and the latest successful result of each type is a pass
      SELECT bool_and(latest.verdict = 'pass') INTO ok FROM (
        SELECT DISTINCT ON (check_type) verdict FROM image_checks
        WHERE image_id = NEW.id AND status = 'succeeded' ORDER BY check_type, created_at DESC) latest;
      IF ok IS NOT TRUE OR EXISTS (SELECT 1 FROM image_checks WHERE image_id = NEW.id AND status IN ('queued', 'running')) THEN
        PERFORM fail('image has not passed the AI check');
      END IF;
    ELSIF decision <> 'approved' THEN
      PERFORM fail('image was rejected by a reviewer');
    END IF;
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE INSERT OR UPDATE OR DELETE ON listing_images FOR EACH ROW EXECUTE FUNCTION guard_image();
--> statement-breakpoint
CREATE FUNCTION guard_image_check() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' OR OLD.status IN ('succeeded', 'failed') THEN PERFORM fail('finished image checks are read-only'); END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE UPDATE OR DELETE ON image_checks FOR EACH ROW EXECUTE FUNCTION guard_image_check();
--> statement-breakpoint

-- Payments --------------------------------------------------------------------
CREATE FUNCTION guard_subscription() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.kind = 'paid' AND NEW.status = 'active'
     AND NOT EXISTS (SELECT 1 FROM payment_transactions WHERE subscription_id = NEW.id AND status = 'succeeded') THEN
    PERFORM fail('a paid plan needs a verified payment');
  END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE INSERT OR UPDATE ON subscriptions FOR EACH ROW EXECUTE FUNCTION guard_subscription();
--> statement-breakpoint

-- Admin roles -----------------------------------------------------------------
CREATE FUNCTION guard_system_role() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_TABLE_NAME = 'admin_roles' THEN
    IF OLD.is_system THEN PERFORM fail('the system role cannot be changed or deleted'); END IF;
  ELSIF TG_TABLE_NAME = 'admin_role_permissions' THEN
    IF EXISTS (SELECT 1 FROM admin_roles WHERE id = OLD.role_id AND is_system) THEN
      PERFORM fail('system role permissions cannot be removed');
    END IF;
  ELSE -- admin_role_assignments: keep at least one Super Admin
    PERFORM 1 FROM admin_roles WHERE id = OLD.role_id AND is_system FOR UPDATE;
    IF FOUND AND NOT EXISTS (SELECT 1 FROM admin_role_assignments a JOIN users u ON u.id = a.user_id
         WHERE a.role_id = OLD.role_id AND a.user_id <> OLD.user_id AND u.status = 'active') THEN
      PERFORM fail('the last Super Admin cannot be removed');
    END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END $$;
--> statement-breakpoint
CREATE TRIGGER guard BEFORE UPDATE OR DELETE ON admin_roles FOR EACH ROW EXECUTE FUNCTION guard_system_role();
--> statement-breakpoint
CREATE TRIGGER guard BEFORE UPDATE OR DELETE ON admin_role_permissions FOR EACH ROW EXECUTE FUNCTION guard_system_role();
--> statement-breakpoint
CREATE TRIGGER guard BEFORE UPDATE OR DELETE ON admin_role_assignments FOR EACH ROW EXECUTE FUNCTION guard_system_role();
