-- APdB 2027: read active documentary requirements without broad table SELECT.
-- Candidate only. Review and test on disposable PostgreSQL before any Staging migration.
BEGIN;

CREATE FUNCTION public.apdb_list_document_requirements_scoped(
  p_torneo_id uuid,
  p_categoria_id uuid
)
RETURNS TABLE (
  id uuid,
  nombre text,
  organizacion_id uuid,
  torneo_id uuid,
  categoria_id uuid,
  obligatorio boolean,
  requiere_vencimiento boolean,
  activo boolean,
  scope text,
  allows_multiple_files boolean
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, auth
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR p_torneo_id IS NULL OR p_categoria_id IS NULL THEN
    RAISE EXCEPTION 'APDB_DOCUMENT_ACCESS_DENIED' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT r.id, r.nombre, r.organizacion_id, r.torneo_id,
         r.categoria_id, r.obligatorio, r.requiere_vencimiento,
         r.activo, r.scope, r.allows_multiple_files
  FROM public.document_requirements AS r
  JOIN public.torneos AS t ON t.id = p_torneo_id
  JOIN public.categorias AS c ON c.id = p_categoria_id
                            AND c.torneo_id = t.id
  WHERE t.temporada = '2027'
    AND r.activo IS TRUE
    AND r.organizacion_id = t.organizacion_id
    AND r.torneo_id = t.id
    AND (r.categoria_id IS NULL OR r.categoria_id = c.id)
    AND EXISTS (
      SELECT 1
      FROM public.equipos AS e
      WHERE e.categoria_id = c.id
        AND public.apdb_document_access_allowed(
          r.organizacion_id, c.id, e.id
        )
        AND EXISTS (
          SELECT 1
          FROM public.app_users AS au
          WHERE au.auth_user_id = auth.uid()
            AND au.organizacion_id = r.organizacion_id
            AND au.active
            AND (
              au.role = 'delegado'
              OR (
                au.role IN ('asociacion', 'admin_general')
                AND EXISTS (
                  SELECT 1 FROM public.app_user_permissions AS perm
                  WHERE perm.user_id = au.id
                    AND perm.organizacion_id = r.organizacion_id
                    AND perm.can_view
                    AND perm.can_review_documents
                    AND perm.equipo_id IS NULL
                    AND (perm.torneo_id IS NULL OR perm.torneo_id = t.id)
                    AND (perm.categoria_id IS NULL OR perm.categoria_id = c.id)
                )
              )
            )
        )
    )
  ORDER BY r.nombre;
END;
$fn$;

REVOKE ALL ON FUNCTION public.apdb_list_document_requirements_scoped(uuid,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.apdb_list_document_requirements_scoped(uuid,uuid) FROM anon;
GRANT EXECUTE ON FUNCTION public.apdb_list_document_requirements_scoped(uuid,uuid) TO authenticated;
COMMIT;
