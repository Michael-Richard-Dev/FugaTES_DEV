#!/usr/bin/env bash
# Migracao 007S8 - a rota de retorno do SD pode ser http PARA A REDE INTERNA.
#
# POR QUE ISTO EXISTE, e vale ler antes de rodar.
#
# A tabela fugates.protocolo_sd_ordem_venda nasceu (007S1) com:
#     check (url_retorno like 'https://%')
#
# Em 07/11/2026, por decisao do operador, o CODIGO passou a aceitar http: a rota de retorno real
# e o nginx interno da VM (http://192.168.17.40/venda-qas120), que nao tem TLS. Tres lugares foram
# afrouxados - MapeadorProtocoloSd, RotasRetornoSd e o instalador - e o BANCO NAO.
#
# Consequencia, medida: o motor do QAS120 lia a ordem, montava o protocolo certo (inclusive o
# campo 1006 = QAS120), RESERVAVA a linha - e a reserva e a primeira escrita - e levava 23514.
# O CriadorProtocoloSd guarda apenas o NOME do tipo da excecao nesse ponto, entao o motor dizia
# "nada enviado" e seguia. Nenhum protocolo nasceu pelo motor em dia nenhum. A unica linha da
# tabela, 13/10, veio do desktop, que ainda mandava a url https do webhook.site.
#
# A REGRA NOVA E A MESMA DO CODIGO, e isso e o ponto: http SO para endereco LITERAL da rede
# interna (10/8, 172.16/12, 192.168/16, 127/8), com porta opcional. Nome de host nao passa, nem um
# que se pareca com endereco privado ("http://192.168.1.1.exemplo.com"). Espelha
# RotasRetornoSd.EhHttpDaRedeInterna. Se mudar uma, mude a outra: foi a divergencia entre as duas
# que custou o dia.
#
# Diferenca conhecida e aceita: a regra do banco nao confere se cada octeto cabe em 0-255, e a do
# codigo confere (o Uri recusa a quadra invalida antes). Endereco impossivel nao e configuravel
# nem resolve; fechar isso no regex custaria legibilidade sem fechar risco.
#
# O BANCO E O DO QAS120 por padrao. Para tocar o DEV110 e preciso dizer o nome dele:
#     sudo BANCO=fugates_dev ./migrar-url-retorno-sd.sh aplicar
# O DEV110 ainda aponta para o webhook.site (https), entao la isto e so permissivo - nada quebra,
# e nada passa a funcionar sozinho.
#
# Uso:  sudo ./migrar-url-retorno-sd.sh {conferir|diagnosticar|ensaio|aplicar|validar|reverter}
set -euo pipefail

PORTA="${PORTA:-5433}"
BANCO="${BANCO:-fugates_qas}"
ACAO="${1:-conferir}"

case "$BANCO" in
  fugates_qas) DONO="${DONO:-fugates_qas_owner}"; PAPEL_APP='fugates_qas_sd_app' ;;
  fugates_dev) DONO="${DONO:-fugates_dev_owner}"; PAPEL_APP='fugates_dev_app' ;;
  *) echo "BANCO=$BANCO nao e fugates_qas nem fugates_dev. Nada foi feito."; exit 1 ;;
esac

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

TABELA='fugates.protocolo_sd_ordem_venda'
VELHA='ck_protocolo_sd_ordem_venda_url_https'
NOVA='ck_protocolo_sd_ordem_venda_url_retorno'

pg()   { sudo -u postgres psql -p "$PORTA" -d "$BANCO" -w -X -v ON_ERROR_STOP=1 "$@"; }
pg_q() { sudo -u postgres psql -p "$PORTA" -d "$BANCO" -w -X -At -v ON_ERROR_STOP=1 -c "$1"; }

definicao() {
  pg_q "select pg_get_constraintdef(oid) from pg_constraint where conrelid = '$TABELA'::regclass and conname = '$1'"
}

# O regex vai no SQL e no comentario da restricao: quem ler a tabela daqui a um ano ve a regra e o
# motivo dela sem precisar deste arquivo.
REGEX='^http://(127\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|192\.168\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3})(:[0-9]{1,5})?(/|$)'
BOA="url_retorno like 'https://%' or url_retorno ~* '$REGEX'"

sql_migracao() {
  cat <<FIM_SQL
set role $DONO;

alter table $TABELA drop constraint if exists $VELHA;
alter table $TABELA drop constraint if exists $NOVA;

-- https sempre; http SO para endereco literal da rede interna. Mesma regra de
-- RotasRetornoSd.EhHttpDaRedeInterna no codigo.
alter table $TABELA add constraint $NOVA check ($BOA);

comment on constraint $NOVA on $TABELA is
  'A rota de retorno leva dado de pesagem: https para qualquer destino, http apenas para endereco literal da rede interna (10/8, 172.16/12, 192.168/16, 127/8), porque o nginx interno da VM nao tem TLS. Espelha RotasRetornoSd.EhHttpDaRedeInterna - alterar uma exige alterar a outra.';

reset role;
FIM_SQL
}

