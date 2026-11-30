# Envia para a VM os dois pacotes do QAS120 e os dois scripts que os instalam.
#
# POR QUE A CONFERENCIA CRUZADA DE SHA. Em 06/11/2026 um remetente levava o SHA esperado escrito
# dentro dele, e o pacote tinha sido reconstruido: o SHA do script nao batia com o do arquivo, e a
# publicacao instalou o PACOTE ANTIGO duas vezes, com mensagem de sucesso nas duas. O numero certo
# e o que esta no instalador - entao e dele que este script LE o esperado, em vez de ter uma copia
# propria para divergir.
#
# Uso:  .\Enviar-Servicos.ps1

[CmdletBinding()]
param(
    [string]$Destino = 'michael@192.168.17.40',
    # A CHAVE VAI EXPLICITA, e nao herdada do ambiente.
    #
    # Em 26/11/2026 este scp falhou com "Permission denied (publickey,password)" rodando num
    # terminal sem agente carregado: nao ha ~/.ssh/config nem chave id_* nesta maquina, entao o
    # scp sem -i nao tinha chave nenhuma para oferecer - ele tentou senha, leu EOF e desistiu. O
    # erro fala de permissao, o que se le como credencial recusada, e nao como ausencia de
    # credencial. Todos os outros scripts que alcancam esta VM ja passavam a chave assim.
    [string]$IdentityFile = 'C:\ProgramData\FugaTES\agentic\ssh\fugates-agentic-nt-ti-256',
    [string]$KnownHosts = 'C:\Users\TI\.ssh\known_hosts'
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

$instalador = 'instalar-servicos-qas.sh'
$pacotes = @{
    'publicacao/fugates-callback.tgz' = 'SHA_CB'
    'publicacao/fugates-motor.tgz'    = 'SHA_MT'
}

$texto = Get-Content -LiteralPath $instalador -Raw

foreach ($par in $pacotes.GetEnumerator()) {
    $arquivo = $par.Key
    $chave   = $par.Value

    if (-not (Test-Path -LiteralPath $arquivo)) { throw "Pacote ausente: $arquivo" }

    $m = [regex]::Match($texto, "(?m)^$chave='([0-9a-f]{64})'")
    if (-not $m.Success) { throw "Nao achei $chave no $instalador." }
    $esperado = $m.Groups[1].Value

    $real = (Get-FileHash -LiteralPath $arquivo -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($real -ne $esperado) {
        Write-Host ''
        Write-Host "O pacote $arquivo NAO e o que o instalador espera." -ForegroundColor Red
        Write-Host "  no $instalador ($chave): $esperado"
        Write-Host "  no arquivo ............. $real"
        Write-Host ''
        Write-Host 'Um dos dois esta velho. Reconstrua o pacote, ou corrija o SHA no instalador.'
        Write-Host 'Nada foi enviado.'
        throw "SHA divergente em $arquivo."
    }
    Write-Host ("ok  {0}  {1}..." -f $arquivo, $real.Substring(0,16))
}

Write-Host ''
Write-Host 'enviando pacotes e scripts'
# O ambiente-qas.sh VAI PRIMEIRO na lista de proposito: ele e a tabela que os instaladores leem
# com "source", e sem ele cada um recusa a partida dizendo o que falta. Esquecer de envia-lo nao
# causa estrago, mas custa um ciclo - por isso ele esta no mesmo scp, e nao num passo a parte.
foreach ($arquivo in @($IdentityFile, $KnownHosts)) {
    if (-not (Test-Path -LiteralPath $arquivo)) { throw "Pre-requisito SSH ausente: $arquivo" }
}
scp -i $IdentityFile -o "UserKnownHostsFile=$KnownHosts" `
    publicacao/fugates-callback.tgz publicacao/fugates-motor.tgz `
    ambiente-qas.sh `
    instalar-servicos-qas.sh instalar-rotas-qas.sh instalar-leitura-qas.sh instalar-mm-qas.sh instalar-acm-qas.sh instalar-release-acm-qas.sh instalar-comando-qas.sh liberar-ip-qas.sh mapear-parceiro-acm-qas.sh mapear-material-acm-qas.sh autorizar-reenvio-acm-qas.sh gerar-corpos-guardian-acm-qas.sh liberar-protocolo-sd-qas.sh conciliar-acm-qas.sh gerar-normal-options-acm.sh conferir-paridade-ambientes.sh ligar-ingresso-sap-qas.sh ligar-devolutiva-sd-qas.sh diagnosticar-contrato-qas.sh conferir-guarda-motor.sh migrar-url-retorno-sd.sh aposentar-rotas-qas.sh triar-presos-mm-qas.sh varrer-protocolos-guardian.sh conciliar-preso-mm-qas.sh "${Destino}:~/"
if ($LASTEXITCODE -ne 0) { throw "scp falhou com codigo $LASTEXITCODE." }

Write-Host ''
Write-Host 'Na VM, nesta ordem:'
Write-Host ''
Write-Host '  chmod +x ~/instalar-servicos-qas.sh ~/instalar-rotas-qas.sh ~/instalar-leitura-qas.sh ~/instalar-mm-qas.sh ~/instalar-acm-qas.sh ~/instalar-release-acm-qas.sh ~/instalar-comando-qas.sh ~/liberar-ip-qas.sh ~/mapear-parceiro-acm-qas.sh ~/mapear-material-acm-qas.sh ~/autorizar-reenvio-acm-qas.sh ~/gerar-corpos-guardian-acm-qas.sh ~/liberar-protocolo-sd-qas.sh ~/conciliar-acm-qas.sh ~/gerar-normal-options-acm.sh ~/conferir-paridade-ambientes.sh ~/ligar-ingresso-sap-qas.sh ~/ligar-devolutiva-sd-qas.sh ~/diagnosticar-contrato-qas.sh ~/migrar-url-retorno-sd.sh ~/aposentar-rotas-qas.sh ~/triar-presos-mm-qas.sh ~/varrer-protocolos-guardian.sh ~/conciliar-preso-mm-qas.sh'
Write-Host ''
Write-Host '  # 0) O MOTOR DE ACM NAO VEM PELOS PASSOS ABAIXO. Ele e a unidade'
Write-Host '  #    fugates-acm-motor-qas e roda de /opt/fugates/releases/FugaTES.ACM/<marca>/'
Write-Host '  #    runtime/host, outro lugar que o instalar-servicos-qas.sh nao toca. Publicar'
Write-Host '  #    so pelos passos abaixo deixaria o motor de ACM no binario velho.'
Write-Host '  sudo ~/instalar-release-acm-qas.sh conferir'
Write-Host '  sudo ~/instalar-release-acm-qas.sh aplicar   # extrai; ele imprime a linha do REL_QAS'
Write-Host ''
Write-Host '  # 1) nada e alterado: so mostra o que existe e as CHAVES de ambiente do DEV'
Write-Host '  sudo ~/instalar-servicos-qas.sh conferir'
Write-Host ''
Write-Host '  # 2) extrai os releases do QAS e cria os dois EnvironmentFile com <PREENCHER>'
Write-Host '  sudo ~/instalar-servicos-qas.sh preparar'
Write-Host ''
Write-Host '  # 3) VOCE preenche. A cadeia de conexao e a senha sao suas; eu nao as escrevo.'
Write-Host '  sudo nano /etc/fugates/qas120/callback.env'
Write-Host '  sudo nano /etc/fugates/qas120/motor.env'
Write-Host ''
Write-Host '  # 4) sobe as duas unidades do QAS. Recusa se o par (banco, papel), o sap-client'
Write-Host '  #    ou a rota de retorno nao forem do QAS120.'
Write-Host '  #    NAO COLE A LINHA ABAIXO: o "preparar" do passo 2 termina imprimindo o comando'
Write-Host '  #    de aplicar JA COM A MARCA. Copie aquele. Esta aqui e so a forma, e colada'
Write-Host '  #    como esta o bash recusa ("syntax error near unexpected token") - aconteceu'
Write-Host '  #    duas vezes em 07/11/2026, e cada vez custou um ciclo inteiro.'
Write-Host '  #        sudo ~/instalar-servicos-qas.sh aplicar MARCA=QAS120_<data>_<hora>Z'
Write-Host ''
Write-Host '  # 5) as rotas. O conferir mostra de onde as origens serao copiadas.'
Write-Host '  sudo ~/instalar-rotas-qas.sh conferir'
Write-Host '  sudo ~/instalar-rotas-qas.sh aplicar'
Write-Host ''
Write-Host '  ------------------------------------------------------------------'
Write-Host '  ANTES DE QUALQUER COISA, A PROVA DE QUE O QAS120 NAO MUDOU.'
Write-Host ''
Write-Host '  Os instaladores passaram a ser parametrizados por AMB em 09/11/2026. Invocados'
Write-Host '  sem AMB eles valem QAS120, e a saida do conferir TEM de ser identica a de antes.'
Write-Host '  O retrato de referencia esta em ~/base-qas120 (duas corridas iguais, byte a byte):'
Write-Host ''
Write-Host '    for f in instalar-servicos-qas.sh instalar-rotas-qas.sh instalar-leitura-qas.sh \'
Write-Host '             instalar-mm-qas.sh instalar-acm-qas.sh; do \'
Write-Host '      sudo ~/$f conferir > /tmp/$f.novo.txt 2>&1 || true; \'
Write-Host '      echo "--- $f"; diff ~/base-qas120/$f.a.txt /tmp/$f.novo.txt && echo "   identico"; \'
Write-Host '    done'
Write-Host ''
Write-Host '  AS DIFERENCAS ESPERADAS SAO AS LINHAS DE SHA dos dois pacotes no'
Write-Host '  instalar-servicos-qas.sh - uma por pacote reconstruido desde o retrato de referencia.'
Write-Host '  Qualquer outra linha e regressao.'
Write-Host ''
Write-Host '  ESTE TEXTO NAO NOMEIA MAIS A DATA NEM A CORRECAO DO PACOTE, de proposito: ele dizia'
Write-Host '  "reconstruidos em 09/11/2026" e continuou dizendo depois de duas reconstrucoes, o que'
Write-Host '  e pior do que nao dizer nada - instrucao desatualizada e lida como verdade. O que'
Write-Host '  prova o CONTEUDO de um pacote e a lista de marcas do "preparar", que e conferida'
Write-Host '  contra o binario; o que prova o ARQUIVO e o SHA que este script compara antes de'
Write-Host '  enviar. Nenhum dos dois precisa de data escrita a mao aqui.'
Write-Host ''
Write-Host '  PODE APARECER UMA TERCEIRA, no instalar-leitura-qas.sh: um bloco "AVISO: ha release'
Write-Host '  mais novo extraido". Ele entrou em 10/11/2026 e so aparece se houver, sob'
Write-Host '  FugaTES.Callback.Http, release do QAS120 mais recente que o do ExecStart do receptor.'
Write-Host '  Se aparecer, NAO e regressao: e um fato verdadeiro sobre o QAS120 que antes ficava'
Write-Host '  calado - e foi justamente calar isso que fez a leitura do QAS130 subir com o binario'
Write-Host '  anterior.'
Write-Host ''
Write-Host '  Qualquer linha que diferir e mudanca de verdade: aquele conferir e deterministico,'
Write-Host '  conferido rodando duas vezes. Se diferir, PARE e me mande o diff.'
Write-Host ''
Write-Host '  ------------------------------------------------------------------'
Write-Host '  E PARA O QAS130, o ambiente vai como ARGUMENTO:'
Write-Host ''
Write-Host '    sudo ~/instalar-servicos-qas.sh conferir AMB=QAS130'
Write-Host '    sudo ~/instalar-servicos-qas.sh preparar AMB=QAS130'
Write-Host '    sudo nano /etc/fugates/qas130/callback.env'
Write-Host '    sudo nano /etc/fugates/qas130/motor.env'
Write-Host '    #    o preparar imprime o comando de aplicar JA COM A MARCA; copie aquele'
Write-Host '    sudo ~/instalar-rotas-qas.sh   conferir AMB=QAS130'
Write-Host '    sudo ~/instalar-rotas-qas.sh   aplicar  AMB=QAS130'
Write-Host '    sudo ~/instalar-leitura-qas.sh conferir AMB=QAS130'
Write-Host '    sudo ~/instalar-leitura-qas.sh aplicar  AMB=QAS130'
Write-Host ''
Write-Host '    # o ACM precisa do release proprio (REL_QAS), como no QAS120. O instalador do'
Write-Host '    # release tambem leva AMB desde 10/11/2026: sem ele olhava a unidade do QAS120 e'
Write-Host '    # extraia uma marca com o nome errado.'
Write-Host '    sudo ~/instalar-release-acm-qas.sh conferir AMB=QAS130'
Write-Host '    sudo ~/instalar-release-acm-qas.sh aplicar  AMB=QAS130'
Write-Host '    sudo ~/instalar-acm-qas.sh conferir AMB=QAS130'
Write-Host '    #   o aplicar do ACM pede a linha com REL_QAS= que o release imprime'
Write-Host ''
Write-Host '    # o MM exige os DOIS atestados do QAS130 - os do QAS120 nao servem, e o'
Write-Host '    # script recusa sem eles, dizendo o que falta:'
Write-Host '    sudo ~/instalar-mm-qas.sh conferir AMB=QAS130'
Write-Host ''
Write-Host '  ------------------------------------------------------------------'
Write-Host '  E PARA O QAS110 (26/11/2026), a mesma forma, com AMB=QAS110:'
Write-Host ''
Write-Host '    # O BANCO VEM ANTES DE TUDO: sem fugates_qas110 os servicos sobem e recusam'
Write-Host '    # toda requisicao. Ver Enviar-Banco.ps1 e docs/AMBIENTE_QAS110.md.'
Write-Host '    sudo ~/instalar-servicos-qas.sh conferir AMB=QAS110'
Write-Host '    sudo ~/instalar-servicos-qas.sh preparar AMB=QAS110'
Write-Host '    sudo nano /etc/fugates/qas110/callback.env'
Write-Host '    sudo nano /etc/fugates/qas110/motor.env'
Write-Host '    #    o preparar imprime o comando de aplicar JA COM A MARCA; copie aquele'
Write-Host '    sudo ~/instalar-rotas-qas.sh   conferir AMB=QAS110'
Write-Host '    sudo ~/instalar-rotas-qas.sh   aplicar  AMB=QAS110'
Write-Host '    sudo ~/instalar-leitura-qas.sh conferir AMB=QAS110'
Write-Host '    sudo ~/instalar-leitura-qas.sh aplicar  AMB=QAS110'
Write-Host '    sudo ~/instalar-release-acm-qas.sh conferir AMB=QAS110'
Write-Host '    sudo ~/instalar-release-acm-qas.sh aplicar  AMB=QAS110'
Write-Host '    sudo ~/instalar-acm-qas.sh conferir AMB=QAS110'
Write-Host '    sudo ~/instalar-mm-qas.sh   conferir AMB=QAS110'
Write-Host '    sudo ~/liberar-ip-qas.sh    conferir AMB=QAS110'
Write-Host ''
Write-Host '    AS ROTAS DO QAS110 SAO AS LONGAS nos perfis, e isso e diferente dos outros' -ForegroundColor Yellow
Write-Host '    dois: o instalador cria as duas formas de cada rota, mas o que o operador'
Write-Host '    combinou com o SAP e com o Guardian em 26/11/2026 foi'
Write-Host '      http://192.168.17.40/api/v1/integracoes/sap/contratos-qas110'
Write-Host '      http://192.168.17.40/api/guardian/set26/callback/recebimento-qas110'
Write-Host '      http://192.168.17.40/api/guardian/set26/callback/venda-qas110'
Write-Host '    e as guardas comparam o caminho byte a byte. O callback.env e o atestado do ACM'
Write-Host '    tem de levar a forma LONGA, nao a curta.'
Write-Host ''
Write-Host '    O MM E O ACM RECUSAM O APLICAR sem os atestados DESTE ambiente - os do QAS120 e'
Write-Host '    do QAS130 nao servem, e e proposital. O arquivo que o motor de ACM le e'
Write-Host '    /etc/fugates/qas110/acm-motor.env, montado pelo proprio instalar-acm-qas.sh no'
Write-Host '    passo "preparar"; o deploy/qas-dev/atestados-acm-qas110.env e INVENTARIO - nenhum'
Write-Host '    script o le -, util para saber de antemao o que sera pedido. E os mapeamentos de'
Write-Host '    parceiro E DE MATERIAL sao dados deste ambiente, um a um, com o'
Write-Host '    mapear-parceiro-acm-qas.sh e o mapear-material-acm-qas.sh. Sao DOIS: o motor'
Write-Host '    exige os dois na mesma volta, e aprovar so o parceiro troca o codigo do erro.'
Write-Host ''
Write-Host '  ------------------------------------------------------------------'
Write-Host '  O SERVICO DE COMANDOS DE REENVIO, que e o que o botao "Reenviar" procura.'
Write-Host ''
Write-Host '  Ele NAO existia em ambiente de QAS: a porta 18763 estava cravada em sete lugares'
Write-Host '  do codigo e havia um servico so, o do DEV110. O desktop do QAS120 apontava para'
Write-Host '  ele por construcao. Agora QAS120 usa 18766 e QAS130 usa 18767.'
Write-Host ''
Write-Host '  Ele SOBE COM AS APROVACOES EM [] de proposito: bloqueia toda previa e todo'
Write-Host '  comando ANTES de tocar o banco, e o ganho e o botao passar a receber resposta'
Write-Host '  verdadeira em vez de silencio. Autorizar a execucao de um reenvio e outro ato.'
Write-Host ''
Write-Host '  O SID do operador Windows e obrigatorio e nao tem padrao. Pegue o seu com'
Write-Host '  "whoami /user" no PowerShell e passe em SID=.'
Write-Host ''
Write-Host '    sudo ~/instalar-comando-qas.sh conferir              # QAS120, nada e alterado'
Write-Host '    sudo ~/instalar-comando-qas.sh conferir AMB=QAS130'
Write-Host '    sudo ~/instalar-comando-qas.sh conferir AMB=QAS110  # porta 18769'
Write-Host '    #   o aplicar pede o SID; sem ele recusa dizendo como obter'
Write-Host ''
Write-Host '  ARGUMENTO, E NAO VARIAVEL, de proposito. "sudo AMB=QAS130 ~/script" depende da'
Write-Host '  politica de ambiente do sudo, que com env_reset descarta o que nao estiver'
Write-Host '  permitido - e se a variavel nao atravessar, o script instala o QAS120 em SILENCIO.'
Write-Host '  Como argumento ele nao depende de nada: vale em qualquer posicao, e e retirado da'
Write-Host '  lista antes de o script ler a acao. A variavel tambem funciona, se voce preferir.'
Write-Host ''
Write-Host '  Sem AMB nenhum, vale QAS120 - que e o que preserva o comportamento de antes.'
Write-Host ''
Write-Host ''
Write-Host '------------------------------------------------------------------'
Write-Host 'MAPEAR UM PARCEIRO NOVO NO MOTOR DE ACM (so quando faltar cadastro):' -ForegroundColor Cyan
Write-Host ''
Write-Host '  Sintoma que pede este script: o contrato chega e e entendido (ha linha em'
Write-Host '  fugates.contrato_sap_toledo_versao), mas nada e criado no Guardian e a projecao'
Write-Host '  funcional grava erro_codigo=R170_PARTNER_MAPPING_REQUIRED na etapa'
Write-Host '  R165U_PRE_SEND_BLOCKED, com erro_reprocessavel=f. Reenviar NAO resolve: o POST nem'
Write-Host '  sai, porque a guarda para antes dele.'
Write-Host ''
Write-Host '    sudo bash ~/mapear-parceiro-acm-qas.sh conferir AMB=QAS130 \'
Write-Host '         PARCEIRO=<id do SAP> EMISSOR=<codigo no Guardian> CENTRO=3011 \'
Write-Host '         EVIDENCIA=QAS130-ACM-<data>'
Write-Host '    sudo bash ~/mapear-parceiro-acm-qas.sh instalar  AMB=QAS130 ...as mesmas...'
Write-Host ''
Write-Host '  O EMISSOR E LIDO DO GUARDIAN, e nao derivado do padrao dos outros.' -ForegroundColor Yellow
Write-Host '  Deriva-lo por semelhanca (0020000104 -> 20000104) aponta o parceiro para o emissor'
Write-Host '  de OUTRO quando o padrao nao vale, e o Guardian ACEITA, porque os dois codigos'
Write-Host '  existem. O FU000004 da lista de hoje ja prova que o padrao nao e universal. Este'
Write-Host '  script confere tudo o MENOS esse numero - para ele nao existe base de comparacao.'
Write-Host ''
Write-Host '  O que ele confere, e cada guarda existe por um sintoma que se confunde com outro:'
Write-Host '    - o par parceiro+centro ja mapeado: DUAS entradas casando barram igual a ZERO;'
Write-Host '    - o emissor ja pertencente a outro parceiro: a unica pista mecanica de digito errado;'
Write-Host '    - centro fora de CentrosAcm.Permitidos: barraria antes, em R170_SCOPE_INVALID;'
Write-Host '    - valor que o Proven() do motor recusa: entra no arquivo e e ignorado em silencio;'
Write-Host '    - evidencia que nao nomeia o ambiente: atestado afirmando aprovacao de outro;'
Write-Host '    - indice ocupado: substituiria mapeamento alheio sem aviso.'
Write-Host '  Depois de instalar, ele confere no /proc/<pid>/environ do motor e espera um ciclo'
Write-Host '  completo - nao basta "o servico subiu".'
Write-Host ''
Write-Host '  Para desfazer:  sudo bash ~/mapear-parceiro-acm-qas.sh reverter AMB=QAS130'
Write-Host ''
Write-Host 'Para desfazer:'
Write-Host '  sudo ~/instalar-servicos-qas.sh reverter   # remove as unidades do QAS'
Write-Host ''
Write-Host '  E AS ROTAS? O "instalar-rotas-qas.sh reverter" NAO e um desfazer das rotas: ele faz'
Write-Host '  cat da copia por cima do arquivo INTEIRO, e leva embora tudo o que entrou nele depois'
Write-Host '  daquela copia. MEDIDO EM 30/11/2026, ao aposentar o QAS120: a copia mais recente tinha'
Write-Host '  6 rotas curtas e o arquivo no ar tinha 9 - tres por ambiente. As tres que faltavam eram'
Write-Host '  as do QAS110. Ele apagaria as rotas do QAS110, e as liberacoes de IP do liberar-ip-qas.sh'
Write-Host '  (em 07/11 quase levou o 10.200.2.19, do servidor de aplicacao do SAP, e os contratos'
Write-Host '  parariam de chegar). Use-o para voltar o arquivo no tempo, e nunca para tirar uma rota.'
Write-Host ''
Write-Host '  Para tirar as rotas de UM ambiente sem tocar nas dos outros:'
Write-Host '    sudo ~/aposentar-rotas-qas.sh conferir AMB=QAS120   # nada e alterado'
Write-Host '    sudo ~/aposentar-rotas-qas.sh remover  AMB=QAS120'
Write-Host '  Ele acha os blocos por tres sinais - nome, access_log e porta do receptor -, remove um'
Write-Host '  a um, valida com nginx -t, devolve a copia se o nginx recusar, e imprime o retrato de'
Write-Host '  antes e depois: a prova de que so as rotas daquele ambiente sairam.'
Write-Host 'Nenhum deles toca no DEV110.'
