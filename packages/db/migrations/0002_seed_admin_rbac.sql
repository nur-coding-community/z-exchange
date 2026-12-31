INSERT INTO permissions (key, description) VALUES
  ('dashboard.view',      'See summary counts'),
  ('users.view',          'View and search users'),
  ('users.suspend',       'Suspend and reactivate users'),
  ('listings.view_all',   'View listings in any status'),
  ('listings.remove',     'Remove violating listings'),
  ('images.review',       'Approve or reject flagged photos'),
  ('categories.manage',   'Create, rename, activate and deactivate categories'),
  ('reports.view',        'View user reports'),
  ('reports.resolve',     'Record report resolutions'),
  ('offers.view_reported','View negotiation history linked to a report'),
  ('exchanges.resolve',   'Handle exchange problems and cancellations'),
  ('plans.manage',        'Manage listing plans'),
  ('payments.view',       'Inspect payments'),
  ('audit.view',          'Read the audit log'),
  ('admins.manage',       'Create and disable admin accounts'),
  ('roles.manage',        'Create and edit admin roles'),
  ('roles.assign',        'Give roles to admins');
--> statement-breakpoint
INSERT INTO admin_roles (name, description, is_system) VALUES
  ('Super Admin',       'All permissions; protected', true),
  ('Content Moderator', 'Listings, photos, categories and reports', false),
  ('Support Agent',     'Users, reports and exchange problems', false),
  ('Finance Manager',   'Plans and payments', false);
--> statement-breakpoint
INSERT INTO admin_role_permissions (role_id, permission_key)
SELECT r.id, p.key FROM admin_roles r JOIN permissions p ON r.is_system
  OR (r.name = 'Content Moderator' AND p.key IN ('dashboard.view','listings.view_all','listings.remove','images.review','categories.manage','reports.view','reports.resolve'))
  OR (r.name = 'Support Agent' AND p.key IN ('dashboard.view','users.view','users.suspend','reports.view','reports.resolve','offers.view_reported','exchanges.resolve'))
  OR (r.name = 'Finance Manager' AND p.key IN ('dashboard.view','plans.manage','payments.view'));
