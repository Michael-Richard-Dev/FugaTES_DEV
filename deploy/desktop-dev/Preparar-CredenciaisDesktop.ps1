# Grava no Gerenciador de Credenciais do Windows as senhas que UMA PASTA INSTALADA do desktop vai
# procurar - e confere o EFEITO depois, lendo de volta.
#
# EU NUNCA VEJO A SENHA. O cmdkey e chamado com "/pass" SEM valor: ele pergunta no terminal, nao
# ecoa, e nada da senha passa por este script, pela linha de comando ou pelo historico. Nao ha
# parametro de senha aqui de proposito - se houver um dia, ela aparece no
# Get-History e no log de quem auditar a sessao.
#
# OS ALVOS SAO DERIVADOS DO PERFIL INSTALADO, e nao de uma lista escrita aqui.
#
#   Quem decide o alvo que o aplicativo procura e o CredentialTarget dentro do FugaTES.sd.json e
#   do FugaTES.mm.json daquela pasta. Se este script tivesse a propria tabela de alvos, ela seria
#   uma SEGUNDA VERDADE sobre a mesma coisa - e a familia de defeito que mais custou nesta semana
#   e exatamente essa: a mesma regra em duas copias, corrigida numa so. Perguntando ao perfil,
#   este script nao pode discordar do aplicativo; no maximo os dois estao errados juntos, e aí o
#   erro e visivel.
#
#   Consequencia pratica: ele serve qualquer pasta - DEV110, QAS120, QAS130 ou a proxima - sem
#   ganhar uma linha.
#
# O QUE ELE CONFERE, ALEM DE "EXISTE":
#
#   - se o alvo existe mas com OUTRO usuario. Esse e o caso perigoso e silencioso: a entrada
#     guarda a senha de um papel e o aplicativo pede a de outro, entao a autenticacao falha com
#     "senha invalida" e nada aponta para a credencial trocada.
#
#   - se o SD e o MM da mesma pasta apontam para BANCOS DIFERENTES. Uma instalacao meio convertida
#     - SD no banco novo e MM no antigo - abre, conecta e grava metade em cada ambiente.
#
# Uso:  .\Preparar-CredenciaisDesktop.ps1 -Pasta C:\FugaTES_QAS130
#       .\Preparar-CredenciaisDesktop.ps1 -Pasta C:\FugaTES_QAS130 aplicar

[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('conferir', 'aplicar')][string]$Acao = 'conferir',
    [Parameter(Mandatory = $true)][string]$Pasta
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Pasta)) { throw "Pasta nao existe: $Pasta" }

function Ler-Json([string]$caminho) {
    if (-not (Test-Path -LiteralPath $caminho)) { return $null }
    Get-Content -LiteralPath $caminho -Raw | ConvertFrom-Json
}

# O AMBIENTE DA PASTA, dito em voz alta antes de qualquer coisa: e a protecao contra rodar isto
# apontando para a pasta errada. O par (BaseUrl, SapClient) e o que o AmbienteDesktop usa.
$carrier = Ler-Json (Join-Path $Pasta 'FugaTES.carrier.json')
if ($null -eq $carrier) { throw "Nao achei FugaTES.carrier.json em $Pasta - esta pasta nao e uma instalacao do desktop." }

Write-Host '=============================================================='
Write-Host ' A PASTA E O QUE ELA DECLARA'
Write-Host '=============================================================='
Write-Host ("  pasta ............ {0}" -f $Pasta)
Write-Host ("  Sap.BaseUrl ...... {0}" -f $carrier.Sap.BaseUrl)
Write-Host ("  Sap.SapClient .... {0}" -f $carrier.Sap.SapClient)
if ($carrier.PSObject.Properties.Name -contains 'SdProtocolo') {
    Write-Host ("  rota de retorno .. {0}" -f $carrier.SdProtocolo.UrlParaRetorno)
}

