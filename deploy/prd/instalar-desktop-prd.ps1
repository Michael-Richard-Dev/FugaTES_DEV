# A PRIMEIRA instalacao do desktop de producao, em C:\FugaTES_PRD.
#
# POR QUE NAO O Publicar-Desktop.ps1 DIRETO. Aquele script TROCA binarios numa pasta que ja
# existe: ele exige a pasta de destino pronta ("Pasta de destino nao existe" e um throw), nao
# escreve nenhum .json de proposito - porque sobrescrever a pasta apagaria o perfil do ambiente -,
# e recusa binario que nao exista na instalacao atual, tratando isso como dependencia nova. Numa
# pasta vazia TODOS os binarios sao novos, entao ele recusaria tudo. Este arquivo faz a primeira
# vez; a partir da segunda quem publica e:
#
#   .\deploy\desktop-dev\Publicar-Desktop.ps1 -Destino C:\FugaTES_PRD
#
# O QUE ESTA INSTALACAO NAO CONSEGUE FAZER HOJE, e e melhor estar escrito aqui do que descoberto
# na hora: o desktop NAO DESCOBRE SOZINHO que e de producao. O ambiente dele sai de um lugar so -
# MmPurchaseOrderComposition.Ambiente(), que faz AmbientesSap.Por(origin, sapClient) e LANCA
# MM_SAP_AMBIENTE_NOT_APPROVED se o par nao for aprovado. O PRD ainda nao tem par SAP, por decisao
# do operador em 07/12/2026 ("quando for disponibilizado pelo SAP nos so configuramos"), entao:
#
#   - a tela abre, e o monitor fica em "readback fisico indisponivel" - o CreateMonitor pega a
#     excecao e diz isso, em vez de mostrar dado de outro ambiente. Falha FECHADA, que e o certo;
#   - as telas de SD e MM, que pedem o ambiente, nao operam;
#   - nada disso se resolve com configuracao desta pasta: resolve-se acrescentando o par produtivo
#     ao AmbientesSap, no codigo, e tirando "PRD" de AguardandoPar na mesma mudanca.
#
# E O PERFIL E SEMEADO MESMO ASSIM, em vez de a pasta ficar sem ele. O motivo e um trecho do
# UnifiedDesktopSession.ReadEnvironment: quando FugaTES.carrier.json NAO EXISTE, ele devolve
# AmbientesBanco.Dev110. Uma pasta de PRODUCAO sem perfil nao fica "sem ambiente" - ela se le como
# DEV110. Entao o perfil entra no primeiro dia, com os campos do SAP vazios e marcados PENDENTE:
# assim a pasta erra para "nao sei", e nao para "sou o DEV110".
#
# Uso:  .\instalar-desktop-prd.ps1 -Conferir    diz o que ha e o que falta. Nao altera nada.
#       .\instalar-desktop-prd.ps1 -Semear      cria a pasta e o perfil PENDENTE. Sem binarios.
#       .\instalar-desktop-prd.ps1              instalacao completa (exige o branch compilando)

