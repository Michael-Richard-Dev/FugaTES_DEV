#!/usr/bin/env bash
# O motor de pedidos de compra MM de UM ambiente de qualidade.
#
# E ele que alimenta o diretorio de estado dele, de onde a API privada de leitura serve a tela de
# Pedidos de Compra. Sem ele a tela conecta e diz "Snapshot MM indisponivel" - que e verdade.
#
# A CONFIGURACAO VAI EM /etc/fugates/<ambiente>/mm-runtime.json, e nao no arquivo do DEV.
#
# Ate 06/11/2026 o caminho estava fixo no Program.cs, e um segundo motor leria a configuracao do
# DEV - banco, papel e diretorio de estado - por mais que a unidade dele declarasse outra coisa.
# Pior: aquele arquivo entra na configuracao DEPOIS das variaveis de ambiente, entao a unidade do
# QAS poderia declarar fugates_qas em Environment= e gravar em fugates_dev, sem erro nenhum.
# Agora o caminho sai do par SAP do processo; este script depende dessa correcao estar publicada.
#
# AS DUAS REFERENCIAS DE AUTORIZACAO SAO SUAS, E DESTE AMBIENTE. Elas nao sao copia das do DEV:
# aquelas atestam um corte do coletor Windows que aconteceu no DEV, e repeti-las aqui seria
# afirmar uma prova que nao foi feita para o QAS. As daqui dizem o que sao - a autorizacao que o
# operador deu em 06/11/2026 para criar e ligar o MM no ambiente de teste QAS120.
#
# O CallbackUrl E DO QAS, diferente do DEV de proposito: dois ambientes devolvendo no mesmo
# endereco misturariam as devolutivas, e separar nao custa nada.
#
# Uso:  sudo CALLBACK_QAS='https://...' ./instalar-mm-qas.sh {conferir|aplicar|reverter}
set -euo pipefail

# O AMBIENTE PODE VIR COMO ARGUMENTO, e nao so como variavel - ver ambiente-qas.sh.
AMB="${AMB:-}"
_ARGS=()
for _a in "$@"; do
  case "$_a" in
    AMB=*) AMB="${_a#AMB=}" ;;
    *) _ARGS+=("$_a") ;;
  esac
done
set -- ${_ARGS[@]+"${_ARGS[@]}"}

TABELA="$(dirname "$0")/ambiente-qas.sh"
[ -f "$TABELA" ] || {
  echo "Falta o $TABELA, que define o ambiente." >&2
  echo "Ele e enviado junto com os instaladores pelo Enviar-Servicos.ps1 - copie-o para a mesma" >&2
  echo "pasta deste script. Sem ele eu nao sei qual ambiente instalar, e adivinhar seria o erro" >&2
  echo "mais caro possivel aqui." >&2
  exit 1
}
. "$TABELA"

REL_MT="${REL_MT:-/opt/fugates/releases/FugaTES.HostIntegracao}"
ENV_QAS="${ENV_QAS:-$DIR_PADRAO}"
UNIDADES="${UNIDADES:-/etc/systemd/system}"
MM_DIR="${MM_DIR:-$MM_DIR_PADRAO}"
RUNTIME="$ENV_QAS/mm-runtime.json"
# A MARCA que prova que o binario conhece o arquivo DESTE ambiente. Ela vem do caminho, e nao
# escrita: o Program.cs le MmRetryPolicyFile.ConfigPathFor, e um binario anterior a essa correcao
# so conhece o do QAS120 - instalar o QAS130 com ele faria o motor ler a configuracao do outro.
MARCA_RUNTIME="${DIR_PADRAO##*/}/mm-runtime.json"
# MmRetryPolicyFile.PolicyPathFor deste ambiente - o diretorio segue o SUF_UNIDADE, como a unidade.
CONFIG_MM="${CONFIG_MM:-/home/michael/.fugates-mm-$SUF_UNIDADE/config}"
# O NOME DA UNIDADE NAO E ESCOLHA MINHA. MmRetryPolicyFile.RuntimeDirectoryFor devolve
# "/run/credentials/<unidade>.service", e o systemd monta as credenciais em
# /run/credentials/<nome da unidade>. Qualquer outro nome faz o motor recusar com
# MM_RETRY_RUNTIME_SCOPE_REJECTED - o nome da unidade E parte do contrato.
#
# Eu havia inventado "fugates-mm-qas" sem olhar o que o codigo esperava.
UNIDADE="$UNIDADE_MM"
DEV_MM="${DEV_MM:-fugates-mm-purchase-orders}"
QAS_MT="${QAS_MT:-$UNIDADE_SD}"

