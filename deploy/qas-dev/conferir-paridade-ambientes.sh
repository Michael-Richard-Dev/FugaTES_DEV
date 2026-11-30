#!/usr/bin/env bash
# COMPARA OS AMBIENTES ENTRE SI: unidades, releases e, sobretudo, O CONJUNTO DE CHAVES de cada
# arquivo de configuracao.
#
# SO LE. Nenhuma linha altera unidade, arquivo ou banco. Nenhum VALOR de configuracao e impresso -
# so nomes de chave, estados e contagens. Credencial nao aparece nem por acidente.
#
# POR QUE ELE EXISTE. Um ambiente novo nasce das CHAVES de outro, e o que mata e a chave que NAO
# foi herdada - ela nao da erro, da comportamento diferente, longe da causa. So em 30/11/2026, no
# QAS110, isso aconteceu tres vezes:
#
#   SapInbound__PrivateIngress__* ... nao existem no DEV; o receptor respondia 404 e 404 nao diz
#                                     qual das sete condicoes do portao faltou
#   SdInbound__DevolutivaEnabled .... idem; a rota /venda simplesmente nao era publicada
#   AcmR57__Normal__Ambiente ........ nao existe em lugar nenhum; o reenvio quebraria em
#                                     CamposAdicionaisAcm.Montar, no campo 1006
#
# As tres teriam aparecido numa comparacao de conjuntos de chaves. Nenhuma apareceria numa
# comparacao de valores, que e o que normalmente se faz.
#
# O QUE "PADRAO" SIGNIFICA AQUI: mesma ESTRUTURA, valores proprios. Dois ambientes com a mesma
# chave e valores diferentes estao certos; um ambiente SEM uma chave que os outros tem esta
# suspeito. Por isso o relatorio e de AUSENCIA, nao de divergencia.
#
# Uso:  sudo ./conferir-paridade-ambientes.sh            # os tres QAS e o DEV110
#       sudo ./conferir-paridade-ambientes.sh AMBS="QAS110 QAS130"

set -uo pipefail

AMBS="${AMBS:-}"
for _a in "$@"; do case "$_a" in AMBS=*) AMBS="${_a#AMBS=}" ;; esac; done
[ -n "$AMBS" ] || AMBS="QAS110 QAS120 QAS130"

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || { echo "Falta o $TABELA." >&2; exit 1; }
test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo (os arquivos de ambiente sao restritos)."; exit 1; }
command -v python3 >/dev/null || { echo "BLOCKED: preciso de python3."; exit 1; }

TRAB="$(mktemp -d)"; chmod 0700 "$TRAB"
trap 'rm -rf "$TRAB"' EXIT

echo "=============================================================="
echo " PARIDADE ENTRE AMBIENTES"
echo "=============================================================="
echo " Compara ESTRUTURA, nao valores. Nenhum valor e impresso."
echo

# ---------------------------------------------------------------- unidades
echo "1) AS UNIDADES DE CADA AMBIENTE"
echo
printf '   %-10s %-38s %-10s %s\n' AMBIENTE UNIDADE ESTADO RELEASE
for amb in $AMBS; do
  # Cada ambiente e lido num SUBSHELL: ambiente-qas.sh define variaveis globais, e sourcea-lo
  # duas vezes no mesmo shell deixaria valores do anterior vazando para o seguinte - que e
  # exatamente o tipo de cruzamento que este script existe para encontrar.
  (
    AMB="$amb"; . "$TABELA"
    for u in "$UNIDADE_CB" "$UNIDADE_SD" "$UNIDADE_ACM" "$UNIDADE_LEITURA" "$UNIDADE_MM" "$UNIDADE_COMANDO"; do
      estado="$(systemctl is-active "$u" 2>/dev/null || true)"
      rel="$(systemctl show "$u" -p ExecStart --value 2>/dev/null | grep -oE '[A-Z]+[0-9]*_[0-9]{8}_[0-9]{6}Z' | head -1)"
      printf '   %-10s %-38s %-10s %s\n' "$NOME" "$u" "${estado:-nao-existe}" "${rel:-}"
    done
    echo
  )
done