# OS ALVOS, LIDOS DOS PERFIS DAQUELA PASTA.
$perfis = @(
    @{ Arquivo = 'FugaTES.sd.json'; Tela = 'SD' }
    @{ Arquivo = 'FugaTES.mm.json'; Tela = 'MM' }
)
$itens = @()
foreach ($p in $perfis) {
    $j = Ler-Json (Join-Path $Pasta $p.Arquivo)
    if ($null -eq $j) {
        Write-Host ("  (sem {0} nesta pasta: a tela de {1} nao tem perfil de banco)" -f $p.Arquivo, $p.Tela)
        continue
    }
    if ([string]::IsNullOrWhiteSpace($j.Database.CredentialTarget)) {
        throw ("{0} nao tem Database.CredentialTarget - sem ele o aplicativo nao sabe que credencial procurar." -f $p.Arquivo)
    }
    $itens += [pscustomobject]@{
        Tela    = $p.Tela
        Arquivo = $p.Arquivo
        Alvo    = $j.Database.CredentialTarget
        Usuario = $j.Database.Username
        Banco   = $j.Database.Database
    }
}
if ($itens.Count -eq 0) { throw "Nenhum perfil de banco nesta pasta; nada a preparar." }

# O SD E O MM APONTAM PARA O MESMO BANCO? Instalacao meio convertida grava metade em cada ambiente.
$bancos = @($itens | Select-Object -ExpandProperty Banco -Unique)
if ($bancos.Count -gt 1) {
    Write-Host ''
    Write-Host 'ESTA PASTA ESTA MEIO CONVERTIDA:' -ForegroundColor Red
    $itens | ForEach-Object { Write-Host ("   {0,-16} banco {1}" -f $_.Arquivo, $_.Banco) }
    Write-Host '   Os perfis de uma mesma instalacao tem de apontar para o MESMO banco. Assim como'
    Write-Host '   esta, as duas telas gravariam em ambientes diferentes. Nao grave credencial'
    Write-Host '   nenhuma antes de corrigir os perfis.'
    throw 'Perfis da mesma pasta apontam para bancos diferentes.'
}

