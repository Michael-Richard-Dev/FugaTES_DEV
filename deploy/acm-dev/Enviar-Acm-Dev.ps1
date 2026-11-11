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
$pacote     = 'publicacao/fugates-acm-dev.tgz'

if (-not (Test-Path -LiteralPath $publicador)) { throw "Nao achei o $publicador nesta pasta." }
if (-not (Test-Path -LiteralPath $pacote))     { throw "Pacote ausente: $pacote" }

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
scp $pacote $publicador ("{0}:~/" -f $Destino)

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
Write-Host 'ESTE PASSO NAO ALARGA NADA.' -ForegroundColor Yellow
Write-Host 'Nenhuma chave de ambiente entra aqui: a adocao de contrato existente e os dez'
Write-Host 'mapeamentos que faltam continuam ausentes. O motor passa a ter as correcoes de 06 a'
Write-Host '11/11 e segue tratando os mesmos contratos que trata hoje. O alargamento e o segundo'
Write-Host 'passo, com arquivo proprio e aprovacao propria.'
