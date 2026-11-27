# Cria a pasta instalada de um desktop de QAS a partir de outra que FUNCIONA.
#
# POR QUE A PARTIR DE UMA COPIA. A mesma publicacao serve todos os ambientes; o que os distingue
# e o FugaTES.carrier.json ao lado do executavel (ver AmbienteDesktop). Entao um ambiente novo nao
# e uma instalacao nova: e a copia de uma que funciona, com os perfis que TEM de diferir
# reescritos. E o mesmo desenho do instalar-servicos-qas.sh na VM - herdar, e trocar so o
# necessario.
#
# PARAMETRIZADO, E NAO CLONADO (09/11/2026). O QAS130 entrou por um parametro porque este arquivo
# e quase todo LICAO APRENDIDA - o BOM que derrubou a janela, a URL derivada em vez de digitada, a
# conferencia folha por folha depois de reescrever JSON. Um clone faria duas copias de cada uma
# dessas licoes, e corrigir uma so e a familia de defeito que mais custou nesta semana. Invocado
# como antes (sem -Ambiente) o comportamento do QAS120 e o mesmo.
#
# O QUE E REESCRITO, E POR QUE CADA UM:
#
#   FugaTES.carrier.json  Sap.BaseUrl e Sap.SapClient. E so isto que faz a janela SABER em que
#                         ambiente esta - o titulo, o par banco+papel do SD e o AmbientesSap saem
#                         dai. Mais o SdProtocolo.UrlParaRetorno, que vai DENTRO do pre-cadastro
#                         mandado ao Guardian dizendo onde devolver a pesagem: um desktop do
#                         QAS130 devolvendo em /venda-qas120 grava a pesagem no banco do OUTRO
#                         ambiente, com credencial valida e sem erro nenhum.
#
#   FugaTES.sd.json       Database e Username, que a ConexaoSdPostgreSql confere contra o
#                         ambiente da janela; CredentialTarget, para a credencial de um ambiente
#                         nao ser a mesma entrada do outro no Gerenciador de Credenciais; e a
#                         porta LOCAL do tunel, que precisa ser outra - dois desktops abertos
#                         disputando a mesma porta e o caso que o proprio codigo chama de "tunel
#                         orfao que responde igual e sequestra".
#
#   FugaTES.mm.json       Database, Username e CredentialTarget. A porta local NAO entra:
#                         ConexaoMmPostgreSql escolhe uma livre em tempo de execucao (TcpListener
#                         na porta 0), entao o valor do perfil nao e usado. E por isso que os
#                         desktops existentes compartilham a 15435 sem consequencia - parece
#                         colisao e nao e.
#
#   FugaTES.unified.json  ReadKeyFile, ApprovalReference e Tunnel.RemoteReadPort. Os tres sao UM
#                         canal (ver LeituraPrivadaIngressos): a porta e a identidade do canal e a
#                         frase e o que o operador declara. Este arquivo NAO era convertido pela
#                         versao anterior deste script - o do QAS120 foi ajustado a mao depois, e
#                         ficar dependendo disso e como nao ter o script.
#
# O QUE E REMOVIDO, E POR QUE:
#
#   FugaTES.retry-command.json   Ele aponta para o bearer e a porta de comando do DEV110 - nas
#                         DUAS instalacoes existentes, porque foi copiado assim. Com ele, o botao
#                         "Reenviar" de um desktop de QAS fala com o servico de comando do DEV.
#                         Nao existe servico de comando do QAS130, entao copia-lo seria plantar um
#                         terceiro caminho para o ambiente errado. Ausente, o
#                         RetryCommandDesktopBinding devolve cliente SOMENTE LEITURA, sem erro -
#                         conferido no codigo, nao suposto. O do QAS120 continua errado e esta
#                         fora do escopo desta copia.
#
#   *.bak*                Backups da pasta de origem. Levar um retrato velho para dentro de uma
#                         instalacao nova e so confusao futura.
#
# NENHUMA SENHA PASSA POR AQUI. A senha do PostgreSQL vive no Gerenciador de Credenciais do
# Windows; este script so escreve o NOME do alvo. Quem grava a senha e voce, com o cmdkey que ele
# imprime no fim.
#
# OS OUTROS PERFIS SAO COPIADOS COMO ESTAO - e o script DIZ quais deles continuam apontando para
# outro ambiente. Deixa-los apontando para o DEV em silencio seria plantar exatamente o
# cruzamento que o dia inteiro fechou.
#
# Uso:  .\Criar-Desktop-QAS.ps1 conferir
#       .\Criar-Desktop-QAS.ps1 aplicar
#       .\Criar-Desktop-QAS.ps1 conferir -Ambiente QAS130
#       .\Criar-Desktop-QAS.ps1 aplicar  -Ambiente QAS130

[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('conferir', 'aplicar')][string]$Acao = 'conferir',
    [ValidateSet('QAS110', 'QAS120', 'QAS130')][string]$Ambiente = 'QAS120',
    [string]$Origem,
    [string]$Destino
)