SAP_QAS_URL="$SAP_URL"
SAP_QAS_CLI="$SAP_CLI"
BANCO_QAS="$BANCO"
CORTE='2026-11-01'          # igual a MmCollectionPolicy.CreationCutoff; o codigo recusa outro
INTERVALO=180               # idem

# A VALIDACAO DE MASTERDATA EXIGE UMA ASSINATURA GUARDIAN, E O GUARDIAN E UM SO PARA OS
# AMBIENTES (https://guardian.cloudprix.com.br, fixa em MmLinuxComposition). Com
# MasterdataValidationEnabled=true o motor le retry-policy.json e recusa GuardianSignatureId<=0
# (MM_RETRY_APPROVED_POLICY_REQUIRED). Copiar o arquivo do DEV faria este ambiente assinar com a
# assinatura DO DEV - protocolo de teste entrando com a identidade do outro ambiente, e isso nao
# aparece no journal: o protocolo SAI, com a identidade errada.
#
# Por isso o padrao e DESLIGADO. O ciclo continua criando protocolo no Guardian pelo caminho
# direto, so sem o portao de masterdata e sem retry. Ligue com MASTERDATA=1 quando o Guardian
# tiver uma assinatura PROPRIA deste ambiente.
MASTERDATA="${MASTERDATA:-0}"
case "$MASTERDATA" in 0|1) ;; *) echo "MASTERDATA aceita 0 ou 1."; exit 1 ;; esac

# AS DUAS REFERENCIAS DE AUTORIZACAO SAO DESTE AMBIENTE, e so o QAS120 tem padrao.
#
# Elas nao sao copia das do DEV: aquelas atestam um corte do coletor Windows que aconteceu no
# DEV, e repeti-las aqui seria afirmar uma prova que nao foi feita para o QAS. Pela MESMA razao,
# as do QAS120 nao servem ao QAS130 - o operador autorizou o MM naquele ambiente, em 06/11/2026,
# e aquilo nao diz nada sobre este.
#
# Entao: ambiente sem padrao exige que o operador as informe. O "conferir" roda sem elas, porque
# nao altera nada; o "aplicar" recusa.
case "$NOME" in
  QAS120)
    ATIVACAO="${ATIVACAO:-OPERATOR_QAS120_MM_ATIVACAO_20261106}"
    CORTE_WINDOWS="${CORTE_WINDOWS:-QAS120_SEM_COLETOR_WINDOWS_20261106}"
    ;;
  *)
    ATIVACAO="${ATIVACAO:-}"
    CORTE_WINDOWS="${CORTE_WINDOWS:-}"
    ;;
esac

if [ "${1:-}" = aplicar ] && { [ -z "$ATIVACAO" ] || [ -z "$CORTE_WINDOWS" ]; }; then
  echo "Faltam as referencias de autorizacao do $NOME." >&2
  echo >&2
  echo "Elas sao ATESTADOS SEUS, e deste ambiente. A do QAS120 diz que voce autorizou o MM" >&2
  echo "naquele ambiente em 06/11/2026 - e isso nao afirma nada sobre o $NOME. Copiar a de la" >&2
  echo "para ca seria escrever uma prova que ninguem fez." >&2
  echo >&2
  # A DATA VAI RESOLVIDA, e nao como "<data>".
  #
  # Este bloco existe para ser COLADO, e um "<data>" dentro dele nao e exemplo: e uma linha que
  # nao funciona. Pior, "<" abre redirecionamento no bash, entao o erro nem fala de data -
  # aconteceu em 10/11/2026 com outro bloco deste mesmo repositorio, e custou um ciclo.
  #
  # O dia de hoje em UTC e o padrao certo porque e quando a autorizacao esta sendo dada. Se a sua
  # referencia tiver outra data, troque o numero - a frase continua sendo sua.
  HOJE_UTC="$(date -u +%Y%m%d)"
  echo "  sudo ATIVACAO='OPERATOR_${NOME}_MM_ATIVACAO_${HOJE_UTC}' \\" >&2
  echo "       CORTE_WINDOWS='${NOME}_SEM_COLETOR_WINDOWS_${HOJE_UTC}' \\" >&2
  echo "       $0 aplicar AMB=$NOME" >&2
  echo >&2
  echo "A data acima e a de hoje em UTC ($HOJE_UTC), ja preenchida: o bloco e para colar." >&2
  exit 1
