-- FugaTES Incremento 008 Gate 008-A4
-- Tira ESCRITA de fugates.usuario de todos os papeis de aplicacao do banco corrente.
--
-- POR QUE EXISTE. O banco do QAS110 nasceu em 26/11/2026 por COPIA DE ESTRUTURA do fugates_qas130
-- (criar-banco-qas110.sh). Aquele script concede privilegio por papel com
-- "GRANT <privs> ON ALL TABLES IN SCHEMA fugates, masterdata" - e "ALL TABLES" inclui a
-- fugates.usuario, que nos tres ambientes anteriores NUNCA entrou nessa concessao: ela foi criada
-- depois, pelo postgres (gate 008-A1), e recebeu so o SELECT dos gates A2 e A3.
--
-- O RESULTADO, acusado pela validacao do A3 no mesmo dia: no fugates_qas110 o papel
-- fugates_qas110_acm_app tinha insert_nao_esperado = t e update_nao_esperado = t. Quer dizer que o
-- motor de ACM daquele ambiente podia ALTERAR a tabela de login - e, enquanto a senha estiver em
-- texto puro (ver 008-A1), reescrever a senha de qualquer operador.
--
-- Nenhum fluxo do FugaTES escreve em fugates.usuario: a tela de login so confere, em transacao
-- READ ONLY (ver DevUnifiedLoginStore). Escrita ali nao e capacidade reduzida, e capacidade que
-- nao devia existir.
--
-- E REPETIVEL E VALE NOS QUATRO BANCOS: nos tres antigos nao ha nada para revogar, e o script diz
-- isso em vez de falhar. O SELECT nao e tocado - quem lia continua lendo.
--
-- O QUE ELE NAO FAZ: nao mexe em nenhuma outra tabela. Se a copia de estrutura tiver achatado
-- outra excecao de privilegio que exista na origem, isso aparece no diff da matriz entre os dois
-- bancos, e e assunto de outro gate - este trata da tabela de login.

do $$
declare
    papel text;
    tirados int := 0;
begin
    for papel in
        select rolname from pg_roles
        where rolname like current_database() || '\_%' escape '\'
           or rolname in ('fugates_acm_hml_app','fugates_sd_app','fugates_mm_app',
                          'fugates_sap_inbound_app','fugates_dev_app','fugates_dev_read_app')
    loop
        -- So quem realmente tem escrita hoje; assim a contagem no fim diz o que MUDOU.
        if has_table_privilege(papel,'fugates.usuario','insert')
           or has_table_privilege(papel,'fugates.usuario','update')
           or has_table_privilege(papel,'fugates.usuario','delete')
           or has_table_privilege(papel,'fugates.usuario','truncate')
        then
            execute format('revoke insert, update, delete, truncate on table fugates.usuario from %I', papel);
            raise notice 'Escrita em fugates.usuario revogada de %.', papel;
            tirados := tirados + 1;
        end if;
    end loop;

    -- Sequencia da chave: sem escrita na tabela, USAGE na sequencia nao serve para nada e e a
    -- metade que sobra de um INSERT que nao pode mais acontecer.
    for papel in
        select rolname from pg_roles where rolname like current_database() || '\_%' escape '\'
    loop
        if exists (select 1 from pg_class where relname = 'usuario_codigo_usuario_seq' and relkind = 'S')
           and has_sequence_privilege(papel,'fugates.usuario_codigo_usuario_seq','usage')
        then
            execute format('revoke usage, update on sequence fugates.usuario_codigo_usuario_seq from %I', papel);
            raise notice 'Uso da sequencia de fugates.usuario revogado de %.', papel;
        end if;
    end loop;

    if tirados = 0 then
        raise notice 'Nenhum papel tinha escrita em fugates.usuario neste banco; nada a revogar.';
    end if;
end
$$;
