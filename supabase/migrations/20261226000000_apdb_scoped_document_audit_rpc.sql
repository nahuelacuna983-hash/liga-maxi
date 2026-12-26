-- APdB 2027 · Scoped read access for Association document audit results.
-- No direct grants to the owner-owned view or source table.
BEGIN;

-- Review outcomes are not exposed through the owner-owned admin view.
CREATE OR REPLACE FUNCTION public.apdb_list_document_audit_results_scoped(p_categoria_id uuid)
RETURNS TABLE (
  id uuid, categoria_id uuid, categoria_nombre text, equipo_nombre text, player_name text,
  alcance text, planilla_arbitro text, document_type text, declared_status text,
  located_status text, validated_status text, valid_until text, audit_status text,
  risk_level text, risk_order integer, observation text, evidence_url text,
  source_sheet text, cutoff_date date, created_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $fn$
DECLARE
  actor public.app_users%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR p_categoria_id IS NULL THEN
    RAISE EXCEPTION 'APDB_DOCUMENT_REVIEW_DENIED' USING ERRCODE = '42501';
  END IF;
  SELECT u.* INTO actor
  FROM public.app_users u
  WHERE u.auth_user_id = auth.uid() AND u.active;
  IF actor.id IS NULL OR actor.role NOT IN ('asociacion', 'admin_general') THEN
    RAISE EXCEPTION 'APDB_DOCUMENT_REVIEW_DENIED' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.app_user_permissions p
    JOIN public.categorias c ON c.id = p_categoria_id
    JOIN public.torneos t ON t.id = c.torneo_id
    WHERE p.user_id = actor.id
      AND p.organizacion_id = actor.organizacion_id
      AND (p.torneo_id IS NULL OR p.torneo_id = t.id)
      AND (p.categoria_id IS NULL OR p.categoria_id = c.id)
      AND p.equipo_id IS NULL
      AND p.can_review_documents
      AND t.organizacion_id = actor.organizacion_id
  ) THEN
    RAISE EXCEPTION 'APDB_DOCUMENT_REVIEW_DENIED' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  SELECT dar.id, dar.categoria_id, COALESCE(c.nombre, dar.categoria_nombre),
         dar.equipo_nombre, COALESCE(tp.nombre, dar.player_name),
         dar.alcance, dar.planilla_arbitro, dar.document_type, dar.declared_status,
         dar.located_status, dar.validated_status, dar.valid_until, dar.audit_status,
         dar.risk_level,
         CASE
           WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%critica%'
             OR lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%crítica%' THEN 1
           WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%alta%' THEN 2
           WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%media%' THEN 3
           WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%validado%'
             OR lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%conforme%' THEN 9
           ELSE 5
         END::integer,
         dar.observation, dar.evidence_url, dar.source_sheet, dar.cutoff_date, dar.created_at
  FROM public.document_audit_results dar
  JOIN public.categorias c ON c.id = dar.categoria_id
  JOIN public.torneos t ON t.id = c.torneo_id
  LEFT JOIN public.team_players tp ON tp.id = dar.player_id
  WHERE dar.categoria_id = p_categoria_id
    AND dar.organizacion_id = actor.organizacion_id
    AND t.organizacion_id = actor.organizacion_id
  ORDER BY
    CASE
      WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%critica%'
        OR lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%crítica%' THEN 1
      WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%alta%' THEN 2
      WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%media%' THEN 3
      WHEN lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%validado%'
        OR lower(COALESCE(dar.risk_level, dar.audit_status, '')) LIKE '%conforme%' THEN 9
      ELSE 5
    END,
    dar.equipo_nombre, COALESCE(tp.nombre, dar.player_name);
END;
$fn$;

REVOKE ALL ON FUNCTION public.apdb_list_document_audit_results_scoped(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.apdb_list_document_audit_results_scoped(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.apdb_list_document_audit_results_scoped(uuid) TO authenticated;
ALTER VIEW public.v_document_audit_results_admin SET (security_invoker = true);
REVOKE ALL ON TABLE public.v_document_audit_results_admin FROM PUBLIC;
REVOKE ALL ON TABLE public.v_document_audit_results_admin FROM anon;
REVOKE ALL ON TABLE public.v_document_audit_results_admin FROM authenticated;

COMMIT;