$ErrorActionPreference = 'Stop'

# OS AMBIENTES, NUM LUGAR SO. Cada linha e um ambiente inteiro; os campos dela valem JUNTOS.
#
# A origem do QAS130 e o QAS120, e nao o DEV110, de proposito: o QAS120 ja tem os perfis
# convertidos para QAS (carrier com a autoridade do SAP de qualidade, unified com um canal de
# leitura real), entao sobra menos para reescrever e menos para esquecer.
$Ambientes = @{
    'QAS120' = @{
        OrigemPadrao = 'C:\FugaTES_DEV110'
        AmbienteOrigem = 'DEV110'
        OrigemSap    = 'https://vhfufqs4ci.sap.fugacouros.com.br:44300'   # a MESMA string do AmbientesSap.Qas120
        SapClient    = '120'
        Banco        = 'fugates_qas'
        PapelSd      = 'fugates_qas_sd_app'
        PapelMm      = 'fugates_qas_mm_app'
        AlvoCredSd   = 'FugaTES/QAS120/PostgreSQL/SD'
        AlvoCredMm   = 'FugaTES/QAS120/PostgreSQL/MM'
        PortaTunelSd = 15434
        RotaRetorno  = '/venda-qas120'                                    # RotasRetornoSd.Qas120
        FraseLeitura = 'FUGATES-UNIFIED-POSTGRESQL-QAS120'                # LeituraPrivadaIngressos.Qas120
        PortaLeitura = 18764
        ChaveLeitura = 'C:\Users\TI\AppData\Local\FugaTES\QAS120\READ_API_KEY'
        PortaComando = 18766                                              # ComandoRetryIngressos.Qas120
    }
    'QAS130' = @{
        OrigemPadrao = 'C:\FugaTES_QAS120'
        AmbienteOrigem = 'QAS120'
        # MESMA AUTORIDADE DO QAS120 - um servidor SAP servindo dois clients. Entre estes dois
        # ambientes SO O CLIENT SEPARA, e e por isso que o SapClient abaixo e o valor mais
        # importante deste arquivo: errado, ele nao da recusa, da o OUTRO ambiente aprovado.
        OrigemSap    = 'https://vhfufqs4ci.sap.fugacouros.com.br:44300'   # a MESMA string do AmbientesSap.Qas130
        SapClient    = '130'
        Banco        = 'fugates_qas130'
        PapelSd      = 'fugates_qas130_sd_app'
        PapelMm      = 'fugates_qas130_mm_app'
        AlvoCredSd   = 'FugaTES/QAS130/PostgreSQL/SD'
        AlvoCredMm   = 'FugaTES/QAS130/PostgreSQL/MM'
        PortaTunelSd = 15436                                              # 15433 DEV, 15434 QAS120, 15435 MM
        RotaRetorno  = '/venda-qas130'                                    # RotasRetornoSd.Qas130
        FraseLeitura = 'FUGATES-UNIFIED-POSTGRESQL-QAS130'                # LeituraPrivadaIngressos.Qas130
        PortaLeitura = 18765
        ChaveLeitura = 'C:\Users\TI\AppData\Local\FugaTES\QAS130\READ_API_KEY'
        PortaComando = 18767                                              # ComandoRetryIngressos.Qas130
    }
    'QAS110' = @{
        # A ORIGEM E O QAS130, por pedido do operador em 26/11/2026: e a instalacao mais atualizada,
        # e a que tem menos para reescrever.
        OrigemPadrao = 'C:\FugaTES_QAS130'
        AmbienteOrigem = 'QAS130'
        # MESMA AUTORIDADE DOS OUTROS DOIS QAS - um servidor SAP servindo tres clients. E aqui o
        # SapClient passa a ser o valor mais perigoso de todo este arquivo: "110" tambem e o client
        # do DEV110, cuja autoridade difere desta por UMA LETRA ("ds4ci" contra "qs4ci"). Errado em
        # qualquer dos dois campos, o par nao da recusa - da o ambiente VIZINHO, aprovado. Ver
        # AmbientesSap.Qas110.
        OrigemSap    = 'https://vhfufqs4ci.sap.fugacouros.com.br:44300'   # a MESMA string do AmbientesSap.Qas110
        SapClient    = '110'
        Banco        = 'fugates_qas110'
        PapelSd      = 'fugates_qas110_sd_app'
        PapelMm      = 'fugates_qas110_mm_app'
        AlvoCredSd   = 'FugaTES/QAS110/PostgreSQL/SD'
        AlvoCredMm   = 'FugaTES/QAS110/PostgreSQL/MM'
        PortaTunelSd = 15437                                              # 15433 DEV, 15434 QAS120, 15435 MM, 15436 QAS130
        # A FORMA LONGA, e nao /venda-qas110: e a URL que o operador combinou com o Guardian em
        # 26/11/2026, e a guarda compara o caminho byte a byte. Ver RotasRetornoSd.Qas110.
        RotaRetorno  = '/api/guardian/set26/callback/venda-qas110'        # RotasRetornoSd.Qas110
        FraseLeitura = 'FUGATES-UNIFIED-POSTGRESQL-QAS110'                # LeituraPrivadaIngressos.Qas110
        PortaLeitura = 18768
        ChaveLeitura = 'C:\Users\TI\AppData\Local\FugaTES\QAS110\READ_API_KEY'
        PortaComando = 18769                                              # ComandoRetryIngressos.Qas110
    }
}

