-- FugaTES Incremento 008 Gate 008-A2
-- Concede leitura de fugates.usuario ao papel de leitura do proprio banco.
--
-- POR QUE EXISTE: a tabela foi criada por postgres no gate 008-A1, entao nenhum papel de
-- aplicacao tinha privilegio nela — fugates_dev_read_app respondia "permission denied for table
-- usuario". Sem esta concessao a futura tela de login nao consegue consultar ninguem.
--
-- O papel e derivado do banco corrente, e o mesmo nome em todos: fugates_dev -> fugates_dev_read_app,
-- fugates_qas -> fugates_qas_read_app, fugates_qas130 -> fugates_qas130_read_app. Assim o script e
-- um so para os tres bancos e nao depende de alguem lembrar qual papel vai em qual lugar.
--
-- ATENCAO: enquanto a senha estiver em texto puro (ver 008-A1), conceder leitura desta tabela
-- significa que quem le pela API privada le as senhas. Some junto com a coluna senha_texto.

do $$
declare
    papel text := current_database() || '_read_app';
begin
    if not exists (select 1 from pg_roles where rolname = papel) then
        raise notice 'Papel % nao existe neste banco; nada concedido.', papel;
        return;
    end if;

    execute format('grant usage on schema fugates to %I', papel);
    execute format('grant select on table fugates.usuario to %I', papel);
    raise notice 'Leitura de fugates.usuario concedida a %.', papel;
end
$$;
