# Define SdProtocolo.UrlParaRetorno no perfil do desktop, DERIVANDO a rota do ambiente do proprio
# perfil.
#
# POR QUE ISTO EXISTE. Ate 07/11/2026 a tela de Ordens de Venda tinha a rota de retorno como
# CONSTANTE no codigo, apontando para https://webhook.site/<uuid> - um servico publico de captura.
# Esse valor vai DENTRO do pre-cadastro dizendo ao Guardian onde devolver a pesagem, entao toda
# pesagem de protocolo criado por aquela tela era devolvida LA. Nao e hipotese: o protocolo 69 do
# QAS120, criado em 07/11 as 11:34 UTC, esta gravado com esse url_retorno.
#
# Agora o valor vem daqui, e o codigo o confere contra o ambiente (RotasRetornoSd): /venda no
# DEV110 e /venda-qas120 no QAS120. Rota do outro ambiente grava no banco do outro ambiente.
#
# O ambiente NAO e um parametro: ele sai do par Sap.BaseUrl + Sap.SapClient que ja esta no perfil,
# a mesma fonte que a janela usa para saber onde esta. Assim nao ha como marcar um perfil do QAS
# com a rota do DEV passando o argumento errado.
#
# Uso:
#   .\Definir-RotaRetornoSd.ps1 -Perfil 'C:\FugaTES_QAS120\FugaTES.carrier.json'
#   .\Definir-RotaRetornoSd.ps1 -Perfil 'C:\FugaTES_DEV110\FugaTES.carrier.json' -Conferir

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Perfil,
    [string]$Host80 = '192.168.17.40',
    [switch]$Conferir
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Perfil)) { throw "Perfil nao encontrado: $Perfil" }

# Ler SEM assumir codificacao: o arquivo pode ter vindo com BOM de uma edicao anterior.
$texto = [IO.File]::ReadAllText($Perfil)
try { $json = $texto | ConvertFrom-Json } catch { throw "O perfil nao e JSON valido: $Perfil" }

$origem = $json.Sap.BaseUrl
$client = $json.Sap.SapClient
if ([string]::IsNullOrWhiteSpace($origem) -or [string]::IsNullOrWhiteSpace($client)) {
    throw "O perfil nao traz Sap.BaseUrl e Sap.SapClient; sem o par nao da para saber o ambiente."
}

# O par (origem, sap-client) decide o ambiente. Mesma tabela do codigo; host de um ambiente com
# client do outro nao e ambiente nenhum.
$autoridade = ([Uri]$origem).GetLeftPart([UriPartial]::Authority)
$pares = @{
    'https://vhfufds4ci.sap.fugacouros.com.br:44300|110' = @{ Nome = 'DEV110'; Rota = '/venda' }
    'https://vhfufqs4ci.sap.fugacouros.com.br:44300|120' = @{ Nome = 'QAS120'; Rota = '/venda-qas120' }
}
$chave = "$autoridade|$client"
if (-not $pares.ContainsKey($chave)) {
    throw "O par ($autoridade, client $client) nao e um ambiente aprovado. Nada foi alterado."
}
$ambiente = $pares[$chave]
$rota = "http://$Host80$($ambiente.Rota)"

$atual = $null
if ($json.PSObject.Properties.Name -contains 'SdProtocolo' -and $json.SdProtocolo) {
    $atual = $json.SdProtocolo.UrlParaRetorno
}

Write-Host "perfil ..... $Perfil"
Write-Host "ambiente ... $($ambiente.Nome)  (do par Sap.BaseUrl + Sap.SapClient)"
Write-Host "atual ...... $(if ($atual) { $atual } else { '(ausente)' })"
Write-Host "sera ....... $rota"

if ($Conferir) { Write-Host ''; Write-Host 'Conferencia apenas: nada foi alterado.'; exit 0 }
if ($atual -eq $rota) { Write-Host ''; Write-Host 'Ja esta definido. Nada a fazer.'; exit 0 }

if ($atual -and $atual -like '*webhook.site*') {
    Write-Host ''
    Write-Host 'ATENCAO: o valor atual aponta para o webhook.site. Protocolos ja criados com ele'
    Write-Host 'continuam mandando o Guardian devolver la - isto corrige os PROXIMOS, nao os antigos.'
}

$backup = "$Perfil.bak-" + (Get-Date -Format 'yyyyMMdd_HHmmss')
Copy-Item -LiteralPath $Perfil -Destination $backup -Force
Write-Host "copia ...... $backup"

if ($json.PSObject.Properties.Name -contains 'SdProtocolo' -and $json.SdProtocolo) {
    if ($json.SdProtocolo.PSObject.Properties.Name -contains 'UrlParaRetorno') {
        $json.SdProtocolo.UrlParaRetorno = $rota
    } else {
        $json.SdProtocolo | Add-Member -NotePropertyName 'UrlParaRetorno' -NotePropertyValue $rota
    }
} else {
    $json | Add-Member -NotePropertyName 'SdProtocolo' `
        -NotePropertyValue ([pscustomobject]@{ UrlParaRetorno = $rota })
}

# SEM BOM. O ConvertTo-Json | Set-Content -Encoding utf8 do PowerShell 5.1 escreve BOM, e
# JsonDocument.Parse(bytes) nao o aceita: o perfil vira "invalido" sem nenhuma pista do motivo.
$saida = $json | ConvertTo-Json -Depth 20
[IO.File]::WriteAllText($Perfil, $saida, [Text.UTF8Encoding]::new($false))

# Conferir relendo, e nao confiar na escrita.
$bytes = [IO.File]::ReadAllBytes($Perfil)
if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
    Copy-Item -LiteralPath $backup -Destination $Perfil -Force
    throw "O arquivo ficou com BOM. Restaurado de $backup."
}
$relido = ([IO.File]::ReadAllText($Perfil) | ConvertFrom-Json).SdProtocolo.UrlParaRetorno
if ($relido -ne $rota) {
    Copy-Item -LiteralPath $backup -Destination $Perfil -Force
    throw "Reli o perfil e encontrei '$relido'. Restaurado de $backup."
}

Write-Host ''
Write-Host "OK: SdProtocolo.UrlParaRetorno = $relido"
Write-Host 'Sem BOM, conferido relendo o arquivo.'

