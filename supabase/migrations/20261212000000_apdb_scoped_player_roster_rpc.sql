-- APdB 2027: authorized player roster for documentary review, including
-- active players with NO documents. Isolated review candidate: NOT deployed.
-- Use the existing per-organization/category/team access predicate.
BEGIN;

CREATE OR REPLACE FUNCTION public.apdb_list_team_players_for_documents(p_categoria_id uuid)
RETURNS TABLE(
  id uuid,
  categoria_id uuid,
  equipo_id uuid,
  equipo_nombre text,
  nombre text,
  dni text,
  dorsal text,
  activo boolean,
  baja_solicitada boolean,
  baja_motivo text,
  baja_solicitada_por text,
  baja_solicitada_en timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR p_categoria_id IS NULL THEN
    RAISE EXCEPTION 'APDB_DOCUMENT_ACCESS_DENIED' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT
    tp.id,
    tp.categoria_id,
    tp.equipo_id,
    tp.equipo_nombre,
    tp.nombre,
    tp.dni,
    tp.dorsal,
    tp.activo,
    tp.baja_solicitada,
    tp.baja_motivo,
    tp.baja_solicitada_por,
    tp.baja_solicitada_en
  FROM public.team_players AS tp
  WHERE tp.categoria_id = p_categoria_id
    AND tp.activo = true
    AND public.apdb_document_access_allowed(
      tp.organizacion_id,
      tp.categoria_id,
      tp.equipo_id
    )
    -- Hosted Staging's historical access predicate accepts Association by
    -- organization alone. Enforce explicit documentary review here even when
    -- that older predicate is installed; never widen delegate team access.
    AND EXISTS (
      SELECT 1
      FROM public.app_users AS au
      WHERE au.auth_user_id = auth.uid()
        AND au.organizacion_id = tp.organizacion_id
        AND au.active
        AND (
          au.role = 'delegado'
          OR (
            au.role IN ('asociacion', 'admin_general')
            AND EXISTS (
              SELECT 1
              FROM public.app_user_permissions AS perm
              WHERE perm.user_id = au.id
                AND perm.organizacion_id = tp.organizacion_id
                AND perm.can_view
                AND perm.can_review_documents
                AND perm.equipo_id IS NULL
                AND (perm.torneo_id IS NULL OR perm.torneo_id = tp.torneo_id)
                AND (perm.categoria_id IS NULL OR perm.categoria_id = tp.categoria_id)
            )
          )
        )
    );
END;
$fn$;

REVOKE ALL ON FUNCTION public.apdb_list_team_players_for_documents(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.apdb_list_team_players_for_documents(uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.apdb_list_team_players_for_documents(uuid) TO authenticated;

COMMIT;