$A = $Ambientes[$Ambiente]
# O NOME DO AMBIENTE DENTRO DO REGISTRO, para quem recebe $A nao precisar do $Ambiente ao lado.
# A pasta da credencial de comando e nomeada por ele, e e por isso que a conferencia do perfil
# precisa dele junto.
$A.Nome = $Ambiente
if (-not $Origem)  { $Origem  = $A.OrigemPadrao }
if (-not $Destino) { $Destino = "C:\FugaTES_$Ambiente" }

if (-not (Test-Path -LiteralPath $Origem)) { throw "Origem nao existe: $Origem" }

# AS MARCAS DE CADA AMBIENTE, para achar o que sobrou apontando para outro lugar.
#
# Sao strings EXATAS e nao-ambiguas: nomes de banco, de papel, host do SAP e rota de retorno.
# "fugates_qas" aparece entre quotes de proposito - sem elas ele casaria dentro de
# "fugates_qas130" e acusaria o ambiente novo de ser o antigo.
#
# O SapClient NAO esta aqui: ele e conferido pelo VALOR, lido do JSON. A versao anterior deste
# script procurava o texto '"SapClient": "110"' com UM espaco, e o arquivo gravado por
# ConvertTo-Json tem DOIS - aquela marca nunca casou com nada. Marca que nunca casa e pior do que
# marca nenhuma: ela passa com cara de prova.
$MarcasPorAmbiente = @{
    'DEV110' = @('fugates_dev', '"fugates_sd_app"', 'fugates_acm_hml_app', '"fugates_mm_app"',
                 'vhfufds4ci', 'DEV110')
    'QAS120' = @('"fugates_qas"', 'fugates_qas_sd_app', 'fugates_qas_mm_app', 'fugates_qas_acm_app',
                 'venda-qas120', 'QAS120')
    'QAS130' = @('"fugates_qas130"', 'fugates_qas130_sd_app', 'fugates_qas130_mm_app',
                 'venda-qas130', 'QAS130')
    # "fugates_qas110" entre quotes pela mesma razao do QAS120: sem elas casaria dentro de outro
    # nome. A rota aqui e o sufixo da rota, que serve para as duas formas - a curta e a longa.
    'QAS110' = @('"fugates_qas110"', 'fugates_qas110_sd_app', 'fugates_qas110_mm_app',
                 'venda-qas110', 'QAS110')
}

# ESCREVER JSON SEM BOM, PORQUE O APLICATIVO LE OS BYTES CRUS.
#
# CarrierDesktopProfile.Load faz File.ReadAllBytes + JsonDocument.Parse(bytes). O Utf8JsonReader
# NAO aceita a marca de ordem de bytes: ele lanca, o catch vira
# CARRIER_DESKTOP_HML_PROFILE_INVALID, e o AmbienteDesktop devolve "ambiente nao identificado".
#
# "Set-Content -Encoding utf8" no PowerShell 5.1 escreve COM BOM. Em 06/11/2026 foi isso que fez a
# janela do QAS120 abrir dizendo que nao sabia em que ambiente estava - com o par correto dentro
# do arquivo. O mesmo -Encoding utf8 ja tinha posto um BOM no assunto de um commit horas antes, e
# eu nao liguei as duas coisas.
function Escrever-JsonSemBom([object]$objeto, [string]$caminho) {
    $texto = $objeto | ConvertTo-Json -Depth 32
    [IO.File]::WriteAllText($caminho, $texto, [Text.UTF8Encoding]::new($false))
    # Conferir o EFEITO: os primeiros bytes tem de ser o proprio JSON.
    $b = [IO.File]::ReadAllBytes($caminho)
    if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) {
        throw "O arquivo $caminho saiu com BOM; o aplicativo nao conseguiria le-lo."
    }
}

# A URL DO SAP E DERIVADA, NAO DIGITADA.
#
# O carrier.json de origem traz a URL COM CAMINHO
# (.../sap/opu/odata/sap/API_BUSINESS_PARTNER). O AmbienteDesktop compara so a autoridade
# (GetLeftPart(UriPartial.Authority)), entao um literal sem caminho ainda identificaria a janela
# corretamente - e a tela do carrier chamaria um endereco sem caminho nenhum. Passaria no titulo
# e falharia na chamada, que e a pior ordem possivel.
#
# Entao troca-se a AUTORIDADE e preserva-se o resto. Depois confere-se que a autoridade resultante
# e exatamente a do ambiente aprovado - deriva, e depois prova.
function Url-DoAmbiente([string]$urlOrigem) {
    $u = [Uri]$urlOrigem
    $autoridade = [Uri]$A.OrigemSap
    $novo = [UriBuilder]::new($u)
    $novo.Scheme = $autoridade.Scheme
    $novo.Host   = $autoridade.Host
    $novo.Port   = $autoridade.Port
    $resultado = $novo.Uri
    if ($resultado.GetLeftPart([UriPartial]::Authority) -ne $A.OrigemSap) {
        throw ("A URL montada nao tem a autoridade aprovada do $Ambiente.`n" +
               "  montada: " + $resultado.GetLeftPart([UriPartial]::Authority) + "`n" +
               "  exigida: " + $A.OrigemSap)
    }
    $resultado.AbsoluteUri.TrimEnd('/')
}

