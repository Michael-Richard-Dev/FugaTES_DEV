# Envia para a VM o pacote do motor de ACM do DEV110 e o script que o publica.
#
# POR QUE A CONFERENCIA CRUZADA DE SHA. Em 06/11/2026 um remetente levava o SHA esperado escrito
# DENTRO dele, e o pacote tinha sido reconstruido: o numero do script e o do arquivo divergiram, e
# a publicacao instalou o PACOTE ANTIGO duas vezes, com mensagem de sucesso nas duas. Entao o
# numero certo e o que esta no PUBLICADOR, e e dele que este script LE o esperado - em vez de ter
# uma copia propria para divergir.
#
# ISTO E PRODUCAO. Este script so COPIA arquivos; nada e publicado ate voce rodar o
# publicar-release-acm-dev.sh na VM, e ele comeca pelo "conferir", que nao altera nada.
#
# Uso:  .\Enviar-Acm-Dev.ps1

[CmdletBinding()]
param([string]$Destino = 'michael@192.168.17.40')

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

$publicador = 'publicar-release-acm-dev.sh'
# O passo 2 vai no mesmo envio, e nao num remetente proprio: os dois sao do mesmo trabalho e
# esquecer de enviar o segundo custaria um ciclo. Enviar nao aplica nada - ele exige EVIDENCIA= e
# comeca pelo conferir.
$ligador    = 'ligar-adocao-mapeamentos-dev.sh'
$nomeador   = 'nomear-conexao-acm-dev.sh'
$pacote     = 'publicacao/fugates-acm-dev.tgz'

foreach ($f in @($publicador, $ligador, $nomeador)) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Nao achei o $f nesta pasta." }
}
if (-not (Test-Path -LiteralPath $pacote)) { throw "Pacote ausente: $pacote" }

$texto = Get-Content -LiteralPath $publicador -Raw
$m = [regex]::Match($texto, "(?m)^SHA_PKG='([0-9a-f]{64})'")
if (-not $m.Success) { throw "Nao achei SHA_PKG no $publicador." }
$esperado = $m.Groups[1].Value

$real = (Get-FileHash -LiteralPath $pacote -Algorithm SHA256).Hash.ToLowerInvariant()
if ($real -ne $esperado) {
    Write-Host ''
    Write-Host "O pacote $pacote NAO e o que o publicador espera." -ForegroundColor Red
    Write-Host "  no $publicador (SHA_PKG): $esperado"
    Write-Host "  no arquivo .............. $real"
    Write-Host ''
    Write-Host 'Um dos dois esta velho. Reconstrua o pacote, ou corrija o SHA_PKG no publicador.'
    Write-Host 'Nada foi enviado.'
    throw "SHA divergente em $pacote."
}
Write-Host ("ok  {0}  {1}..." -f $pacote, $real.Substring(0, 16))

Write-Host ''
Write-Host 'enviando'
scp $pacote $publicador $ligador $nomeador ("{0}:~/" -f $Destino)
# $ErrorActionPreference='Stop' NAO PEGA CODIGO DE SAIDA DE EXECUTAVEL NATIVO.
#
# Em 12/11/2026 o scp falhou com "Connection timed out", este script seguiu e imprimiu as
# instrucoes dos tres passos como se os arquivos tivessem chegado. O operador rodou o primeiro e
# levou "No such file or directory" - um ciclo gasto por uma saida que anunciava sucesso.
#
# Os outros dois remetentes deste repositorio (Enviar-Servicos.ps1, Enviar-Banco.ps1) ja tinham
# esta linha. Eu escrevi um remetente novo e deixei a guarda de fora.
if ($LASTEXITCODE -ne 0) { throw "scp falhou com codigo $LASTEXITCODE. NADA foi enviado - nao siga as instrucoes abaixo." }