fi

[ "$(id -u)" = 0 ] || { echo "Rode com sudo."; exit 1; }

CONCLUIDO=0
FALHOU=""
set -E
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem concluir. Defeito DESTE script: me mande esta saida." >&2' EXIT

ativo() { systemctl is-active "$1" 2>/dev/null || true; }
# Um literal do .NET esta no assembly em UTF-16: "q\0a\0s\0...". Um grep de bytes ASCII NAO o
# encontra, e foi isso que fez esta guarda recusar um binario CORRETO em 06/11/2026 - a mesma
# armadilha do marcador "loteRemessa" e da porta 18764, no mesmo dia.
#
# Tirar os NUL antes transforma o UTF-16 em ASCII e nao depende de perl, strings nem python -
# nenhum dos tres e garantido nesta VM (o "strings" ja faltou aqui, e devolveu vazio em silencio).
tem_literal() { tr -d '\0' < "$1" 2>/dev/null | grep -qa "$2"; }


# O release do QAS ja instalado: o motor MM e o MESMO binario do motor SD, com outro Mode.
release_do_qas() {
  systemctl show "$QAS_MT" -p ExecStart --value 2>/dev/null \
    | sed -n "s#.*\($REL_MT/[^/ ]*\)/FugaTES.HostIntegracao.*#\1#p" | head -1
}

case "${1:-}" in

conferir)
  echo "=============================================================="
  echo " O QUE EXISTE HOJE"
  echo "=============================================================="
  printf '  %-30s %s\n' "$DEV_MM" "$(ativo "$DEV_MM")   (o do DEV, nao sera tocado)"
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  echo
  r="$(release_do_qas)"
  echo "release do QAS (o motor MM usa o mesmo binario do SD):"
  [ -n "$r" ] && echo "   $r" || echo "   NAO ACHEI - o $QAS_MT esta no ar?"
  echo
  echo "o que falta:"
  [ -f "$RUNTIME" ] && echo "   $RUNTIME ... ja existe" || echo "   $RUNTIME ... sera criado"
  [ -d "$MM_DIR" ] && echo "   $MM_DIR ... presente" || echo "   $MM_DIR ... sera criado"
  # ${V:+a}${V:-b} imprime OS DOIS quando V esta definido, e foi por isso que a URL saiu duas
  # vezes colada na tela em 07/11/2026.
  if [ -n "${CALLBACK_QAS:-}" ]; then
    echo "   CALLBACK_QAS ...................... informado: $CALLBACK_QAS"
  else
    echo "   CALLBACK_QAS ...................... NAO INFORMADO"
  fi
  echo "   MASTERDATA ........................ $MASTERDATA  ($([ "$MASTERDATA" = 1 ] && echo "validacao de masterdata LIGADA - exige o retry-policy.json do $NOME" || echo "desligada, o padrao"))"
  echo
  echo "o binario instalado ja deriva o caminho do runtime pelo ambiente?"
  if [ -n "$r" ] && tem_literal "$r/FugaTES.HostIntegracao.dll" "$MARCA_RUNTIME"; then
    echo "   sim"
  else
    echo "   NAO - este motor leria /etc/fugates/mm/runtime.json, a configuracao do DEV."
    echo "   Publique o pacote do motor com a correcao antes de aplicar."
  fi
  CONCLUIDO=1
  ;;