[CmdletBinding()]
param(
    [string]$Destino = 'C:\FugaTES_PRD',
    [switch]$Conferir,
    [switch]$Semear
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$raiz = (Resolve-Path '..\..').Path

# Os marcadores do PRD, os mesmos quatro que entraram no Publicar-Desktop.ps1 e pelo mesmo motivo
# escrito la: "PRD" ficou de fora porque tres letras nao garantem nada para a frente.
$marcadoresPrd = @(
    @{ Arquivo = 'FugaTES.Aplicacao.dll'; Marca = 'fugates_prd_sd_app';  Porque = 'o par banco+papel do PRD' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll'; Marca = '/api/guardian/set26/callback/venda-prd'; Porque = 'a rota de retorno do PRD' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll'; Marca = 'vmfugatesprodfbc';    Porque = 'a maquina de producao' },
    @{ Arquivo = 'FugaTES.Aplicacao.dll'; Marca = 'AguardandoPar';       Porque = 'o PRD sabe que nao tem par SAP' }
)

# Os .json que uma instalacao completa carrega. Nenhum deles e FABRICADO por este script, fora o
# carrier: inventar o conteudo de doze perfis a partir dos do vizinho e como o QAS110 nasceu com
# privilegio que ninguem concedeu - passa, e ninguem olha. Aqui eles sao LISTADOS, com o arquivo do
# QAS130 de onde cada um sai, e a instalacao nao se declara completa enquanto faltar um.
$perfisEsperados = @(
    'FugaTES.carrier.json', 'FugaTES.sd.json', 'FugaTES.sd-guardian.json',
    'FugaTES.mm.json', 'FugaTES.mm-host.json', 'FugaTES.mm-guardian.json',
    'FugaTES.retry-command.json', 'FugaTES.runtime.json', 'FugaTES.unified.json',
    'FugaTES.usuario.json', 'AcmMonitor.R165M.json'
)

# RASTRO DE VIZINHO. Esta e a conferencia que o desktop nao tem e que custou caro: em 06/11/2026
# uma janela de QAS120 mostrava dados do DEV110 - "o titulo dizia o ambiente certo e a tela de
# dentro lia o banco errado, que e pior do que nao abrir". Numa pasta de PRODUCAO montada a partir
# de arquivos do QAS130, um campo esquecido faz exatamente isso. Entao qualquer um destes textos
# dentro de qualquer .json desta pasta reprova a instalacao.
$rastros = @(
    'fugates_qas', 'fugates_dev', 'venda-qas', 'venda-dev',
    '192.168.17.40', 'vm-fugatesbio', 'qs4ci', 'ds4ci',
    'QAS110', 'QAS120', 'QAS130', 'DEV110'
)

$bytePorByte = [Text.Encoding]::GetEncoding(28591)   # ISO-8859-1: 1 byte = 1 caractere

function Tem-Marca([string]$caminho, [string]$marca) {
    if (-not (Test-Path -LiteralPath $caminho)) { return $false }
    $conteudo = $bytePorByte.GetString([IO.File]::ReadAllBytes($caminho))
    $emUtf8 = $bytePorByte.GetString([Text.Encoding]::UTF8.GetBytes($marca))
    if ($conteudo.Contains($emUtf8)) { return $true }
    $emUtf16 = $bytePorByte.GetString([Text.Encoding]::Unicode.GetBytes($marca))
    return $conteudo.Contains($emUtf16)
}

function Procurar-Rastros([string]$pasta) {
    $achados = @()
    foreach ($arquivo in (Get-ChildItem -LiteralPath $pasta -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
        $texto = Get-Content -LiteralPath $arquivo.FullName -Raw
        foreach ($r in $rastros) {
            if ($texto -match [regex]::Escape($r)) { $achados += "$($arquivo.Name): $r" }
        }
    }
    return $achados
}

# O perfil do PRD. Os campos do SAP e do Guardian ficam VAZIOS e marcados, na mesma convencao que
# os outros perfis usam no proprio _PENDENTES: "Enquanto houver pendente, o perfil e INVALIDO e o
# app permanece bloqueado (fail-closed)". Nenhum valor e copiado do vizinho.
function Escrever-Perfil([string]$caminho) {
    $perfil = [ordered]@{
        '_AMBIENTE'  = 'PRD - producao. Maquina vmfugatesprodfbc / 192.168.17.237.'
        '_PENDENTES' = 'Sap.BaseUrl, Sap.SapClient, Guardian.BaseUrl e Carrier.Secrets.* aguardam o SAP produtivo. Enquanto houver pendente o perfil e INVALIDO e o app permanece bloqueado (fail-closed).'
        '_PORQUE'    = 'Par SAP provisorio seria um par APROVADO: passaria o AmbientesSap.EhAprovado e gravaria no endereco errado com toda a confianca. Ver AmbientesSap.AguardandoPar.'
        'Sap'        = [ordered]@{ 'BaseUrl' = '<<PENDENTE-SAP-BASEURL-PRD>>'; 'SapClient' = '<<PENDENTE-SAP-CLIENT-PRD>>' }
        'Guardian'   = [ordered]@{ 'BaseUrl' = '<<PENDENTE-GUARDIAN-BASEURL-PRD>>' }
        'FUGATES_INTEGRATION_WORKER_ENABLED' = $false
        'INC005_WORKER_ENABLED'              = $false
        'Carrier'    = [ordered]@{
            'Environment'                  = 'PRD'
            'DesktopProfileApproved'       = $false
            'IntegrationWorkerEnabled'     = $false
            'DesktopGuardianWritesEnabled' = $false
            'Secrets' = [ordered]@{
                'SapUser'                  = '<<PENDENTE>>'
                'SapCredentialTarget'      = '<<PENDENTE>>'
                'GuardianUser'             = '<<PENDENTE>>'
                'GuardianCredentialTarget' = '<<PENDENTE>>'
            }
        }
    }
    $perfil | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $caminho -Encoding utf8
}

function Escrever-Leiame([string]$pasta) {
    $texto = @'
C:\FugaTES_PRD - o desktop do ambiente de PRODUCAO

O QUE ESTA PASTA E. A instalacao do desktop (FugaTES.exe) do ambiente PRD, que fala com o banco
fugates_prd na maquina vmfugatesprodfbc (192.168.17.237). O codigo-fonte dela e o branch
prd/producao, em C:\Visual Studio 2026\Projetos\Fuga\FugaTES\FugaTES_PRD - uma copia de trabalho do
MESMO repositorio, nao um fork: correcao entra por merge, uma vez, e nao a mao duas vezes.

O QUE AINDA NAO FUNCIONA, e por que nao e um defeito. O desktop descobre o ambiente dele num lugar
so: AmbientesSap.Por(origin, sapClient). O PRD nao tem par SAP ainda, por decisao de 07/12/2026 -
um par provisorio seria um par APROVADO e gravaria no endereco errado sem nada recusar. Enquanto
isso:

  - o monitor abre em "readback fisico indisponivel", em vez de mostrar dado de outro ambiente;
  - as telas de SD e MM nao operam;
  - FugaTES.carrier.json tem os campos do SAP como <<PENDENTE...>>, de proposito.

POR QUE O PERFIL JA ESTA AQUI, vazio. Sem FugaTES.carrier.json, o ReadEnvironment do desktop
devolve AmbientesBanco.Dev110. Uma pasta de producao sem perfil nao fica sem ambiente: ela se le
como DEV110. Com o perfil pendente ela erra para "nao sei", que e o erro certo.

PARA PUBLICAR DAQUI PARA FRENTE:
  .\deploy\desktop-dev\Publicar-Desktop.ps1 -Destino C:\FugaTES_PRD
'@
    Set-Content -LiteralPath (Join-Path $pasta 'LEIA-ME.txt') -Value $texto -Encoding utf8
}

# ------------------------------------------------------------------------------------- conferir

function Mostrar-Estado([string]$pasta) {
    Write-Host "destino .......... $pasta"
    if (-not (Test-Path -LiteralPath $pasta)) { Write-Host '  a pasta ainda nao existe.'; return }

    $bin = @(Get-ChildItem -LiteralPath $pasta -File | Where-Object { $_.Extension -in '.dll', '.exe' })
    Write-Host "  binarios ....... $($bin.Count)"
    Write-Host ''
    Write-Host '  perfis:'
    foreach ($p in $perfisEsperados) {
        $existe = Test-Path -LiteralPath (Join-Path $pasta $p)
        Write-Host ("    {0,-28} {1}" -f $p, $(if ($existe) { 'ok' } else { 'FALTA' }))
    }
    if ($bin.Count -gt 0) {
        Write-Host ''
        Write-Host '  marcadores do PRD nos binarios instalados:'
        foreach ($m in $marcadoresPrd) {
            $ok = Tem-Marca (Join-Path $pasta $m.Arquivo) $m.Marca
            Write-Host ("    {0,-42} {1}  {2}" -f $m.Marca, $(if ($ok) { 'OK     ' } else { 'AUSENTE' }), $m.Porque)
        }
    }
    $achados = Procurar-Rastros $pasta
    Write-Host ''
    if ($achados.Count -gt 0) {
        Write-Host '  RASTRO DE OUTRO AMBIENTE nos perfis desta pasta:' -ForegroundColor Yellow
        $achados | ForEach-Object { Write-Host "    $_" -ForegroundColor Yellow }
    } else {
        Write-Host '  nenhum rastro de QAS ou DEV nos perfis.'
    }
}

if ($Conferir) {
    Mostrar-Estado $Destino
    exit 0
}

# --------------------------------------------------------------------------------------- semear

if ($Semear) {
    if (-not (Test-Path -LiteralPath $Destino)) {
        New-Item -ItemType Directory -Path $Destino | Out-Null
        Write-Host "pasta criada ..... $Destino"
    }
    $perfil = Join-Path $Destino 'FugaTES.carrier.json'
    if (Test-Path -LiteralPath $perfil) {
        Write-Host 'FugaTES.carrier.json JA EXISTE - nao vou sobrescrever perfil de ambiente.'
    } else {
        Escrever-Perfil $perfil
        Write-Host 'FugaTES.carrier.json escrito, com os campos do SAP PENDENTE.'
    }
    Escrever-Leiame $Destino
    Write-Host 'LEIA-ME.txt escrito.'
    Write-Host ''
    Mostrar-Estado $Destino
    exit 0
}

# ------------------------------------------------------------------------------ instalar inteiro

# A PASTA TEM DE ESTAR SEM BINARIO. Com binario instalado, quem publica e o Publicar-Desktop.ps1,
# que troca sem tocar nos .json - e nao este, que semeia perfil.
if (Test-Path -LiteralPath $Destino) {
    $bin = @(Get-ChildItem -LiteralPath $Destino -File | Where-Object { $_.Extension -in '.dll', '.exe' })
    if ($bin.Count -gt 0) {
        throw "Ja ha $($bin.Count) binario(s) em $Destino. A partir da segunda vez quem publica e:`n  .\deploy\desktop-dev\Publicar-Desktop.ps1 -Destino $Destino`nNada foi alterado."
    }
} else {
    New-Item -ItemType Directory -Path $Destino | Out-Null
}

# O aplicativo nao pode estar aberto: ele segura os DLLs, e copiar por cima falha no meio.
$abertos = @(Get-Process -Name 'FugaTES', 'FugaTES.HostIntegracao' -ErrorAction SilentlyContinue)
if ($abertos.Count -gt 0) {
    $nomes = ($abertos | ForEach-Object { "$($_.ProcessName) (PID $($_.Id))" }) -join ', '
    throw "Feche o aplicativo antes de instalar. Em execucao: $nomes. Nada foi alterado."
}

$staging = Join-Path ([IO.Path]::GetTempPath()) ("fugates-prd-" + [Guid]::NewGuid().ToString('N'))
Write-Host 'compilando a publicacao do branch prd/producao...'
& dotnet publish (Join-Path $raiz 'src\FugaTES.WinForms\FugaTES.WinForms.csproj') -c Release -o $staging --nologo -v q
if ($LASTEXITCODE -ne 0) {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    throw "dotnet publish falhou com codigo $LASTEXITCODE. Nada foi instalado."
}

# ANTES DE COPIAR: o compilado tem de conhecer o PRD. Marcador ausente aqui significa que o branch
# nao tem o ambiente - e instalar seria produzir uma pasta de producao que, na abertura, recusaria
# o par (banco, papel) e apareceria como problema de credencial, longe da causa.
Write-Host ''
Write-Host 'conferindo o que foi compilado:'
$faltando = 0
foreach ($m in $marcadoresPrd) {
    $ok = Tem-Marca (Join-Path $staging $m.Arquivo) $m.Marca
    Write-Host ("  {0,-42} {1}  {2}" -f $m.Marca, $(if ($ok) { 'OK     ' } else { 'AUSENTE' }), $m.Porque)
    if (-not $ok) { $faltando++ }
}
if ($faltando -gt 0) {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    throw "$faltando marcador(es) do PRD ausente(s) no compilado. Nada foi instalado."
}

Write-Host ''
Write-Host 'copiando os binarios...'
$novos = Get-ChildItem -LiteralPath $staging -Recurse -File
foreach ($arquivo in $novos) {
    $relativo = $arquivo.FullName.Substring($staging.Length).TrimStart('\')
    $alvo = Join-Path $Destino $relativo
    $pasta = Split-Path -Parent $alvo
    if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
    # PERFIL NAO E SOBRESCRITO, nem na primeira vez: o publish traz appsettings de exemplo, e um
    # deles por cima de um perfil ja semeado apagaria o ambiente desta pasta.
    if ((Test-Path -LiteralPath $alvo) -and $arquivo.Extension -eq '.json') { continue }
    Copy-Item -LiteralPath $arquivo.FullName -Destination $alvo -Force
}
Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "$($novos.Count) arquivo(s) copiado(s)."

$perfil = Join-Path $Destino 'FugaTES.carrier.json'
if (-not (Test-Path -LiteralPath $perfil)) { Escrever-Perfil $perfil; Write-Host 'FugaTES.carrier.json semeado, com os campos do SAP PENDENTE.' }
Escrever-Leiame $Destino

Write-Host ''
Write-Host 'o que ficou instalado:'
Mostrar-Estado $Destino

$achados = Procurar-Rastros $Destino
if ($achados.Count -gt 0) { throw 'Ha rastro de outro ambiente nos perfis desta pasta (listado acima). Corrija antes de usar.' }

Write-Host ''
Write-Host 'Instalado. O desktop AINDA NAO OPERA: falta o par SAP produtivo.'
Write-Host 'Ver LEIA-ME.txt na pasta, e AmbientesSap.AguardandoPar no codigo.'