Write-Host ''
Write-Host 'Na VM, NESTA ORDEM. O primeiro passo nao altera nada:' -ForegroundColor Cyan
Write-Host ''
Write-Host '  sudo bash ~/publicar-release-acm-dev.sh conferir'
Write-Host ''
Write-Host '  # leia a saida acima. Ela mostra o drop-in canonico, de que release o PROCESSO'
Write-Host '  # nasceu, os nove EnvironmentFile na ordem de carga, e quais marcas o binario em'
Write-Host '  # uso tem e nao tem. Nenhum EnvironmentFile e tocado por este script.'
Write-Host ''
Write-Host '  sudo bash ~/publicar-release-acm-dev.sh instalar'
Write-Host ''
Write-Host '  # ele para o motor, extrai o release novo, reaponta SO o caminho no drop-in'
Write-Host '  # canonico, sobe, e confere o EFEITO: o ExecStart que o systemd resolveu e as'
Write-Host '  # marcas do binario que o processo esta usando. Se qualquer um discordar, ele'
Write-Host '  # reverte sozinho e devolve o motor ao release anterior.'
Write-Host ''
Write-Host 'Para desfazer, em qualquer ponto:'
Write-Host '  sudo bash ~/publicar-release-acm-dev.sh reverter'
Write-Host ''
Write-Host 'O PASSO ACIMA NAO ALARGA NADA.' -ForegroundColor Yellow
Write-Host 'Nenhuma chave de ambiente entra nele: a adocao de contrato existente e os dez'
Write-Host 'mapeamentos que faltam continuam ausentes. O motor passa a ter as correcoes de 06 a'
Write-Host '11/11 e segue tratando os mesmos contratos que trata hoje.'
Write-Host ''
Write-Host '------------------------------------------------------------------'
Write-Host 'PASSO 2 - E ESTE ALARGA. Rode so depois de um ciclo limpo no passo 1:' -ForegroundColor Cyan
Write-Host ''
Write-Host '  sudo bash ~/ligar-adocao-mapeamentos-dev.sh conferir EVIDENCIA=DEV110-ACM-2026-11-11'
Write-Host ''
Write-Host '  # A EVIDENCIA e obrigatoria e nao tem padrao: ela e atestado seu. Sem ela o script'
Write-Host '  # recusa. Copiar a do QAS120 poria "QAS120-ACM-..." dentro do DEV110, que e atestado'
Write-Host '  # nomeando outro ambiente.'
Write-Host '  #'
Write-Host '  # O conferir mostra as 42 chaves que seriam escritas, e antes disso roda tres guardas:'
Write-Host '  #   1. o binario em uso conhece a chave de adocao? (senao, escrever nao faria nada)'
Write-Host '  #   2. algum desses indices JA esta definido hoje? (seria substituicao silenciosa)'
Write-Host '  #   3. as dez tuplas conferem com o acm-motor.env do QAS120, valor por valor?'
Write-Host '  #      Essa terceira e mecanica de proposito: as tuplas estao escritas a mao no'
Write-Host '  #      script, e um digito errado mapearia um parceiro para o emissor de OUTRO.'
Write-Host ''
Write-Host '  sudo bash ~/ligar-adocao-mapeamentos-dev.sh instalar EVIDENCIA=DEV110-ACM-2026-11-11'
Write-Host ''
Write-Host '  # ele escreve UM arquivo novo, acrescenta UMA linha ao drop-in canonico, reinicia, e'
Write-Host '  # confere que as 42 chaves chegaram ao ambiente DO PROCESSO - nao so ao arquivo.'
Write-Host '  # Nenhum dos nove EnvironmentFile existentes e tocado.'
Write-Host ''
Write-Host 'O QUE O PASSO 2 ALARGA, em uma frase cada:' -ForegroundColor Yellow
Write-Host '  - contrato que JA EXISTE no Guardian deixa de ser bloqueado e passa a ser adotado;'
Write-Host '  - oito parceiros e dois materiais que hoje param em R170_PARTNER_MAPPING_REQUIRED'
Write-Host '    passam a ser criados no Guardian automaticamente.'
Write-Host 'O motor do DEV110 roda em modo automatico, entao isso vale para dado real.'
Write-Host ''
Write-Host 'Para desfazer o passo 2:  sudo bash ~/ligar-adocao-mapeamentos-dev.sh reverter'
Write-Host ''
Write-Host '------------------------------------------------------------------'
Write-Host 'PASSO 3 - so observabilidade, e independente dos outros dois:' -ForegroundColor Cyan
Write-Host ''
Write-Host '  sudo bash ~/nomear-conexao-acm-dev.sh conferir'
Write-Host '  sudo bash ~/nomear-conexao-acm-dev.sh instalar'
Write-Host ''
Write-Host '  # Acrescenta "Application Name=FugaTES.ACM.DEV110" a cadeia de conexao, para a'
Write-Host '  # conexao se identificar no pg_stat_activity - hoje, com quatro servicos e tres'
Write-Host '  # ambientes no mesmo cluster, isso se responde por eliminacao.'
Write-Host '  #'
Write-Host '  # Ele EDITA o arquivo que define a chave, em vez de sobrepor no ultimo'
Write-Host '  # EnvironmentFile, de proposito: cadeia de conexao em duas copias faria qualquer'
Write-Host '  # mudanca futura de banco, papel ou passfile ser sobrescrita pela copia velha - com'
Write-Host '  # credencial valida e sem erro. Se mais de um arquivo definir a chave, ele PARA.'
Write-Host '  #'
Write-Host '  # A conferencia final nao e "o motor subiu": e um CYCLE_END no journal, porque cadeia'
Write-Host '  # malformada derruba a CONEXAO e nao a partida.'
Write-Host ''
Write-Host 'Para desfazer o passo 3:  sudo bash ~/nomear-conexao-acm-dev.sh reverter'
