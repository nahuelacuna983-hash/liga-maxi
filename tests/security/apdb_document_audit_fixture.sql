-- Synthetic fixture additions for scoped document audit result acceptance.
ALTER TABLE public.app_user_permissions ADD COLUMN torneo_id uuid;
ALTER TABLE public.app_user_permissions ADD COLUMN can_review_documents boolean NOT NULL DEFAULT false;
UPDATE public.app_user_permissions p
SET torneo_id = c.torneo_id
FROM public.categorias c
WHERE c.id = p.categoria_id;
INSERT INTO public.app_user_permissions
  (user_id, organizacion_id, torneo_id, categoria_id, equipo_id, can_view, can_load_documents, can_review_documents)
VALUES
 ('50000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001',NULL,true,true,true);

CREATE TABLE public.document_audit_results (
  id uuid PRIMARY KEY, organizacion_id uuid, torneo_id uuid, categoria_id uuid,
  categoria_nombre text, equipo_nombre text, player_id uuid, player_name text,
  alcance text, planilla_arbitro text, document_type text, declared_status text,
  located_status text, validated_status text, valid_until text, audit_status text,
  risk_level text, observation text, evidence_url text, source_sheet text,
  cutoff_date date, imported_by text, imported_at timestamptz,
  created_at timestamptz DEFAULT now(), updated_at timestamptz
);
CREATE VIEW public.v_document_audit_results_admin AS SELECT * FROM public.document_audit_results;
INSERT INTO public.document_audit_results
  (id, organizacion_id, torneo_id, categoria_id, categoria_nombre, equipo_nombre, player_id, player_name,
   alcance, document_type, declared_status, located_status, validated_status, valid_until, audit_status,
   risk_level, observation, evidence_url, source_sheet, cutoff_date)
VALUES
 ('a0000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','30000000-0000-0000-0000-000000000001','+35 A','Equipo A','80000000-0000-0000-0000-000000000001','Jugador A','jugador','DNI','declarado','ubicado','validado','2027-12-31','validado','conforme','revisión sintética',NULL,'fixture',DATE '2026-12-26'),
 ('a0000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000002','+35 B','Equipo B','80000000-0000-0000-0000-000000000002','Jugador B','jugador','DNI','declarado','ubicado','validado','2027-12-31','validado','conforme','revisión sintética',NULL,'fixture',DATE '2026-12-26');