# Prova funcional, e ela PODE FALHAR: a rota interna real tem de entrar, e http externo tem de ser
# recusado. Tudo dentro de uma transacao desfeita - nenhuma linha fica na tabela.
sql_prova() {
  cat <<'FIM_PROVA'
do $$
declare
  aceitou_interno boolean := false;
  recusou_externo boolean := false;
begin
  begin
    insert into fugates.protocolo_sd_ordem_venda
      (id, chave_natural, ordem_venda, linha_ordem, centro, codigo_item_guardian,
       codigo_emissor_guardian, protocolo_id, estado, http_status, payload_sha256,
       url_retorno, criado_em, atualizado_em)
    values (gen_random_uuid(), '999999998/10', '999999998', '10', '3011', '7000000',
            '20000184', null, 'DESFECHO_DESCONHECIDO', 0, repeat('A', 64),
            'http://192.168.17.40/venda-qas120', now(), now());
    aceitou_interno := true;
  exception when check_violation then aceitou_interno := false;
  end;

  begin
    insert into fugates.protocolo_sd_ordem_venda
      (id, chave_natural, ordem_venda, linha_ordem, centro, codigo_item_guardian,
       codigo_emissor_guardian, protocolo_id, estado, http_status, payload_sha256,
       url_retorno, criado_em, atualizado_em)
    values (gen_random_uuid(), '999999997/10', '999999997', '10', '3011', '7000000',
            '20000184', null, 'DESFECHO_DESCONHECIDO', 0, repeat('A', 64),
            'http://exemplo.com.br/venda-qas120', now(), now());
    recusou_externo := false;
  exception when check_violation then recusou_externo := true;
  end;

  if not aceitou_interno then
    raise exception 'PROVA_FALHOU: a restricao recusou a rota interna real. O motor continuaria sem enviar.';
  end if;
  if not recusou_externo then
    raise exception 'PROVA_FALHOU: a restricao aceitou http para host externo.';
  end if;
  raise notice 'prova ok: rota interna aceita, http externo recusado';
end $$;
FIM_PROVA
}

echo "banco ...... $BANCO (porta $PORTA), dono $DONO"
echo "tabela ..... $TABELA"
echo

case "$ACAO" in
  conferir)
    echo "== restricao de hoje"
    v="$(definicao "$VELHA" || true)"
    n="$(definicao "$NOVA" || true)"
    echo "   $VELHA ... ${v:-nao existe}"
    echo "   $NOVA ... ${n:-nao existe}"
    echo
    echo "== o que esta gravado hoje"
    pg -c "select chave_natural, estado, url_retorno from $TABELA order by criado_em"
    echo "== linhas que a restricao NOVA recusaria (tem de ser zero para aplicar)"
    pg -c "select count(*) as recusadas from $TABELA where not ($BOA)"
    echo "== o papel do motor pode inserir?"
    pg -c "select has_table_privilege('$PAPEL_APP','$TABELA','INSERT') as insert_ok, has_table_privilege('$PAPEL_APP','$TABELA','UPDATE') as update_ok, has_table_privilege('$PAPEL_APP','$TABELA','DELETE') as delete_deve_ser_false"
    ;;

  diagnosticar)
    # POR QUE ESTA ACAO EXISTE. A prova da migracao rodava como postgres, superusuario, e com
    # centro '3011' - nao exercitava nem o privilegio do papel do motor nem os valores da linha
    # real. Ela passou, e o motor continuou falhando: prova que nao reproduz o caminho real nao
    # prova nada. Aqui o insert vai COMO O PAPEL DO MOTOR e com os valores de 14/10.
    #
    # Nada e afirmado: cada tentativa imprime o SQLSTATE e a mensagem que o banco devolveu, e
    # tudo acontece dentro de uma transacao desfeita.
    echo "== TODAS as restricoes da tabela VIVA, e nao as do repositorio"
    pg -c "select conname, pg_get_constraintdef(oid) as definicao from pg_constraint where conrelid = '$TABELA'::regclass and contype = 'c' order by conname"
    echo "== privilegios por COLUNA, se houver (vazio = so os de tabela valem)"
    pg -c "select grantee, column_name, privilege_type from information_schema.column_privileges where table_schema = 'fugates' and table_name = 'protocolo_sd_ordem_venda' and grantee = '$PAPEL_APP' and privilege_type = 'INSERT' limit 5"
    echo "== tentando inserir COMO $PAPEL_APP, com variantes"
    pg -f - <<FIM_DIAG