# O QUE O GERENCIADOR TEM HOJE - LIDO PELA API, E NAO DA SAIDA DO cmdkey.
#
# POR QUE NAO PARSEAR O "cmdkey /list". A primeira versao disto procurava "target=<alvo>" e
# pegava a linha seguinte. A saida real e:
#
#     Destino: LegacyGeneric:target=FugaTES/QAS120/PostgreSQL/SD
#     Tipo: Generico
#     Usuario: fugates_qas_sd_app
#
# ou seja, a linha seguinte e o TIPO. Rodando contra o QAS120 - uma instalacao que funciona - o
# script acusou "existe com outro usuario: Generico" nos dois alvos. Um verificador que reprova o
# que esta certo custa tanto quanto um que aprova o que esta errado: nos dois casos a saida deixa
# de significar alguma coisa. E so apareceu porque eu rodei contra a pasta que JA funcionava.
#
# Os rotulos ("Tipo:", "Usuario:") mudam com o idioma do Windows, entao nao ha ordem nem rotulo
# em que dar para confiar. O CredRead devolve o campo UserName, sem texto no meio.
#
# A SENHA NAO E LIDA. O CredentialBlob da estrutura - que e onde ela esta - nao e tocado; so o
# UserName e marshalado para fora.
if (-not ('CredManLeitura' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CredManLeitura {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  private struct CREDENTIAL {
    public uint Flags; public uint Type; public string TargetName; public string Comment;
    public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
    public uint CredentialBlobSize; public IntPtr CredentialBlob;
    public uint Persist; public uint AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  [DllImport("advapi32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  private static extern bool CredRead(string target, uint type, uint flags, out IntPtr credential);
  [DllImport("advapi32.dll")] private static extern void CredFree(IntPtr buffer);
  // CRED_TYPE_GENERIC = 1. Devolve o UserName; o CredentialBlob (a senha) nunca e lido.
  public static string Usuario(string target) {
    IntPtr p;
    if (!CredRead(target, 1, 0, out p)) return null;
    try {
      CREDENTIAL c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      if (c.UserName == null) return "";
      return c.UserName;
    } finally { CredFree(p); }
  }
}
'@
}

function Usuario-Armazenado([string]$alvo) {
    # O cmdkey /generic grava sob "LegacyGeneric:target=<alvo>"; o Windows tambem resolve o nome
    # nu. As duas formas sao tentadas para nao depender de qual ferramenta criou a entrada.
    $u = [CredManLeitura]::Usuario($alvo)
    if ($null -ne $u) { return $u }
    return [CredManLeitura]::Usuario("LegacyGeneric:target=$alvo")
}

Write-Host ''
Write-Host '=============================================================='
Write-Host ' O QUE O GERENCIADOR DE CREDENCIAIS TEM'
Write-Host '=============================================================='
$pendentes = @()
foreach ($it in $itens) {
    $armazenado = Usuario-Armazenado $it.Alvo
    if ($null -eq $armazenado) {
        Write-Host ("  {0}  AUSENTE" -f $it.Tela)
        Write-Host ("      alvo ..... {0}" -f $it.Alvo)
        Write-Host ("      usuario .. {0}" -f $it.Usuario)
        $pendentes += $it
    } elseif ($armazenado -ne $it.Usuario) {
        Write-Host ("  {0}  EXISTE COM OUTRO USUARIO - e este e o caso que engana" -f $it.Tela) -ForegroundColor Yellow
        Write-Host ("      alvo ............ {0}" -f $it.Alvo)
        Write-Host ("      guardado para ... {0}" -f $armazenado)
        Write-Host ("      o perfil pede ... {0}" -f $it.Usuario)
        Write-Host  '      A autenticacao vai falhar como "senha invalida", sem apontar para aqui.'
        $pendentes += $it
    } else {
        Write-Host ("  {0}  ja existe, para {1}" -f $it.Tela, $armazenado)
        Write-Host ("      alvo ..... {0}" -f $it.Alvo)
    }
}

if ($pendentes.Count -eq 0) {
    Write-Host ''
    Write-Host 'Nada pendente: os alvos deste perfil existem e sao dos papeis certos.'
    Write-Host ''
    Write-Host 'Proximo passo - abrir e conferir o TITULO da janela:'
    Write-Host ("   {0}\FugaTES.exe" -f $Pasta)
    return
}

if ($Acao -eq 'conferir') {
    Write-Host ''
    Write-Host ("{0} pendencia(s). Nada foi alterado." -f $pendentes.Count)
    Write-Host ''
    Write-Host 'Para gravar (o cmdkey vai perguntar cada senha, sem ecoar):'
    Write-Host ("   .\Preparar-CredenciaisDesktop.ps1 -Pasta {0} aplicar" -f $Pasta)
    return
}

Write-Host ''
Write-Host '=============================================================='
Write-Host ' GRAVANDO'
Write-Host '=============================================================='
Write-Host 'O cmdkey pergunta cada senha e NAO a ecoa. Sao as senhas que voce definiu com'
Write-Host '\password no psql, uma por papel. Eu nao as vejo e elas nao ficam no historico.'
Write-Host ''

foreach ($it in $pendentes) {
    Write-Host ("-- {0}: {1}  (usuario {2})" -f $it.Tela, $it.Alvo, $it.Usuario)
    # SEM valor depois de /pass: o cmdkey pergunta. Com valor, a senha iria na linha de comando.
    cmdkey /generic:$($it.Alvo) /user:$($it.Usuario) /pass
    Write-Host ''
}

# CONFERIR O EFEITO, e nao o codigo de retorno. O cmdkey devolve sucesso em casos em que a
# entrada nao fica como se esperava; o que importa e o que o Gerenciador tem agora.
Write-Host '=============================================================='
Write-Host ' CONFERINDO O QUE FICOU'
Write-Host '=============================================================='
$falhas = 0
foreach ($it in $itens) {
    $armazenado = Usuario-Armazenado $it.Alvo
    if ($null -eq $armazenado) {
        Write-Host ("  {0}  AINDA AUSENTE: {1}" -f $it.Tela, $it.Alvo) -ForegroundColor Red
        $falhas++
    } elseif ($armazenado -ne $it.Usuario) {
        Write-Host ("  {0}  ficou com o usuario errado: {1}, esperado {2}" -f $it.Tela, $armazenado, $it.Usuario) -ForegroundColor Red
        $falhas++
    } else {
        Write-Host ("  {0}  ok: {1} para {2}" -f $it.Tela, $it.Alvo, $armazenado)
    }
}

Write-Host ''
if ($falhas -gt 0) {
    Write-Host ("{0} alvo(s) nao ficaram como deviam. Me mande esta saida." -f $falhas) -ForegroundColor Red
    exit 1
}

Write-Host 'Os dois alvos existem e sao dos papeis que o perfil pede.'
Write-Host ''
Write-Host 'A SENHA SO SE PROVA CONECTANDO - o Gerenciador aceita qualquer texto, e uma senha'
Write-Host 'trocada aparece como falha de autenticacao na tela, nao aqui.'
Write-Host ''
Write-Host 'Proximo passo - abrir e conferir o TITULO da janela:'
Write-Host ("   {0}\FugaTES.exe" -f $Pasta)