# A ROTA DE RETORNO E DERIVADA DA QUE EXISTE, pelo mesmo motivo da URL do SAP: o HOST vem do
# perfil - so o operador sabe por qual nome o Guardian alcanca a VM - e o CAMINHO vem do ambiente.
# Montar a URL inteira aqui exigiria eu adivinhar o host.
function Rota-DoAmbiente([string]$urlOrigem) {
    if ([string]::IsNullOrWhiteSpace($urlOrigem)) { return $urlOrigem }
    $u = [Uri]$urlOrigem
    $novo = [UriBuilder]::new($u)
    $novo.Path = $A.RotaRetorno
    $resultado = $novo.Uri.AbsoluteUri.TrimEnd('/')
    # Prova: o caminho resultante e EXATAMENTE o do ambiente. A comparacao no codigo
    # (RotasRetornoSd.Motivo) e byte a byte, e "-qas120" e "-qas130" diferem por um digito.
    if (([Uri]$resultado).AbsolutePath.TrimEnd('/') -ne $A.RotaRetorno) {
        throw "A rota de retorno montada nao e a do $Ambiente ($($A.RotaRetorno)): $resultado"
    }
    $resultado
}

# OS BINARIOS CONHECEM ESTE AMBIENTE?
#
# A lista de ambientes vive no codigo (AmbientesBanco), entao uma pasta copiada de uma instalacao
# ANTERIOR ao ambiente novo tem binarios que nunca ouviram falar dele: o par (banco, papel) e
# recusado e a janela nao conecta. O sintoma aparece longe da causa - parece erro de credencial.
#
# String de .NET fica no assembly em UTF-16, e e assim que ela e procurada aqui.
function Binario-Conhece([string]$dll, [string]$texto) {
    if (-not (Test-Path -LiteralPath $dll)) { return $false }
    $b = [IO.File]::ReadAllBytes($dll)
    $a = [Text.Encoding]::Unicode.GetBytes($texto)
    for ($i = 0; $i -le $b.Length - $a.Length; $i++) {
        $ok = $true
        for ($j = 0; $j -lt $a.Length; $j++) { if ($b[$i + $j] -ne $a[$j]) { $ok = $false; break } }
        if ($ok) { return $true }
    }
    return $false
}

function Mostrar-PerfisComMarcaDeOutroAmbiente([string]$pasta) {
    $outros = $MarcasPorAmbiente.Keys | Where-Object { $_ -ne $Ambiente }
    $achados = @()
    Get-ChildItem -LiteralPath $pasta -Filter *.json -File |
        Where-Object { $_.Name -notmatch '\.(deps|runtimeconfig)\.json$' } |
        ForEach-Object {
            $texto = Get-Content -LiteralPath $_.FullName -Raw
            $marcas = @()
            foreach ($amb in $outros) {
                foreach ($m in $MarcasPorAmbiente[$amb]) {
                    if ($texto -match [regex]::Escape($m)) { $marcas += "$amb`: $m" }
                }
            }
            if ($marcas) { $achados += [pscustomobject]@{ Arquivo = $_.Name; Marcas = ($marcas -join ', ') } }
        }
    $achados
}

