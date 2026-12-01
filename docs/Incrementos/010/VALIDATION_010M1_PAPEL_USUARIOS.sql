-- 010M1 - validacao. Rode em cada banco DEPOIS da migracao. Nao altera nada.
--
-- Ela confere PRIVILEGIO, e nao a existencia do papel: papel criado sem grant entra e nao faz
-- nada, com erro 42501 que fala de permissao e manda procurar defeito na tela. E confere a
-- AUSENCIA do delete, que e parte do desenho e nao sobra.

\set ON_ERROR_STOP on

do $$
declare
  v_banco text := current_database();
  v_papel text;
  v_sel boolean; v_ins boolean; v_upd boolean; v_del boolean;
  v_usa boolean; v_con boolean;
begin
  v_papel := case v_banco
    when 'fugates_dev'    then 'fugates_usuario_app'
    when 'fugates_qas'    then 'fugates_qas_usuario_app'
    when 'fugates_qas130' then 'fugates_qas130_usuario_app'
    when 'fugates_qas110' then 'fugates_qas110_usuario_app'
    else null
  end;
  if v_papel is null then
    raise exception 'Banco % nao esta na lista da 010M1.', v_banco;
  end if;

  if not exists (select 1 from pg_roles where rolname = v_papel) then
    raise exception 'FALHOU: o papel % nao existe em %.', v_papel, v_banco;
  end if;

  if not exists (select 1 from pg_roles where rolname = v_papel and rolcanlogin) then
    raise exception 'FALHOU: % existe mas e NOLOGIN - a estacao nao conseguiria conectar.', v_papel;
  end if;

  v_con := has_database_privilege(v_papel, v_banco, 'connect');
  v_usa := has_schema_privilege(v_papel, 'fugates', 'usage');
  v_sel := has_table_privilege(v_papel, 'fugates.usuario', 'select');
  v_ins := has_table_privilege(v_papel, 'fugates.usuario', 'insert');
  v_upd := has_table_privilege(v_papel, 'fugates.usuario', 'update');
  v_del := has_table_privilege(v_papel, 'fugates.usuario', 'delete');

  if not v_con then raise exception 'FALHOU: % sem CONNECT em %.', v_papel, v_banco; end if;
  if not v_usa then raise exception 'FALHOU: % sem USAGE no schema fugates.', v_papel; end if;
  if not v_sel then raise exception 'FALHOU: % sem SELECT em fugates.usuario.', v_papel; end if;
  if not v_ins then raise exception 'FALHOU: % sem INSERT em fugates.usuario.', v_papel; end if;
  if not v_upd then raise exception 'FALHOU: % sem UPDATE em fugates.usuario.', v_papel; end if;

  -- A AUSENCIA TAMBEM E CONFERIDA. Se alguem conceder DELETE depois, esta linha avisa - em vez
  -- de o privilegio extra passar despercebido ate alguem apagar um usuario pela tela.
  if v_del then
    raise exception 'FALHOU: % tem DELETE em fugates.usuario, e nao deveria. Revogue.', v_papel;
  end if;

  raise notice 'OK em %: % le e grava fugates.usuario, e NAO apaga.', v_banco, v_papel;
end $$;
