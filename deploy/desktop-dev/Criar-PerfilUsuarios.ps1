# Cria o FugaTES.usuario.json de uma instalacao, derivando do FugaTES.sd.json dela.
#
# POR QUE DERIVAR, e nao escrever do zero. O bloco Ssh - host, porta, usuario, caminho da chave,
# known_hosts - ja esta certo naquela pasta e ja funciona para o fluxo SD. Redigitar seria
# inventar quatro oportunidades de erro de digitacao em algo que ninguem conferiria ate a tela
# falhar com "tunel sem resposta", que nao aponta para o caminho da chave.
#
# O QUE MUDA em relacao ao SD: o papel, o CredentialTarget e a porta LOCAL do tunel. O banco e o
# mesmo - e o do ambiente -, e a porta remota continua 5433.
#
# A SENHA NAO ENTRA AQUI. Ela vive no Gerenciador de Credenciais do Windows, sob o
# CredentialTarget, como ja acontece para SD e MM. Este script diz como guarda-la e nao a le.
#
# Uso:  .\Criar-PerfilUsuarios.ps1 -Destino C:\FugaTES_QAS110
#       .\Criar-PerfilUsuarios.ps1 -Destino C:\FugaTES_QAS110 -Forcar   (sobrescreve)

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Destino,
    [int]$PortaLocal = 15438,
    [switch]$Forcar
)

$ErrorActionPreference = 'Stop'

# O par (ambiente -> papel) e o MESMO que o codigo declara em AmbientesBanco.PapelUsuario. Duas
# listas para a mesma verdade divergem, entao esta aqui existe so para o script saber o que
# esperar - e o desktop RECUSA a conexao se o papel do arquivo nao for o do ambiente dele.
$papeis = @{
    'fugates_dev'      = 'fugates_usuario_app'
    'fugates_qas'      = 'fugates_qas_usuario_app'
    'fugates_qas130'   = 'fugates_qas130_usuario_app'
    'fugates_qas110'   = 'fugates_qas110_usuario_app'
}
$alvos = @{
    'fugates_dev'      = 'FugaTES/DEV110/PostgreSQL/Usuarios'
    'fugates_qas'      = 'FugaTES/QAS120/PostgreSQL/Usuarios'
    'fugates_qas130'   = 'FugaTES/QAS130/PostgreSQL/Usuarios'
    'fugates_qas110'   = 'FugaTES/QAS110/PostgreSQL/Usuarios'
}

if (-not (Test-Path -LiteralPath $Destino)) { throw "destino nao existe: $Destino" }

$modelo = Join-Path $Destino 'FugaTES.sd.json'
if (-not (Test-Path -LiteralPath $modelo)) {
    throw "nao achei o FugaTES.sd.json em $Destino. Sem ele nao ha de onde derivar o SSH."
}

$saida = Join-Path $Destino 'FugaTES.usuario.json'
if ((Test-Path -LiteralPath $saida) -and -not $Forcar) {
    Write-Output "ja existe, preservado: $saida"
    Write-Output "  use -Forcar para sobrescrever (o publicador nunca toca em .json)"
    exit 0
}

$sd = Get-Content -LiteralPath $modelo -Raw | ConvertFrom-Json
$banco = $sd.Database.Database
if (-not $papeis.ContainsKey($banco)) { throw "banco desconhecido no sd.json: $banco" }

# A porta remota TEM de ser a 5433: o 5432 e o cluster anterior e nao tem a tabela. O desktop
# confere isso tambem, e recusa com USUARIO_PORTA_REMOTA_INVALIDA.
if ($sd.Ssh.RemoteDatabasePort -ne 5433) {
    throw "o sd.json de $Destino aponta para a porta remota $($sd.Ssh.RemoteDatabasePort), e nao 5433."
}

$perfil = [ordered]@{
    Environment              = $sd.Environment
    IntegrationWorkerEnabled = $false
    ReadinessSeconds         = $sd.ReadinessSeconds
    Database                 = [ordered]@{
        Host             = $sd.Database.Host
        Port             = $PortaLocal
        Database         = $banco
        Username         = $papeis[$banco]
        Schema           = 'fugates'
        CredentialTarget = $alvos[$banco]
    }
    Ssh                      = [ordered]@{
        Enabled            = $sd.Ssh.Enabled
        Host               = $sd.Ssh.Host
        Port               = $sd.Ssh.Port
        Username           = $sd.Ssh.Username
        PrivateKeyPath     = $sd.Ssh.PrivateKeyPath
        KnownHostsPath     = $sd.Ssh.KnownHostsPath
        RemoteDatabaseHost = $sd.Ssh.RemoteDatabaseHost
        RemoteDatabasePort = $sd.Ssh.RemoteDatabasePort
    }
}

$perfil | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $saida -Encoding UTF8
Write-Output "escrito: $saida"
Write-Output ("  banco ... {0}" -f $banco)
Write-Output ("  papel ... {0}" -f $papeis[$banco])
Write-Output ("  porta ... {0} local -> {1} remota" -f $PortaLocal, $sd.Ssh.RemoteDatabasePort)
Write-Output ''
Write-Output 'FALTA A SENHA DO PAPEL, no Gerenciador de Credenciais desta estacao.'
Write-Output 'Nao a digite numa linha de comando: ela ficaria no historico do PowerShell.'
Write-Output ''
Write-Output ('  cmdkey /generic:{0} /user:{1} /pass' -f $alvos[$banco], $papeis[$banco])
Write-Output ''
Write-Output 'O /pass sem valor faz o Windows perguntar a senha sem eco. Depois disso a tela'
Write-Output 'Seguranca -> Usuarios abre, lista e grava.'