begin;
set role $PAPEL_APP;
select current_user as papel_em_uso;
do \$\$
declare
  r record;
begin
  for r in select * from (values
      ('centro 3011',            '999999901', '3011', repeat('A',64), 'http://192.168.17.40/venda-qas120'),
      ('centro 3008 (o de 14/10)','999999902', '3008', repeat('A',64), 'http://192.168.17.40/venda-qas120'),
      ('sha em minusculo',       '999999903', '3008', repeat('a',64), 'http://192.168.17.40/venda-qas120'),
      ('estado CRIADO sem id',   '999999904', '3008', repeat('A',64), 'http://192.168.17.40/venda-qas120')
    ) as v(nome, ordem, centro, sha, url)
  loop
    begin
      insert into fugates.protocolo_sd_ordem_venda
        (id, chave_natural, ordem_venda, linha_ordem, centro, codigo_item_guardian,
         codigo_emissor_guardian, protocolo_id, estado, http_status, payload_sha256,
         url_retorno, criado_em, atualizado_em)
      values (gen_random_uuid(), r.ordem || '/10', r.ordem, '10', r.centro, '7000000',
              '20000184', null,
              case when r.nome like 'estado CRIADO%' then 'CRIADO' else 'DESFECHO_DESCONHECIDO' end,
              0, r.sha, r.url, now(), now());
      raise notice '%  ACEITOU', rpad(r.nome, 26);
    exception when others then
      raise notice '%  % - %', rpad(r.nome, 26), sqlstate, sqlerrm;
    end;
  end loop;
end \$\$;
reset role;
rollback;
FIM_DIAG
    echo
    echo "A variante que falhar nomeia a causa. Nada ficou na tabela."
    ;;

  ensaio)
    echo "== rodando a migracao e DESFAZENDO (prova que ela roda e que a prova passa)"
    { echo 'begin;'; sql_migracao; sql_prova; echo 'rollback;'; } | pg -f -
    echo
    echo "Ensaio concluido. NADA foi alterado."
    ;;

  aplicar)
    # Recusar ANTES de mexer: se alguma linha ja gravada violaria a regra nova, o add constraint
    # falharia no meio, e e melhor nomear a linha do que mostrar o erro cru do Postgres.
    ruins="$(pg_q "select count(*) from $TABELA where not ($BOA)")"
    if [ "$ruins" != 0 ]; then
      echo "FALHOU: $ruins linha(s) gravada(s) violariam a regra nova. Nada foi alterado."
      pg -c "select chave_natural, url_retorno from $TABELA where not ($BOA)"
      exit 1
    fi

    echo "== trocando a restricao"
    { echo 'begin;'; sql_migracao; echo 'commit;'; } | pg -f -

    echo "== conferindo o catalogo"
    n="$(definicao "$NOVA" || true)"
    v="$(definicao "$VELHA" || true)"
    [ -n "$n" ] || { echo "FALHOU: $NOVA nao esta no catalogo."; exit 1; }
    [ -z "$v" ] || { echo "FALHOU: $VELHA ainda existe - as duas juntas recusam http."; exit 1; }
    echo "   $n"

    echo "== prova funcional"
    { echo 'begin;'; sql_prova; echo 'rollback;'; } | pg -f -

    echo
    echo "Pronto. A rota interna entra, e http para fora continua recusado."
    echo "O motor SD consegue reservar na proxima volta (ate 3 minutos)."
    ;;

  validar)
    echo "== restricao"
    pg -c "select conname, pg_get_constraintdef(oid) as definicao, obj_description(oid, 'pg_constraint') as motivo from pg_constraint where conrelid = '$TABELA'::regclass and conname like 'ck_%url%'"
    echo "== prova funcional"
    { echo 'begin;'; sql_prova; echo 'rollback;'; } | pg -f -
    ;;

  reverter)
    echo "Isto devolve a exigencia de https. Se houver linha com http gravada, o Postgres recusa"
    echo "a volta - e e assim que tem de ser: a linha existente nao mentiria."
    printf 'Escreva REVERTER para confirmar: '
    read -r resposta
    [ "$resposta" = REVERTER ] || { echo "Nada foi feito."; exit 1; }
    pg <<FIM_VOLTA
begin;
set role $DONO;
alter table $TABELA drop constraint if exists $NOVA;
alter table $TABELA add constraint $VELHA check (url_retorno like 'https://%');
reset role;
commit;
FIM_VOLTA
    echo "Revertido: $(definicao "$VELHA")"
    ;;

  *) echo "Acao desconhecida: $ACAO"; exit 1 ;;
esac