# O DEV110 entra pelas unidades que existem, e nao pela tabela: ele nasceu antes dela e os nomes
# nao seguem o mesmo sufixo.
echo "   DEV110, pelas unidades que existem na maquina:"
for u in fugates-callback fugates-sd-protocolo fugates-acm-motor-dev fugates-mm-purchase-orders fugates-acm-manual-retry; do
  estado="$(systemctl is-active "$u" 2>/dev/null || true)"
  printf '   %-10s %-38s %-10s\n' DEV110 "$u" "${estado:-nao-existe}"
done
echo

# ---------------------------------------------------------------- chaves
echo "2) CHAVES PRESENTES EM UNS E AUSENTES EM OUTROS"
echo
echo "   Para cada tipo de arquivo, a lista abaixo mostra as chaves que NAO existem em todos os"
echo "   ambientes que tem aquele arquivo. Chave que esta em todos nao aparece - o relatorio e"
echo "   curto de proposito, para a ausencia saltar."
echo

# Coleta: um arquivo por (tipo, ambiente), so com os NOMES das chaves.
for amb in $AMBS; do
  (
    AMB="$amb"; . "$TABELA"
    for par in callback.env:callback motor.env:motor-sd acm-motor.env:acm-motor; do
      arq="$DIR_PADRAO/${par%%:*}"; tipo="${par##*:}"
      [ -f "$arq" ] || continue
      # Nome da chave ate o "=", descartando comentario e linha vazia. Indice numerico de lista
      # vira "N": ApprovedPartnerMappings__0__Centro e __7__Centro sao a MESMA chave estrutural,
      # e compara-las como diferentes encheria o relatorio de ruido.
      grep -oE '^[A-Za-z][A-Za-z0-9_]*=' "$arq" | sed 's/=$//' \
        | sed -E 's/__[0-9]+__/__N__/g' | sort -u > "$TRAB/$tipo.$NOME.txt"
    done
    for par in mm-runtime.json:mm-runtime; do
      arq="$DIR_PADRAO/${par%%:*}"; tipo="${par##*:}"
      [ -f "$arq" ] || continue
      python3 -c '
import json,sys
def caminhos(o,p=""):
    if isinstance(o,dict):
        for k,v in o.items():
            yield from caminhos(v,p+":"+k if p else k)
    else:
        yield p
print("\n".join(sorted(set(caminhos(json.load(open(sys.argv[1],encoding="utf-8")))))))' "$arq" > "$TRAB/$tipo.$NOME.txt" 2>/dev/null || true
    done
  )
done

python3 - "$TRAB" <<'PY'
import os,sys,collections
trab=sys.argv[1]
porTipo=collections.defaultdict(dict)
for nome in sorted(os.listdir(trab)):
    if not nome.endswith(".txt"): continue
    tipo,amb,_=nome.split(".",2)
    porTipo[tipo][amb]=set(l.strip() for l in open(os.path.join(trab,nome),encoding="utf-8") if l.strip())
if not porTipo:
    print("   (nenhum arquivo de ambiente encontrado)")
for tipo,ambientes in sorted(porTipo.items()):
    nomes=sorted(ambientes)
    todas=set().union(*ambientes.values())
    comuns=set.intersection(*ambientes.values())
    print("   --- %s   (%s)   %d chaves no total, %d em todos"%(tipo,", ".join(nomes),len(todas),len(comuns)))
    faltantes=sorted(todas-comuns)
    if not faltantes:
        print("       todos os ambientes tem exatamente as mesmas chaves")
    else:
        for chave in faltantes:
            tem=[a for a in nomes if chave in ambientes[a]]
            nao=[a for a in nomes if chave not in ambientes[a]]
            print("       %-62s falta em: %s"%(chave[:62],", ".join(nao)))
    print()
PY

