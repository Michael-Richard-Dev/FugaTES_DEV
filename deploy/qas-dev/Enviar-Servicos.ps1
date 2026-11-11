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
param([string]$Destino = 'michael@192.168.17.40')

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
scp publicacao/fugates-callback.tgz publicacao/fugates-motor.tgz `
    ambiente-qas.sh `
    instalar-servicos-qas.sh instalar-rotas-qas.sh instalar-leitura-qas.sh instalar-mm-qas.sh instalar-acm-qas.sh instalar-release-acm-qas.sh instalar-comando-qas.sh liberar-ip-qas.sh conferir-guarda-motor.sh migrar-url-retorno-sd.sh "${Destino}:~/"
if ($LASTEXITCODE -ne 0) { throw "scp falhou com codigo $LASTEXITCODE." }

Write-Host ''
Write-Host 'Na VM, nesta ordem:'
Write-Host ''
Write-Host '  chmod +x ~/instalar-servicos-qas.sh ~/instalar-rotas-qas.sh ~/instalar-leitura-qas.sh ~/instalar-mm-qas.sh ~/instalar-acm-qas.sh ~/instalar-release-acm-qas.sh ~/instalar-comando-qas.sh ~/liberar-ip-qas.sh ~/migrar-url-retorno-sd.sh'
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
Write-Host 'Para desfazer, em qualquer ponto:'
Write-Host '  sudo ~/instalar-rotas-qas.sh reverter      # devolve o nginx'
Write-Host '  sudo ~/instalar-servicos-qas.sh reverter   # remove as unidades do QAS'
Write-Host 'Nenhum dos dois toca no DEV110.'