switch ($Acao) {

'conferir' {
    Write-Host '=============================================================='
    Write-Host (" O QUE EXISTE HOJE   (ambiente alvo: {0})" -f $Ambiente)
    Write-Host '=============================================================='
    Write-Host ("  origem ..... {0}  ({1} arquivos)" -f $Origem, (Get-ChildItem -LiteralPath $Origem -File).Count)
    if (Test-Path -LiteralPath $Destino) {
        Write-Host ("  destino .... {0}  JA EXISTE - o aplicar nao sobrescreve" -f $Destino)
    } else {
        Write-Host ("  destino .... {0}  nao existe (sera criado)" -f $Destino)
    }

    Write-Host ''
    Write-Host 'o ambiente que a janela de origem declara:'
    $c = Get-Content -LiteralPath (Join-Path $Origem 'FugaTES.carrier.json') -Raw | ConvertFrom-Json
    Write-Host ("   Sap.BaseUrl ................. {0}" -f $c.Sap.BaseUrl)
    Write-Host ("   Sap.SapClient ............... {0}" -f $c.Sap.SapClient)
    Write-Host ("   SdProtocolo.UrlParaRetorno .. {0}" -f $c.SdProtocolo.UrlParaRetorno)

    $sd = Get-Content -LiteralPath (Join-Path $Origem 'FugaTES.sd.json') -Raw | ConvertFrom-Json
    Write-Host ''
    Write-Host 'o perfil de banco do SD na origem (sem senha: ela vive no Gerenciador de Credenciais):'
    Write-Host ("   Database ............. {0}" -f $sd.Database.Database)
    Write-Host ("   Username ............. {0}" -f $sd.Database.Username)
    Write-Host ("   CredentialTarget ..... {0}" -f $sd.Database.CredentialTarget)
    Write-Host ("   porta local do tunel . {0}" -f $sd.Database.Port)

    $un = $null
    if (Test-Path -LiteralPath (Join-Path $Origem 'FugaTES.unified.json')) {
        $un = Get-Content -LiteralPath (Join-Path $Origem 'FugaTES.unified.json') -Raw | ConvertFrom-Json
        Write-Host ''
        Write-Host 'o canal privado de leitura na origem:'
        Write-Host ("   ApprovalReference .... {0}" -f $un.ApprovalReference)
        Write-Host ("   RemoteReadPort ....... {0}" -f $un.Tunnel.RemoteReadPort)
        Write-Host ("   ReadKeyFile .......... {0}" -f $un.ReadKeyFile)
    }

    Write-Host ''
    Write-Host 'o que o aplicar escreveria no destino:'
    Write-Host ("   Sap.BaseUrl .......... {0}" -f (Url-DoAmbiente $c.Sap.BaseUrl))
    Write-Host ("   Sap.SapClient ........ {0}" -f $A.SapClient)
    Write-Host ("   UrlParaRetorno ....... {0}" -f (Rota-DoAmbiente $c.SdProtocolo.UrlParaRetorno))
    Write-Host ("   Database ............. {0}" -f $A.Banco)
    Write-Host ("   Username (SD) ........ {0}" -f $A.PapelSd)
    Write-Host ("   Username (MM) ........ {0}" -f $A.PapelMm)
    Write-Host ("   CredentialTarget SD .. {0}" -f $A.AlvoCredSd)
    Write-Host ("   CredentialTarget MM .. {0}" -f $A.AlvoCredMm)
    Write-Host ("   porta local do tunel . {0}   (outra, para nao disputar a {1} com a origem)" -f $A.PortaTunelSd, $sd.Database.Port)
    Write-Host ("   ApprovalReference .... {0}" -f $A.FraseLeitura)
    Write-Host ("   RemoteReadPort ....... {0}" -f $A.PortaLeitura)
    Write-Host ("   ReadKeyFile .......... {0}" -f $A.ChaveLeitura)

    Write-Host ''
    Write-Host 'o que o aplicar REMOVERIA do destino:'
    if (Test-Path -LiteralPath (Join-Path $Origem 'FugaTES.retry-command.json')) {
        $rc = Get-Content -LiteralPath (Join-Path $Origem 'FugaTES.retry-command.json') -Raw | ConvertFrom-Json
        Write-Host ("   FugaTES.retry-command.json   aponta para {0} na porta {1}" -f `
                    (Split-Path -Parent $rc.CommandCredentialFile), $rc.Tunnel.RemoteCommandPort)
        Write-Host '                                sem ele o Reenviar fica SOMENTE LEITURA, em vez'
        Write-Host '                                de falar com o servico de comando de outro ambiente.'
    } else {
        Write-Host '   nenhum (a origem nao tem retry-command.json)'
    }
    $baks = Get-ChildItem -LiteralPath $Origem -File | Where-Object { $_.Name -like '*.bak*' }
    if ($baks) { $baks | ForEach-Object { Write-Host ("   {0}   (backup da origem)" -f $_.Name) } }

    Write-Host ''
    Write-Host 'os binarios da origem conhecem este ambiente?'
    $dll = Join-Path $Origem 'FugaTES.Aplicacao.dll'
    if (Binario-Conhece $dll $A.Banco) {
        Write-Host ("   SIM: o nome ""{0}"" esta dentro do FugaTES.Aplicacao.dll." -f $A.Banco)
    } else {
        Write-Host ("   NAO: ""{0}"" NAO esta no FugaTES.Aplicacao.dll da origem." -f $A.Banco)
        Write-Host '   A pasta copiada vai precisar de publicacao ANTES de abrir, senao o par'
        Write-Host '   (banco, papel) e recusado e o erro aparece como problema de credencial.'
    }

    Write-Host ''
    Write-Host 'perfis que seriam COPIADOS AINDA APONTANDO PARA OUTRO AMBIENTE:'
    $restantes = Mostrar-PerfisComMarcaDeOutroAmbiente $Origem
    if (-not $restantes) {
        Write-Host '   nenhum'
    } else {
        $restantes | ForEach-Object { Write-Host ("   {0,-32} {1}" -f $_.Arquivo, $_.Marcas) }
        Write-Host ''
        Write-Host '   Os que o aplicar converte saem desta lista depois. O que sobrar fica'
        Write-Host '   apontando para o outro ambiente ate ser convertido - no carrier.json e a'
        Write-Host '   APROVACAO do carrier manual (Origin, ApprovalReference), que e registro de'
        Write-Host '   atestado e nao configuracao de ambiente; nos demais, o banco.'
    }
    Write-Host ''
    Write-Host ("Nada foi alterado. Para criar:  .\Criar-Desktop-QAS.ps1 aplicar -Ambiente {0}" -f $Ambiente)
}

'aplicar' {
    if (Test-Path -LiteralPath $Destino) {
        throw "$Destino ja existe. Apague-o a mao se quiser refazer - este script nao sobrescreve instalacao."
    }

    Write-Host ("== copiando {0} -> {1}" -f $Origem, $Destino)
    Copy-Item -LiteralPath $Origem -Destination $Destino -Recurse
    $n = (Get-ChildItem -LiteralPath $Destino -File -Recurse).Count
    Write-Host ("   {0} arquivos" -f $n)

    # CARRIER: e o unico arquivo que decide o ambiente da janela.
    $carrierPath = Join-Path $Destino 'FugaTES.carrier.json'
    $carrier = Get-Content -LiteralPath $carrierPath -Raw | ConvertFrom-Json
    $carrier.Sap.BaseUrl   = Url-DoAmbiente $carrier.Sap.BaseUrl
    $carrier.Sap.SapClient = $A.SapClient
    if ($carrier.PSObject.Properties.Name -contains 'SdProtocolo') {
        $carrier.SdProtocolo.UrlParaRetorno = Rota-DoAmbiente $carrier.SdProtocolo.UrlParaRetorno
    }
    Escrever-JsonSemBom $carrier $carrierPath
    Write-Host '== FugaTES.carrier.json: Sap.BaseUrl, Sap.SapClient e UrlParaRetorno trocados'

    # SD: banco, papel, alvo da credencial e porta local do tunel.
    $sdPath = Join-Path $Destino 'FugaTES.sd.json'
    $sd = Get-Content -LiteralPath $sdPath -Raw | ConvertFrom-Json
    $sd.Database.Database         = $A.Banco
    $sd.Database.Username         = $A.PapelSd
    $sd.Database.CredentialTarget = $A.AlvoCredSd
    $sd.Database.Port             = $A.PortaTunelSd
    Escrever-JsonSemBom $sd $sdPath
    Write-Host '== FugaTES.sd.json: banco, papel, alvo da credencial e porta do tunel trocados'

    # MM: banco, papel e alvo da credencial. A porta local NAO entra - ver o cabecalho.
    #
    # ConexaoMmPostgreSql.AbrirAsync deriva o ambiente do carrier.json e exige que o perfil case:
    # banco, papel MM daquele ambiente, schema fugates e o destino remoto 5433. Sem esta conversao
    # a tela de MM recusaria com MM_DATABASE_PROFILE_REJECTED - corretamente, porque o perfil seria
    # de um ambiente numa janela de outro.
    $mmPath = Join-Path $Destino 'FugaTES.mm.json'
    if (Test-Path -LiteralPath $mmPath) {
        $mm = Get-Content -LiteralPath $mmPath -Raw | ConvertFrom-Json
        $mm.Database.Database         = $A.Banco
        $mm.Database.Username         = $A.PapelMm
        $mm.Database.CredentialTarget = $A.AlvoCredMm
        Escrever-JsonSemBom $mm $mmPath
        Write-Host '== FugaTES.mm.json: banco, papel e alvo da credencial trocados'
    } else {
        Write-Host '== FugaTES.mm.json nao existe na origem; nada a converter'
    }

    # UNIFIED: o canal privado de leitura. Os tres campos sao UM canal.
    $unPath = Join-Path $Destino 'FugaTES.unified.json'
    if (Test-Path -LiteralPath $unPath) {
        $un = Get-Content -LiteralPath $unPath -Raw | ConvertFrom-Json
        $un.ReadKeyFile       = $A.ChaveLeitura
        $un.ApprovalReference = $A.FraseLeitura
        $un.Tunnel.RemoteReadPort = $A.PortaLeitura
        Escrever-JsonSemBom $un $unPath
        Write-Host '== FugaTES.unified.json: chave, frase de aprovacao e porta remota de leitura trocadas'
    } else {
        Write-Host '== FugaTES.unified.json nao existe na origem; nada a converter'
    }

    # RETRY-COMMAND: PRESERVADO QUANDO JA E DESTE AMBIENTE, removido quando aponta para outro.
    #
    # Ate 10/11/2026 esta parte REMOVIA o arquivo sempre, e isso estava certo enquanto havia um
    # servico de comando so - o do DEV110 - e todo perfil apontava para ele. No mesmo dia passou a
    # haver servico por ambiente (QAS120 na 18766, QAS130 na 18767), e o operador instalou os
    # perfis certos: a remocao cega passou a APAGAR o que acabara de ser configurado.
    #
    # A CONFERENCIA E A MESMA DO BINARIO: a porta tem de ser a deste ambiente e a credencial tem de
    # morar na pasta dele. Perfil que nao satisfaz isso alcancaria o servico do vizinho, e e esse
    # que sai.
    $rcPath = Join-Path $Destino 'FugaTES.retry-command.json'
    if (Test-Path -LiteralPath $rcPath) {
        $manter = $false
        $motivo = 'ilegivel'
        try {
            $rc = Get-Content -LiteralPath $rcPath -Raw | ConvertFrom-Json
            $portaDoPerfil = [int]$rc.Tunnel.RemoteCommandPort
            $credencial = [string]$rc.CommandCredentialFile
            $pastaDoAmbiente = '\' + $A.Nome + '\'
            if ($portaDoPerfil -ne $A.PortaComando) {
                $motivo = ("porta {0}, e a deste ambiente e {1}" -f $portaDoPerfil, $A.PortaComando)
            } elseif ($credencial -notlike ('*' + $pastaDoAmbiente + '*')) {
                $motivo = ("a credencial nao esta sob {0}" -f $pastaDoAmbiente)
            } else {
                $manter = $true
            }
        } catch { $motivo = 'nao e JSON valido' }

        if ($manter) {
            Write-Host ("== FugaTES.retry-command.json PRESERVADO (porta {0} e credencial deste ambiente)" -f $A.PortaComando)
        } else {
            Remove-Item -LiteralPath $rcPath
            Write-Host ("== FugaTES.retry-command.json REMOVIDO - {0}." -f $motivo)
            Write-Host '   Ele alcancaria o servico de comando de OUTRO ambiente. Instale o perfil deste'
            Write-Host '   ambiente depois, com a porta e a credencial dele.'
        }
    }

    # BACKUPS da origem nao entram numa instalacao nova.
    Get-ChildItem -LiteralPath $Destino -File -Recurse | Where-Object { $_.Name -like '*.bak*' } | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName
        Write-Host ("== {0} removido (backup da origem)" -f $_.Name)
    }

    # A REESCRITA PRESERVOU O RESTO? ConvertTo-Json reordena, reescreve e pode perder o que
    # estiver alem da profundidade. Conferir o EFEITO, e nao supor que a serializacao deu certo:
    # comparar as folhas dos dois arquivos, menos as que eu troquei de proposito.
    function Folhas($obj, $prefixo = '') {
        $saida = @{}
        foreach ($p in $obj.PSObject.Properties) {
            $k = if ($prefixo) { "$prefixo.$($p.Name)" } else { $p.Name }
            if ($p.Value -is [pscustomobject]) { (Folhas $p.Value $k).GetEnumerator() | ForEach-Object { $saida[$_.Key] = $_.Value } }
            else { $saida[$k] = [string]$p.Value }
        }
        $saida
    }
    $trocadas = @('Sap.BaseUrl', 'Sap.SapClient', 'SdProtocolo.UrlParaRetorno',
                  'Database.Database', 'Database.Username', 'Database.CredentialTarget', 'Database.Port',
                  'ReadKeyFile', 'ApprovalReference', 'Tunnel.RemoteReadPort')
    $perdidas = @()
    foreach ($arquivo in @('FugaTES.carrier.json', 'FugaTES.sd.json', 'FugaTES.mm.json', 'FugaTES.unified.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Origem $arquivo))) { continue }
        $antes  = Folhas (Get-Content -LiteralPath (Join-Path $Origem  $arquivo) -Raw | ConvertFrom-Json)
        $depois = Folhas (Get-Content -LiteralPath (Join-Path $Destino $arquivo) -Raw | ConvertFrom-Json)
        foreach ($k in $antes.Keys) {
            if ($k -in $trocadas) { continue }
            if (-not $depois.ContainsKey($k)) { $perdidas += "$arquivo`: $k SUMIU" }
            elseif ($depois[$k] -ne $antes[$k]) { $perdidas += "$arquivo`: $k mudou sem eu ter pedido" }
        }
    }
    if ($perdidas) {
        Write-Host ''
        Write-Host 'A REESCRITA DO JSON PERDEU OU MUDOU COISA:' -ForegroundColor Red
        $perdidas | ForEach-Object { Write-Host ("   " + $_) }
        Write-Host ("Apague {0} e me avise. Nao use esta pasta." -f $Destino)
        throw 'Reescrita de perfil nao preservou o conteudo.'
    }
    Write-Host '== o resto dos perfis sobreviveu a reescrita, campo por campo'

    # E O QUE EU TROQUEI FICOU COM O VALOR QUE EU QUIS? A conferencia acima prova que nada se
    # perdeu; esta prova que o que eu mudei esta certo. Sao perguntas diferentes, e uma passa sem
    # a outra.
    $conferencias = @(
        @{ Arquivo = 'FugaTES.carrier.json'; Caminho = 'Sap.SapClient';              Esperado = $A.SapClient }
        @{ Arquivo = 'FugaTES.sd.json';      Caminho = 'Database.Database';          Esperado = $A.Banco }
        @{ Arquivo = 'FugaTES.sd.json';      Caminho = 'Database.Username';          Esperado = $A.PapelSd }
        @{ Arquivo = 'FugaTES.sd.json';      Caminho = 'Database.Port';              Esperado = [string]$A.PortaTunelSd }
        @{ Arquivo = 'FugaTES.mm.json';      Caminho = 'Database.Username';          Esperado = $A.PapelMm }
        @{ Arquivo = 'FugaTES.unified.json'; Caminho = 'ApprovalReference';          Esperado = $A.FraseLeitura }
        @{ Arquivo = 'FugaTES.unified.json'; Caminho = 'Tunnel.RemoteReadPort';      Esperado = [string]$A.PortaLeitura }
    )
    $erradas = @()
    foreach ($c in $conferencias) {
        $p = Join-Path $Destino $c.Arquivo
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $folhas = Folhas (Get-Content -LiteralPath $p -Raw | ConvertFrom-Json)
        if ($folhas[$c.Caminho] -ne $c.Esperado) {
            $erradas += ("{0}: {1} = ""{2}"", esperado ""{3}""" -f $c.Arquivo, $c.Caminho, $folhas[$c.Caminho], $c.Esperado)
        }
    }
    if ($erradas) {
        Write-Host ''
        Write-Host 'O QUE EU TROQUEI NAO FICOU COM O VALOR CERTO:' -ForegroundColor Red
        $erradas | ForEach-Object { Write-Host ("   " + $_) }
        Write-Host ("Apague {0} e me avise. Nao use esta pasta." -f $Destino)
        throw 'Conversao de perfil nao produziu os valores do ambiente.'
    }
    Write-Host ("== e o que eu troquei ficou com os valores do {0}, campo por campo" -f $Ambiente)

    Write-Host ''
    Write-Host '=============================================================='
    Write-Host ' FALTA VOCE'
    Write-Host '=============================================================='

    $i = 0
    $dll = Join-Path $Destino 'FugaTES.Aplicacao.dll'
    if (-not (Binario-Conhece $dll $A.Banco)) {
        $i++
        Write-Host ("  {0}) PUBLICAR, ANTES DE ABRIR. Os binarios copiados nao conhecem o {1}:" -f $i, $Ambiente)
        Write-Host ("     o nome ""{0}"" nao esta dentro do FugaTES.Aplicacao.dll, entao o par" -f $A.Banco)
        Write-Host '     (banco, papel) seria recusado e o erro apareceria como problema de credencial.'
        Write-Host ''
        Write-Host ("     .\Publicar-Desktop.ps1 -Destino {0}" -f $Destino)
        Write-Host ''
        Write-Host '     (ele troca so *.dll, *.exe e *.pdb; nenhum .json e tocado)'
        Write-Host ''
    }

    $i++
    Write-Host ("  {0}) Gravar as senhas dos papeis do {1} no Gerenciador de Credenciais." -f $i, $Ambiente)
    Write-Host '     Sao as que voce definiu com \password; elas nao passam por este script.'
    Write-Host ''
    Write-Host ("     cmdkey /generic:{0} /user:{1} /pass" -f $A.AlvoCredSd, $A.PapelSd)
    Write-Host ("     cmdkey /generic:{0} /user:{1} /pass" -f $A.AlvoCredMm, $A.PapelMm)
    Write-Host ''
    Write-Host '     (sem a senha na linha: o cmdkey pergunta, e ela nao fica no historico)'
    Write-Host ''

    $i++
    Write-Host ("  {0}) A chave da API de leitura deste ambiente:" -f $i)
    Write-Host ("     {0}" -f $A.ChaveLeitura)
    Write-Host '     Ela e gerada na VM pelo instalador do servico de leitura e vem por scp -'
    Write-Host '     copiar e colar nao preserva o conteudo byte a byte.'
    Write-Host ''

    $i++
    Write-Host ("  {0}) Abrir o desktop e conferir o TITULO da janela:" -f $i)
    Write-Host ("     {0}\FugaTES.exe" -f $Destino)
    Write-Host ("     Tem de dizer ""FugaTES - {0}"". Se disser ""ambiente nao identificado""," -f $Ambiente)
    Write-Host '     o carrier.json nao casou com nenhum ambiente aprovado - me avise.'

    $restantes = Mostrar-PerfisComMarcaDeOutroAmbiente $Destino
    if ($restantes) {
        Write-Host ''
        Write-Host '  ATENCAO: estes perfis foram copiados e CONTINUAM apontando para outro ambiente:'
        $restantes | ForEach-Object { Write-Host ("     {0,-32} {1}" -f $_.Arquivo, $_.Marcas) }
        Write-Host '     Fora do escopo desta copia. Nao use as telas deles'
        Write-Host '     nesta janela ate serem convertidos.'
    }
}

}