# ---------------------------------------------------------------- grants de coluna
echo "3) GRANTS DE COLUNA (UPDATE) DE CADA PAPEL"
echo
echo "   Grant de COLUNA nao aparece em information_schema.table_privileges - so em"
echo "   column_privileges. Um papel pode ter SELECT,INSERT identicos aos dos outros, parecer"
echo "   igual em toda comparacao normal, e nao poder gravar nada."
echo
echo "   Em 30/11/2026 foi exatamente isso. O papel MM dos TRES QAS nasceu sem o"
echo "   UPDATE(estado,http_status,protocolo_id,mensagem_segura,atualizado_em) que a"
echo "   MIGRATION_007M1 da ao do DEV110: os scripts criar-banco-* espelham privilegio por uma"
echo "   lista PLANA, que nao expressa coluna, e o QAS120 copiou do DEV, o QAS130 do QAS120 e o"
echo "   QAS110 do QAS130. O motor MM postava no Guardian e o UPDATE que gravaria o desfecho era"
echo "   recusado com 42501 DENTRO DE UM CATCH: a linha ficava para sempre com a mensagem da"
echo "   RESERVA - 'Reservado antes do POST' -, que afirma o OPOSTO do que aconteceu. Vinte"
echo "   pedidos, tres ambientes, semanas, sem um unico erro visivel."
echo
echo "   O DEV110 entra como REFERENCIA: foi ele que recebeu as migracoes."
echo

coletar_grants() { # $1=banco  $2..=logico:papel
  local banco="$1"; shift
  for par in "$@"; do
    sudo -u postgres psql -p 5433 -d "$banco" -At -c \
      "select '${par%%:*}|'||table_name||'|'||string_agg(column_name,',' order by column_name)
         from information_schema.column_privileges
        where grantee='${par##*:}' and table_schema='fugates' and privilege_type='UPDATE'
        group by table_name" 2>/dev/null
  done | sort -u
}

for amb in $AMBS; do
  (
    AMB="$amb"; . "$TABELA"
    coletar_grants "$BANCO" "acm:$PAPEL_ACM" "sd:$PAPEL_SD" "mm:$PAPEL_MM" \
                   "read:$PAPEL_LEITURA" "sap_inbound:$PAPEL_SAP_INBOUND" > "$TRAB/grants.$NOME.txt"
  )
done
coletar_grants fugates_dev acm:fugates_acm_hml_app sd:fugates_sd_app mm:fugates_mm_app \
               read:fugates_dev_read_app sap_inbound:fugates_sap_inbound_app > "$TRAB/grants.DEV110.txt"

python3 - "$TRAB" <<'PY'
import os,sys
trab=sys.argv[1];amb={}
for nome in sorted(os.listdir(trab)):
    if not nome.startswith("grants."):continue
    amb[nome.split(".",2)[1]]=set(l.strip() for l in open(os.path.join(trab,nome),encoding="utf-8") if l.strip())
amb={k:v for k,v in amb.items() if v}
if len(amb)<2:
    print("   (nao consegui ler os grants de dois ambientes - confira o acesso do postgres)")
else:
    nomes=sorted(amb);todas=set().union(*amb.values());comuns=set.intersection(*amb.values())
    print("   comparando: %s"%", ".join(nomes))
    falta=sorted(todas-comuns)
    if not falta:
        print("   todos os papeis tem os MESMOS grants de coluna")
    for g in falta:
        papel,tabela,cols=g.split("|",2)
        nao=[a for a in nomes if g not in amb[a]]
        print("       papel %-12s %-30s falta em: %s"%(papel,tabela,", ".join(nao)))
        print("          UPDATE(%s)"%cols[:96])
print()
PY


echo "=============================================================="
echo " COMO LER ISTO"
echo "=============================================================="
echo "  Chave que falta em UM ambiente so e o caso interessante: ou ela e daquele fluxo e nao"
echo "  deveria estar nos outros, ou ela nao foi herdada e vai faltar na hora errada."
echo
echo "  Chave que falta nos tres QAS e existe so no DEV costuma ser o contrario: configuracao"
echo "  de desenvolvimento que nunca deveria ter sido copiada."
echo
echo "  Na secao 3, papel que falta um grant de coluna que o DEV110 tem e o caso grave: ele"
echo "  passa em toda conferencia de privilegio de TABELA e falha so na hora de gravar, dentro"
echo "  de um catch, com a linha do banco afirmando o contrario do que aconteceu."
echo
echo "  Este relatorio NAO compara valores de proposito. Dois ambientes com a mesma chave e"
echo "  valores diferentes estao CERTOS - cada um com o seu. O que mata e a chave ausente."
