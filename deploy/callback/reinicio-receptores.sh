#!/usr/bin/env bash
# Os tres receptores do Guardian voltam sozinhos depois de uma queda?
#
# Uso:  sudo ./reinicio-receptores.sh conferir     # nao altera NADA
#       sudo ./reinicio-receptores.sh instalar     # instala a guarda e sobe o que estiver parado
#       sudo ./reinicio-receptores.sh reverter     # remove a guarda que este script instalou
#
# POR QUE EXISTE. Em 02/12/2026, as 06:31:18 UTC, o PostgreSQL encerrou as conexoes abertas na VM
# com 57P01. O ToledoSapReturnWorker faltou, o StopHost do .NET derrubou o host INTEIRO - inclusive
# o endpoint HTTP das pesagens - e os TRES receptores morreram no mesmo segundo. Ficaram 31 horas
# fora do ar, e cada pesagem e cada contrato que o SAP mandou nesse periodo bateu em 502.
#
# O codigo do worker ja foi consertado: queda de banco agora reconecta em vez de derrubar o host.
# ISTO AQUI E A OUTRA METADE, e ela e necessaria por uma razao independente: o conserto cobre o que
# foi previsto. Esta guarda cobre o que nao foi.
#
# POR QUE Restart=always E NAO on-failure. Depois do StopHost o processo encerra com codigo 0 -
# "status=0/SUCCESS" no systemctl. Para o systemd foi uma parada LIMPA, e on-failure nunca
# dispararia. Foi exatamente por isso que nenhum dos tres voltou sozinho.
#
# A PARTE QUE PASSA BATIDO: o limite de partidas. Restart=always sozinho nao resolve. O padrao e
# RestartSec=100ms com StartLimitBurst=5 em StartLimitIntervalSec=10s - um banco fora do ar por um
# minuto queimaria as cinco tentativas em meio segundo e a unit entraria em "failed", parada de
# vez. Teria o mesmo desfecho de ontem, com um nome diferente. Por isso vao juntos RestartSec=5 e
# StartLimitIntervalSec=0, que desliga o limite. E preciso lembrar que StartLimit* mora em [Unit],
# nao em [Service]: escrito na secao errada, o systemd ignora e a armadilha fica de pe.
#
# NAO FIXA O NOME DO DROP-IN QUE VENCE. Estas units tem varios drop-ins e o ULTIMO por ordem
# lexical vence por chave - o motor do ACM tem um chamado "zzzzzzzzzz-..." justamente porque alguem
# disputou precedencia por nome. Este script confere o EFEITO (o Restart que o systemd resolveu) e
# nao o arquivo que escreveu. Se o efeito nao bater, ele reverte e BLOQUEIA, dizendo quem venceu.
#
# NAO PUBLICA BINARIO e nao toca em ExecStart, WorkingDirectory nem EnvironmentFile. A unica chave
# que ele escreve e o reinicio.
set -euo pipefail
set -E

MODO="${1:-}"
case "$MODO" in conferir|instalar|reverter) ;; *) echo "uso: sudo bash $0 conferir|instalar|reverter"; exit 1 ;; esac
test "$(id -u)" = 0 || { echo "BLOCKED: execute com sudo"; exit 1; }

# Unidade:porta. As tres juntas de proposito: o defeito de ontem atingiu as tres no mesmo segundo,
# e conferir uma so repetiria a surpresa de ontem - a QAS110 subiu e as outras duas ficaram.
RECEPTORES="fugates-toledo-callback:18086 fugates-callback-qas130:18088 fugates-callback-qas110:18089"

GUARDA="zz-reinicio-sempre.conf"

# A raiz das units. Existe para este script poder ser exercitado com um systemctl falso antes de
# tocar na VM; em producao nunca e passada.
RAIZ="${RAIZ:-/etc/systemd/system}"

# SAIR CALADO E PROIBIDO. Um verificador que morre no meio parece sucesso para quem le meia saida.
CONCLUIDO=0
FALHOU=""
trap 'FALHOU=$LINENO' ERR
trap '[ "$CONCLUIDO" = 1 ] || echo "
INTERROMPIDO na linha ${FALHOU:-?}, sem veredito. Isto e um defeito DESTE script: confira o estado
real com systemctl antes de concluir qualquer coisa. Me mande esta saida." >&2' EXIT

efetivo() { systemctl show -p "$2" --value "$1" 2>/dev/null || true; }