aplicar)
  [ -n "${CALLBACK_QAS:-}" ] || {
    echo "Informe o endereco de devolutiva do QAS:"
    echo "   sudo CALLBACK_QAS='https://...' $0 aplicar"
    echo "Ele precisa ser https, sem usuario, sem query e sem fragmento - o codigo recusa"
    echo "qualquer outra coisa com MM_CALLBACK_INVALID."
    CONCLUIDO=1; exit 1; }
  case "$CALLBACK_QAS" in
    https://*) ;;
    *) echo "O CALLBACK_QAS tem de comecar com https://. Nada foi alterado."; CONCLUIDO=1; exit 1 ;;
  esac
  case "$CALLBACK_QAS" in
    *\?*|*\#*|*@*) echo "O CALLBACK_QAS nao pode ter query, fragmento nem usuario."; CONCLUIDO=1; exit 1 ;;
  esac

  REL="$(release_do_qas)"
  [ -n "$REL" ] || { echo "Nao achei o release do $QAS_MT. Ele esta no ar?"; CONCLUIDO=1; exit 1; }

  # O BINARIO PRECISA DERIVAR O CAMINHO. Sem a correcao publicada, este motor leria o
  # runtime.json do DEV e gravaria em fugates_dev - com credencial valida e sem erro nenhum.
  if ! tem_literal "$REL/FugaTES.HostIntegracao.dll" "$MARCA_RUNTIME"; then
    echo "O binario em $REL nao conhece $RUNTIME."
    echo "Ele leria a configuracao do DEV e gravaria no banco do DEV. Publique o motor novo"
    echo "antes de aplicar. Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  echo "== o binario deriva o caminho do runtime pelo ambiente"

  U="$(systemctl show "$QAS_MT" -p User --value 2>/dev/null)"; [ -n "$U" ] || U=fugates-http
  install -d -m 0750 "$ENV_QAS"; chown root:"$U" "$ENV_QAS" 2>/dev/null || true
  install -d -m 0750 "$MM_DIR"; chown "$U":"$U" "$MM_DIR" 2>/dev/null || true

  if [ -f "$RUNTIME" ]; then
    # UM ARQUIVO PRESERVADO PODE CONTRADIZER A CHAVE, E E ELE QUE MANDA: no Program.cs o
    # AddJsonFile entra DEPOIS do AddEnvironmentVariables, e a ultima fonte vence. Em 07/11/2026
    # este runtime.json, escrito antes de MASTERDATA existir, dizia true enquanto a unidade ia
    # subir sem LoadCredential=mm-retry-policy - e o motor ficou em activating para sempre.
    atual="$(grep -oE '"MasterdataValidationEnabled"[[:space:]]*:[[:space:]]*(true|false)' "$RUNTIME" \
             | head -1 | sed 's/.*:[[:space:]]*//' || true)"
    quero="$([ "$MASTERDATA" = 1 ] && echo true || echo false)"
    if [ "$atual" != "$quero" ]; then
      echo "$RUNTIME diz MasterdataValidationEnabled=${atual:-ausente}, e MASTERDATA=$MASTERDATA pede $quero."
      echo "E ele que manda: o AddJsonFile do Program.cs entra depois das variaveis de ambiente."
      echo
      echo "Apague-o para eu reescrever com o valor da chave:"
      echo "   sudo rm $RUNTIME"
      echo
      echo "Nada foi alterado."
      CONCLUIDO=1; exit 1
    fi
    echo "== $RUNTIME ja existe e concorda com MASTERDATA=$MASTERDATA, preservado"
  else
    cat > "$RUNTIME" <<EOF
{
  "MmPurchaseOrders": {
    "Enabled": true,
    "MasterdataValidationEnabled": $([ "$MASTERDATA" = 1 ] && echo true || echo false),
    "RetryCommandsEnabled": false,
    "IntervalSeconds": $INTERVALO,
    "CreationCutoff": "$CORTE",
    "Host": "127.0.0.1",
    "Port": 5433,
    "SapOrigin": "$SAP_QAS_URL",
    "SapClient": "$SAP_QAS_CLI",
    "Database": "$BANCO_QAS",
    "Role": "$PAPEL_MM",
    "StateDirectory": "$MM_DIR",
    "CallbackUrl": "$CALLBACK_QAS",
    "ActivationReference": "$ATIVACAO",
    "WindowsCutoverReference": "$CORTE_WINDOWS",
    "WindowsCollectorDisabled": true
  }
}
EOF
    chmod 0640 "$RUNTIME"; chown root:"$U" "$RUNTIME" 2>/dev/null || true
    echo "== $RUNTIME criado"
    # Lembra que ESTE arquivo foi escrito, para a saida nao terminar dizendo "Nada foi alterado"
    # quando ele acabou de nascer. Ver o bloco das credenciais mais abaixo.
    CRIEI_RUNTIME=1
  fi

  # O PAPEL DE MM PRECISA ESTAR NO PASSFILE, como o ACM e o SD.
  if ! grep -qE "^127\.0\.0\.1:5433:$BANCO_QAS:$PAPEL_MM:" "$ENV_QAS/pg.pass" 2>/dev/null; then
    echo "O $ENV_QAS/pg.pass nao tem linha para $PAPEL_MM."
    echo "Acrescente, sem a senha ficar no historico:"
    echo "   read -rs -p 'senha: ' S && printf '127.0.0.1:5433:$BANCO_QAS:$PAPEL_MM:%s\\n' \"\$S\" | sudo tee -a $ENV_QAS/pg.pass > /dev/null; unset S"
    echo "Nada foi alterado."
    CONCLUIDO=1; exit 1
  fi
  sudo -u "$U" test -r "$ENV_QAS/pg.pass" 2>/dev/null || {
    echo "O usuario $U nao consegue ler $ENV_QAS/pg.pass - confira a travessia do diretorio."
    CONCLUIDO=1; exit 1; }
  echo "== passfile tem a linha do papel MM do QAS e o servico consegue le-la"

  # OS DOIS ARQUIVOS DE CREDENCIAL DO QAS, conferidos pela IDENTIDADE que declaram.
  #
  # O motor le a senha do banco de um JSON e confere username, database e port DENTRO dele contra
  # o que esta configurado (MM_PROVIDER_IDENTITY_REJECTED). Herdar o LoadCredential do DEV - que
  # foi o que eu fiz primeiro - entrega um arquivo que diz fugates_mm_app/fugates_dev, e a guarda
  # recusa, corretamente.
  #
  # A senha NAO e lida aqui: so os tres campos de identidade, que nao sao segredo.
  faltou=0
  exigidos="$CONFIG_MM/database.credential.json"
  if [ "$MASTERDATA" = 1 ]; then exigidos="$exigidos $CONFIG_MM/retry-policy.json"; fi
  for arq in $exigidos; do
    [ -f "$arq" ] || { echo "   ausente: $arq"; faltou=1; }
  done
  if [ "$faltou" = 0 ]; then
    for campo in "username:$PAPEL_MM" "database:$BANCO_QAS" "port:5433"; do
      k="${campo%%:*}"; v="${campo##*:}"
      lido="$(grep -oE "\"$k\"[[:space:]]*:[[:space:]]*\"?[A-Za-z0-9_]+\"?" "$CONFIG_MM/database.credential.json" \
              | head -1 | sed 's/.*:[[:space:]]*//; s/"//g' || true)"
      [ "$lido" = "$v" ] || { echo "   $CONFIG_MM/database.credential.json diz $k=\"$lido\"; o $NOME e \"$v\""; faltou=1; }
    done
  fi
  # A ASSINATURA GUARDIAN E DO AMBIENTE, E O GUARDIAN E UM SO PARA OS DOIS.
  if [ "$MASTERDATA" = 1 ] && [ "$faltou" = 0 ]; then
    id="$(grep -oE '"guardianSignatureId"[[:space:]]*:[[:space:]]*[0-9]+' "$CONFIG_MM/retry-policy.json" \
          | head -1 | sed 's/.*:[[:space:]]*//' || true)"
    case "${id:-0}" in ''|*[!0-9]*|0)
      echo "   $CONFIG_MM/retry-policy.json nao tem guardianSignatureId > 0 - o motor recusaria com MM_RETRY_APPROVED_POLICY_REQUIRED"
      faltou=1 ;;
    esac
    # A ASSINATURA GUARDIAN E UMA SO PARA TODOS OS AMBIENTES - 133289, confirmado pelo operador
    # em 30/11/2026. Ate aquele dia este bloco recusava um arquivo IDENTICO ao do DEV dizendo que
    # o QAS "assinaria com a assinatura DO DEV", e mandava pedir uma assinatura do ambiente.
    #
    # A PREMISSA ESTAVA ERRADA, e o guarda era pior que inutil: nao existe assinatura por
    # ambiente, entao um retry-policy.json minimo e CORRETO do QAS pode ser byte a byte igual ao
    # do DEV sem nada de errado - e era justamente o arquivo certo que ele recusava.
    #
    # O QUE E RISCO DE VERDADE numa copia crua do DEV sao os campos de ATESTADO. Com
    # "enabled":true o MmRetryOptions.Validate() exige operatorSid e authorizationReference, e
    # legacyEvidence carrega provas de reserva: todos afirmam, no QAS, atos praticados no DEV.
    # Sao esses que se conferem aqui, e nao a igualdade de bytes.
    if grep -qE '"enabled"[[:space:]]*:[[:space:]]*true' "$CONFIG_MM/retry-policy.json"; then
      echo "   $CONFIG_MM/retry-policy.json tem \"enabled\":true."
      echo "   Isso exige operatorSid (SID do Windows) e authorizationReference - atestados do"
      echo "   operador, que nao se copiam de outro ambiente. Para ligar SO a validacao de"
      echo "   masterdata, que e o que MASTERDATA=1 faz, use \"enabled\":false."
      faltou=1
    fi
    if grep -qE '"legacyEvidence"[[:space:]]*:[[:space:]]*\[[[:space:]]*\{' "$CONFIG_MM/retry-policy.json"; then
      echo "   $CONFIG_MM/retry-policy.json tem legacyEvidence preenchido - prova de outro ambiente."
      faltou=1
    fi
  fi
  if [ "$faltou" != 0 ]; then
    echo
    echo "Crie o que falta no QAS (os caminhos sao os que o CODIGO espera):"
    echo
    echo "   sudo install -d -m 0700 -o $U -g $U $CONFIG_MM"
    echo
    echo "   # a senha nao fica no historico:"
    echo "   read -rs -p 'senha do $PAPEL_MM: ' S && printf '{\"username\":\"$PAPEL_MM\",\"database\":\"$BANCO_QAS\",\"port\":5433,\"password\":\"%s\"}\n' \"\$S\" \\"
    echo "     | sudo tee $CONFIG_MM/database.credential.json > /dev/null; unset S"
    echo
    if [ "$MASTERDATA" = 1 ]; then
      echo "   # a politica do $NOME. A ASSINATURA GUARDIAN E UMA SO para todos os ambientes"
      echo "   # (133289, confirmado pelo operador em 30/11/2026), entao ela nao e pedida: o que"
      echo "   # NAO se copia do DEV sao os campos de ATESTADO, e e por isso que vai"
      echo "   # \"enabled\":false. Com true o MmRetryPolicyFile.ReadPolicy chama Validate(), que"
      echo "   # exige operatorSid e authorizationReference, e o motor recusaria a partida."
      echo "   # Para a validacao de masterdata o false basta - RetryCommandsEnabled fica falso."
      echo "   printf '{\"enabled\":false,\"guardianSignatureId\":133289}\n' \\"
      echo "     | sudo install -m 0400 -o $U -g $U /dev/stdin $CONFIG_MM/retry-policy.json"
      echo
    fi
    # O chmod VAI DENTRO DE UM bash -c, e nao solto depois do sudo.
    #
    # Em 30/11/2026, no QAS110, a linha "sudo chmod 0400 $CONFIG_MM/*.json" falhou com "cannot
    # access '.../*.json'". O glob e expandido pelo shell de QUEM CHAMA, antes do sudo - e o
    # diretorio acabou de ser criado 0700 de $U, que o operador nao consegue listar. Sem
    # expansao o chmod recebe a string "*.json" literal. Dentro do bash -c a expansao acontece
    # como root, que le o diretorio.
    echo "   sudo chown -R $U:$U $CONFIG_MM && sudo bash -c 'chmod 0400 $CONFIG_MM/*.json'"
    echo
    # NAO DIZER "nada foi alterado" QUANDO ALGO FOI.
    #
    # Em 30/11/2026 esta saida terminava assim duas linhas depois de "== $RUNTIME criado", e o
    # arquivo estava criado mesmo. A frase importa porque o proximo aplicar PRESERVA o runtime
    # existente: quem a lesse e voltasse com MASTERDATA=1 seria recusado por um arquivo que
    # acreditava nao existir.
    if [ "${CRIEI_RUNTIME:-0}" = 1 ]; then
      echo "O $RUNTIME FOI criado - e so ele. Nenhuma unidade foi escrita nem iniciada, e o"
      echo "proximo aplicar vai PRESERVAR esse arquivo: se precisar de outro MASTERDATA, apague-o"
      echo "antes ou o aplicar recusa por divergencia."
    else
      echo "Nada foi alterado."
    fi
    CONCLUIDO=1; exit 1
  fi
  echo "== os dois arquivos de credencial do QAS existem e declaram a identidade do $NOME"

  # A UNIDADE E A DO DEV COPIADA, com o Mode e as credenciais que ela ja declara. O texto, e nao
  # o relatorio: foi assim que o LoadCredential apareceu nos outros servicos.
  herdadas="$(systemctl cat "$DEV_MM" 2>/dev/null \
    | awk '/^\[Service\]/{d=1;next} /^\[/{d=0} d' \
    | grep -vE '^[[:space:]]*([#;]|$)' \
    | grep -vE '^[[:space:]]*(ExecStart|ExecStartPre|EnvironmentFile|WorkingDirectory|SyslogIdentifier|SetCredential|User|Group|StateDirectory|StateDirectoryMode|ReadWritePaths|Environment=HostIntegracao__Mode|Environment=MmPurchaseOrders__MasterdataValidationEnabled|Environment=MmPurchaseOrders__RetryCommandsEnabled)[[:space:]]*=' \
    | grep -v '/\.fugates-mm/')"   # os LoadCredential do DEV: o QAS tem os dele, escritos abaixo

  {
    echo "[Unit]"
    echo "Description=FugaTES - motor de pedidos de compra MM, ambiente $NOME"
    echo "After=network-online.target postgresql.service"
    echo "Wants=network-online.target"
    echo
    echo "[Service]"
    printf '%s\n' "$herdadas"
    # O DIRETORIO DE ESTADO E O DESTE AMBIENTE, e nao o que a unidade do DEV declara.
    #
    # A unidade do DEV traz StateDirectory=fugates-mm e ReadWritePaths=/var/lib/fugates-mm.
    # Copiadas, elas dariam ao motor do QAS o diretorio do DEV - e, com ProtectSystem=strict,
    # ele nao conseguiria escrever no proprio. Em 06/11/2026 foi isso que o deixou em
    # "activating" sem nunca subir.
    #
    # E a mesma armadilha do ExecStart e do WorkingDirectory, que eu ja excluia: diretiva que
    # carrega caminho do ambiente de origem nao se copia. So que estas duas eu nao tinha visto -
    # de novo, a lista do que excluir era o que eu tinha lembrado.
    # As credenciais do QAS, nos caminhos que o PROPRIO CODIGO define:
    # MmRetryPolicyFile.PolicyPathFor e DatabasePathFor deste ambiente.
    echo "LoadCredential=carrier-hml-postgres-password:$CONFIG_MM/database.credential.json"
    # LoadCredential de arquivo inexistente faz o systemd RECUSAR a partida da unidade.
    if [ "$MASTERDATA" = 1 ]; then echo "LoadCredential=mm-retry-policy:$CONFIG_MM/retry-policy.json"; fi
    echo "StateDirectory=$(basename "$MM_DIR")"
    echo "StateDirectoryMode=0700"
    echo "ReadWritePaths=$MM_DIR"
    echo "Environment=HostIntegracao__Mode=MmPurchaseOrders"
    echo "Environment=Sap__BaseUrl=$SAP_QAS_URL"
    echo "Environment=Sap__SapClient=$SAP_QAS_CLI"
    echo "User=$U"
    echo "Group=$U"
    echo "WorkingDirectory=$REL"
    echo "ExecStartPre=/usr/bin/test -r $RUNTIME"
    echo "ExecStart=/usr/bin/dotnet $REL/FugaTES.HostIntegracao.dll"
    echo "SyslogIdentifier=fugates-mm-$SUF_ROTA"
    echo
    echo "[Install]"
    echo "WantedBy=multi-user.target"
  } > "$UNIDADES/$UNIDADE.service"
  chmod 0644 "$UNIDADES/$UNIDADE.service"

  # O Sap__BaseUrl TEM de estar na unidade: e dele que sai o caminho do runtime.json. Sem ele o
  # motor cairia no DEV110 por omissao - e leria a configuracao do DEV.
  grep -q "^Environment=Sap__BaseUrl=$SAP_QAS_URL\$" "$UNIDADES/$UNIDADE.service" || {
    echo "A unidade ficou sem Sap__BaseUrl do QAS - ela leria a configuracao do DEV."
    CONCLUIDO=1; exit 1; }

  echo "== unidade escrita, para voce conferir:"

  # NENHUMA DIRETIVA DA UNIDADE DO QAS PODE CITAR UM CAMINHO DO DEV.
  #
  # A copia por texto traz tudo - e e isso que a torna fiel -, mas diretiva que carrega caminho
  # do ambiente de origem precisa ser trocada, nao herdada. Em 06/11/2026 escaparam duas:
  # StateDirectory e ReadWritePaths, as duas apontando /var/lib/fugates-mm.
  #
  # Esta conferencia procura o que sobrou, em vez de eu confiar na minha lista de exclusao -
  # que ja falhou duas vezes hoje por ser lembrança, e nao derivacao.
  restos="$(grep -nE '/var/lib/fugates-mm([^-]|$)|/etc/fugates/mm/|fugates_dev|fugates_mm_app' \
            "$UNIDADES/$UNIDADE.service" || true)"
  if [ -n "$restos" ]; then
    echo "A unidade do QAS ficou com caminho ou papel do DEV:"
    printf '%s\n' "$restos" | sed 's/^/   /'
    echo "Nada sobe assim. Me mande estas linhas: e defeito do script."
    CONCLUIDO=1; exit 1
  fi
  echo "== a unidade do QAS nao cita caminho nem papel do DEV"
  sed 's/^/      /' "$UNIDADES/$UNIDADE.service"

  systemctl daemon-reload
  systemctl enable "$UNIDADE" >/dev/null 2>&1 || true
  systemctl restart "$UNIDADE" || echo "   o systemd recusou subir $UNIDADE"
  sleep 6

  echo
  echo "== estado"
  printf '  %-30s %s\n' "$UNIDADE" "$(ativo "$UNIDADE")"
  printf '  %-30s %s\n' "$DEV_MM" "$(ativo "$DEV_MM")   (o do DEV)"
  echo
  echo "== o snapshot do QAS foi escrito?"
  if [ -n "$(ls -A "$MM_DIR" 2>/dev/null)" ]; then
    ls -l "$MM_DIR" | sed 's/^/   /'
  else
    echo "   ainda vazio. O primeiro ciclo leva ate $((INTERVALO/60)) minutos; veja o journal:"
    echo "      sudo journalctl -u $UNIDADE -n 30 --no-pager"
  fi
  [ "$(ativo "$UNIDADE")" = active ] || {
    echo "O $UNIDADE nao esta ativo:  sudo journalctl -u $UNIDADE -n 40 --no-pager"
    CONCLUIDO=1; exit 1; }
  echo
  echo "Pronto. A tela de Pedidos de Compra do desktop do QAS deve sair de"
  echo "\"Snapshot MM indisponivel\" apos o primeiro ciclo."
  CONCLUIDO=1
  ;;

reverter)
  printf 'Isto para e remove o motor MM do %s. Escreva: REVERTER MM\n> ' "$NOME"
  read -r r
  [ "$r" = "REVERTER MM" ] || { echo "Nada foi alterado."; CONCLUIDO=1; exit 1; }
  systemctl disable --now "$UNIDADE" >/dev/null 2>&1 || true
  rm -f "$UNIDADES/$UNIDADE.service"
  systemctl daemon-reload
  echo "Unidade removida. O $RUNTIME e o $MM_DIR ficaram - apague a mao se quiser."
  CONCLUIDO=1
  ;;

*)
  echo "Uso: sudo CALLBACK_QAS='https://...' $0 {conferir|aplicar|reverter}"
  CONCLUIDO=1; exit 1
  ;;
esac