# Quem define Restart= hoje, na ordem em que o systemd carrega. Vazio = ninguem define, e o valor
# efetivo e o padrao do systemd.
quem_define_restart() {
  local unidade=$1 f
  for f in "$RAIZ"/"$unidade".service "$RAIZ"/"$unidade".service.d/*.conf; do
    [ -f "$f" ] || continue
    grep -qE '^[[:space:]]*Restart=' "$f" && echo "$f"
  done
  # Sem isto a funcao herda o status do ultimo grep: "o ultimo arquivo nao define Restart" sairia
  # como falha da funcao e acenderia o trap ERR sem haver defeito nenhum.
  return 0
}

escutando() { ss -lntH "sport = :$1" 2>/dev/null | grep -q LISTEN && echo sim || echo nao; }

PENDENTE=0

for par in $RECEPTORES; do
  UNIDADE=${par%%:*}
  PORTA=${par##*:}
  echo "=== $UNIDADE (porta $PORTA) ==="

  ATIVO=$(systemctl is-active "$UNIDADE" 2>/dev/null || true)
  echo "   estado ............. $ATIVO"
  echo "   escutando .......... $(escutando "$PORTA")"
  echo "   Restart efetivo .... $(efetivo "$UNIDADE" Restart)"
  echo "   RestartSec ......... $(efetivo "$UNIDADE" RestartUSec)"
  echo "   limite de partidas . burst $(efetivo "$UNIDADE" StartLimitBurst) em $(efetivo "$UNIDADE" StartLimitIntervalUSec)"
  echo "   drop-ins ........... $(efetivo "$UNIDADE" DropInPaths | tr ' ' '\n' | sed 's|.*/||' | paste -sd' ')"
  DEFINEM=$(quem_define_restart "$UNIDADE" | sed 's|.*/||' | paste -sd' ' || true)
  echo "   quem define Restart  ${DEFINEM:-(ninguem; vale o padrao do systemd)}"

  DIR="$RAIZ"/"$UNIDADE".service.d

  if [ "$MODO" = reverter ]; then
    if [ -f "$DIR/$GUARDA" ]; then
      rm -f "$DIR/$GUARDA"
      systemctl daemon-reload
      echo "   -- $GUARDA removido; Restart efetivo agora: $(efetivo "$UNIDADE" Restart)"
    else
      echo "   -- nada a reverter: $GUARDA nao existe"
    fi
    echo
    continue
  fi

  if [ "$(efetivo "$UNIDADE" Restart)" = always ] \
     && [ "$(efetivo "$UNIDADE" StartLimitIntervalUSec)" = 0 ]; then
    echo "   -- guarda JA de pe"
  elif [ "$MODO" = conferir ]; then
    echo "   -- guarda AUSENTE: uma queda limpa (codigo 0) deixa este receptor parado"
    PENDENTE=1
  else
    # Outro drop-in pode definir Restart e vencer pelo nome. Escrever mesmo assim e conferir o
    # efeito depois: o nome que venceria hoje e historico e pode mentir amanha.
    mkdir -p "$DIR"
    cat > "$DIR/$GUARDA" <<'CONF'
# A rede de seguranca do receptor. Instalado por deploy/callback/reinicio-receptores.sh.
#
# StartLimit* mora em [Unit] - na secao errada o systemd ignora, e sem ele o RestartSec curto
# queima o limite de partidas e a unit para de vez, com outro nome para o mesmo desfecho.
[Unit]
StartLimitIntervalSec=0

[Service]
# always e nao on-failure: depois do StopHost do .NET o processo encerra com codigo 0, e para o
# systemd isso e parada limpa. Foi o que deixou os tres receptores mortos por 31 horas em 02/12.
Restart=always
# 5s, nao os 100ms do padrao: com o banco fora do ar nao ha o que ganhar martelando.
RestartSec=5
CONF
    systemctl daemon-reload

    # O EFEITO, nao o arquivo.
    R=$(efetivo "$UNIDADE" Restart)
    L=$(efetivo "$UNIDADE" StartLimitIntervalUSec)
    if [ "$R" != always ] || [ "$L" != 0 ]; then
      rm -f "$DIR/$GUARDA"
      systemctl daemon-reload
      echo "   BLOCKED: escrevi $GUARDA e o efeito nao bateu (Restart=$R, StartLimitInterval=$L)."
      echo "            Outro drop-in vence pelo nome. Quem define Restart: ${DEFINEM:-?}"
      echo "            Revertido. Edite o drop-in vencedor em vez de criar outro nome."
      CONCLUIDO=1
      exit 1
    fi
    echo "   -- guarda instalada: Restart=always, RestartSec=5, sem limite de partidas"
  fi

  # Subir o que estiver parado. Em modo conferir, so avisa.
  if [ "$ATIVO" != active ]; then
    if [ "$MODO" = conferir ]; then
      echo "   -- PARADO: o SAP e o Guardian recebem 502 nesta porta"
      PENDENTE=1
    else
      systemctl start "$UNIDADE"
      sleep 4
      if systemctl is-active --quiet "$UNIDADE" && [ "$(escutando "$PORTA")" = sim ]; then
        echo "   -- subiu e esta escutando em 127.0.0.1:$PORTA"
      else
        echo "   BLOCKED: nao subiu, ou subiu e nao escuta em $PORTA"
        journalctl -u "$UNIDADE" --since "-2 min" --no-pager -q | tail -12 | sed 's/^/     /'
        CONCLUIDO=1
        exit 1
      fi
    fi
  fi
  echo
done

if [ "$MODO" = conferir ] && [ "$PENDENTE" = 1 ]; then
  echo "Ha pendencia acima. Para resolver:  sudo bash $0 instalar"
fi

CONCLUIDO=1
